#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/callable.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string_name.hpp>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <limits>
#include <iterator>
#include <vector>

namespace {
using namespace godot;

class StarfallCombatStepper : public RefCounted {
    GDCLASS(StarfallCombatStepper, RefCounted)

public:
    StarfallCombatStepper() {
        for (const char *kind : {"rifleman", "sunblade", "skitterling", "rift_reaver",
                  "rift_destroyer", "rift_behemoth", "rift_dominator", "rift_nemesis"}) {
            common_kinds_[StringName(kind)] = true;
        }
    }

    // Each actor publishes its changes before the next tag's turn. An earlier
    // attack can remove a later actor or change a target's health or status.
    int64_t step(Node *sim, const Array &tags, const Dictionary &units,
            const Dictionary &mineral_walkers, const Dictionary &directives,
            int64_t tick, double dt, double default_chase) {
        int64_t handled = 0;
        const int64_t count = tags.size();
        for (int64_t i = 0; i < count; ++i) {
            const Variant tag = tags[i];
            const Variant value = units.get(tag, Variant());
            if (value.get_type() != Variant::DICTIONARY) {
                continue;
            }

            Dictionary unit = value;
            if (!can_step(unit)) {
                sim->call(script_turn_, tag, mineral_walkers);
                continue;
            }

            const Vector2 position = unit[key_.pos];
            unit[key_.prev_pos] = position;
            advance_timers(sim, unit, dt);
            if (int64_t(unit.get(key_.stun, 0)) <= tick) {
                advance_orders(sim, unit, units, directives, tick, dt, default_chase, position);
            }
            ++handled;
        }
        return handled;
    }

    Array rebuild_spatial(const Dictionary &units) const {
        Dictionary all_cells;
        Dictionary owner_cells;
        Dictionary owner_bounds;
        Dictionary owner_radii;
        Dictionary support_types;
        Bounds all;
        std::vector<OwnerCells> owners;
        const Array tags = units.keys();
        const int64_t count = tags.size();
        for (int64_t i = 0; i < count; ++i) {
            const Variant tag = tags[i];
            const Dictionary unit = units[tag];
            const int owner = unit[key_.owner];
            const Vector2 position = unit[key_.pos];
            const double radius = unit[key_.radius];
            const StringName kind = unit[key_.kind];
            if (kind == defense_drone_ || kind == flagship_) {
                support_types[kind] = true;
            }

            const Vector2i cell(cell_coord(position.x), cell_coord(position.y));
            all.include(cell, radius);
            append_to_cell(all_cells, cell, tag);

            // The first appearance of each owner defines query order.
            auto found = std::find_if(owners.begin(), owners.end(), [owner](const OwnerCells &entry) {
                return entry.owner == owner;
            });
            if (found == owners.end()) {
                owners.emplace_back(owner);
                found = std::prev(owners.end());
            }
            found->bounds.include(cell, radius);
            append_to_cell(found->cells, cell, tag);
        }
        for (const auto &entry : owners) {
            owner_cells[entry.owner] = entry.cells;
            owner_bounds[entry.owner] = entry.bounds.pack();
            owner_radii[entry.owner] = entry.bounds.max_radius;
        }
        return Array::make(all_cells, owner_cells, support_types, owner_bounds, owner_radii, all.pack(), all.max_radius);
    }

    Dictionary select_hostile_target(const Dictionary &units, const Dictionary &owner_cells,
            const Dictionary &owner_bounds, const Dictionary &owner_radii, int owner, Vector2 position,
            double radius, double scan_radius, const Dictionary &weapon, const Dictionary &air_weapon,
            double ground_reach, double air_reach, bool range_only, bool favors_nearest,
            bool expansion_rocks, bool focus_triage, const Callable &accepts) const {
        const bool has_air_weapon = !air_weapon.is_empty();
        const double ground_min = weapon.get(key_.min_range, 0.0);
        const double air_min = air_weapon.get(key_.min_range, 0.0);
        const Dictionary ground_priorities = weapon.get(key_.target_priority, empty_);
        const Dictionary air_priorities = air_weapon.get(key_.target_priority, empty_);
        const Array ground_attributes = ground_priorities.keys();
        const Array air_attributes = air_priorities.keys();
        Dictionary best = empty_;
        double best_score = -999999.0;
        int best_class = -1;

        auto consider = [&](const Dictionary &contact) {
            const Variant health = contact[key_.health];
            const StringName kind = contact[key_.kind];
            if (double(health) <= 0.0 || kind == monument_) {
                return;
            }

            const bool uses_air = has_air_weapon && double(contact[key_.flight_height]) > 0.0;
            const double reach = uses_air ? air_reach : ground_reach;
            const double minimum = uses_air ? air_min : ground_min;
            const Vector2 target_position = contact[key_.pos];
            const double target_radius = contact[key_.radius];
            const double scan_reach = scan_radius + target_radius;
            const auto squared_distance = position.distance_squared_to(target_position);
            if (double(squared_distance) > scan_reach * scan_reach) {
                return;
            }
            const double edge = std::max(0.0, double(std::sqrt(squared_distance)) - (radius + target_radius));
            if (edge < minimum || (range_only && edge > reach)) {
                return;
            }

            double score = -edge;
            if (!favors_nearest) {
                double priority = bool(contact[key_.structure]) ? 20.0 : bool(contact[key_.worker]) ? 100.0 : 200.0;
                if (edge <= reach) {
                    priority += 50.0;
                    if (focus_triage && kind == triage_) {
                        priority += 175.0;
                    }
                    const Array &preferred = uses_air ? air_attributes : ground_attributes;
                    if (!preferred.is_empty()) {
                        const Array attributes = contact[key_.attributes];
                        const Dictionary &priorities = uses_air ? air_priorities : ground_priorities;
                        for (int64_t j = 0; j < preferred.size(); ++j) {
                            const Variant attr = preferred[j];
                            if (attributes.has(attr)) {
                                priority += double(priorities[attr]);
                            }
                        }
                    }
                }
                const Variant max_health = contact[key_.max_health];
                const double health_fraction = health.get_type() == Variant::INT && max_health.get_type() == Variant::INT
                        && int64_t(max_health) != 0 ? double(int64_t(health) / int64_t(max_health)) : double(health) / double(max_health);
                score = priority + double(contact.get(key_.target_priority, 0)) - edge * 2.5 - health_fraction * 10.0;
            }
            const int priority_class = expansion_rocks && bool(contact.get(key_.rock, false)) ? 0 : 1;
            if (priority_class < best_class || (priority_class == best_class && score <= best_score)
                    || !bool(accepts.call(contact, uses_air ? air_weapon : weapon, edge, reach))) {
                return;
            }
            best_class = priority_class;
            best_score = score;
            best = contact;
        };

        const Array owners = owner_cells.keys();
        for (int64_t i = 0; i < owners.size(); ++i) {
            const int contact_owner = owners[i];
            if (contact_owner == owner) {
                continue;
            }
            const bool rock_owner = expansion_rocks && (contact_owner == 0 || contact_owner == 4);
            if (owner != raiders && !rock_owner && contact_owner != raiders) {
                continue;
            }
            const Array bounds = owner_bounds[contact_owner];
            const Dictionary cells = owner_cells[contact_owner];
            const double reach = scan_radius + double(owner_radii[contact_owner]);
            const int x0 = std::max(cell_coord(position.x - reach), int(bounds[0]));
            const int y0 = std::max(cell_coord(position.y - reach), int(bounds[1]));
            const int x1 = std::min(cell_coord(position.x + reach), int(bounds[2]));
            const int y1 = std::min(cell_coord(position.y + reach), int(bounds[3]));
            // Keep owner, column, row and insertion order for score ties.
            // Geometry and health come from the live unit, which can change
            // after the tick-start bins are built.
            for (int x = x0; x <= x1; ++x) {
                for (int y = y0; y <= y1; ++y) {
                    const Variant found = cells.get(Vector2i(x, y), Variant());
                    if (found.get_type() != Variant::ARRAY) {
                        continue;
                    }
                    const Array tags = found;
                    for (int64_t slot = 0; slot < tags.size(); ++slot) {
                        const Variant contact = units.get(tags[slot], Variant());
                        if (contact.get_type() == Variant::DICTIONARY) {
                            consider(contact);
                        }
                    }
                }
            }
        }
        return best;
    }

protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("step", "sim", "tags", "units", "mineral_walkers", "directives",
                "tick", "dt", "default_chase"), &StarfallCombatStepper::step);
        ClassDB::bind_method(D_METHOD("rebuild_spatial", "units"), &StarfallCombatStepper::rebuild_spatial);
        ClassDB::bind_method(D_METHOD("select_hostile_target", "units", "owner_cells", "owner_bounds",
                "owner_radii", "owner", "position", "radius", "scan_radius", "weapon", "air_weapon",
                "ground_reach", "air_reach", "range_only", "favors_nearest", "expansion_rocks",
                "focus_triage", "accepts"), &StarfallCombatStepper::select_hostile_target);
    }

private:
    static constexpr int raiders = 3;
    static constexpr int cell_size = 8;

    struct Bounds {
        int min_x = std::numeric_limits<int>::max();
        int min_y = std::numeric_limits<int>::max();
        int max_x = std::numeric_limits<int>::min();
        int max_y = std::numeric_limits<int>::min();
        double max_radius = 0.0;

        void include(Vector2i cell, double radius) {
            min_x = std::min(min_x, cell.x);
            min_y = std::min(min_y, cell.y);
            max_x = std::max(max_x, cell.x);
            max_y = std::max(max_y, cell.y);
            max_radius = std::max(max_radius, radius);
        }

        Array pack() const { return Array::make(min_x, min_y, max_x, max_y); }
    };

    struct OwnerCells {
        explicit OwnerCells(int id) : owner(id) {}
        int owner;
        Dictionary cells;
        Bounds bounds;
    };

    static int cell_coord(double coordinate) {
        return static_cast<int>(std::floor(coordinate / cell_size));
    }

    static void append_to_cell(Dictionary &cells, Vector2i cell, const Variant &tag) {
        const Variant existing = cells.get(cell, Variant());
        if (existing.get_type() == Variant::ARRAY) {
            Array bucket = existing;
            bucket.append(tag);
        } else {
            cells[cell] = Array::make(tag);
        }
    }

    bool can_step(const Dictionary &unit) const {
        if (!common_kinds_.has(unit[key_.kind]) || int(unit[key_.owner]) <= 0
                || bool(unit.get(key_.burrowed, false)) || bool(unit[key_.structure])) {
            return false;
        }
        // A scripted control state can change more than this path owns.
        for (const auto &state : scripted_states_) {
            if (unit.has(state)) {
                return false;
            }
        }
        return true;
    }

    void advance_timers(Node *sim, Dictionary &unit, double dt) const {
        double time_out = unit[key_.time_out];
        const double regen = unit.get(key_.regen, 0.0);
        if (regen > 0.0 && time_out >= double(unit.get(key_.regen_delay, 0.0))) {
            const double health = unit[key_.health];
            const double max_health = unit[key_.max_health];
            if (health > 0.0 && health < max_health) {
                unit[key_.health] = std::min(max_health, health + regen * dt);
            }
        }

        decay(unit, key_.surge, dt);
        decay(unit, key_.charge, dt);
        decay(unit, key_.phase_cooldown, dt);
        decay(unit, key_.slow, dt);

        time_out += dt;
        unit[key_.time_out] = time_out;
        if (time_out >= 3.5) {
            const double max_shields = unit[key_.max_shields];
            const double shields = unit[key_.shields];
            if (max_shields > 0.0 && shields < max_shields) {
                unit[key_.shields] = std::min(max_shields, shields + 6.0 * dt);
            }
        }

        const double cooldown = unit[key_.cooldown];
        if (cooldown > 0.0) {
            unit[key_.cooldown] = std::max(0.0, cooldown - dt * double(sim->call(attack_speed_, unit)));
        }
        decay(unit, key_.pushed, dt);
    }

    void advance_orders(Node *sim, Dictionary &unit, const Dictionary &units, const Dictionary &directives,
            int64_t tick, double dt, double default_chase, Vector2 position) const {
        unit[key_.vel] = Vector2();
        const StringName attack = unit[key_.attack];
        if (attack == windup_) {
            const Variant value = units.get(unit[key_.attack_target], Variant());
            if (value.get_type() == Variant::DICTIONARY) {
                const Dictionary target = value;
                if (bool(sim->call(valid_windup_, unit, target))) {
                    const double timer = double(unit[key_.attack_timer]) - dt;
                    unit[key_.attack_timer] = timer;
                    unit[key_.facing] = (Vector2(target[key_.pos]) - position).angle();
                    if (timer <= 0.0) {
                        sim->call(end_windup_, unit, target);
                    }
                    return;
                }
            }
            unit[key_.attack] = idle_;
            unit[key_.attack_target] = 0;
        }

        const Array orders = unit[key_.orders];
        if (attack == backswing_) {
            const double remaining = double(unit[key_.attack_timer]) - dt;
            unit[key_.attack_timer] = remaining;
            if (remaining <= 0.0) {
                unit[key_.attack] = idle_;
            }
            if (!orders.is_empty() && StringName(Dictionary(orders[0])[key_.order_kind]) != move_) {
                return;
            }
        }

        if (orders.is_empty()) {
            guard(sim, unit, units, directives, tick, dt, default_chase, position);
            return;
        }
        const Dictionary order = orders[0];
        if (StringName(order.get(key_.order_kind, move_)) == move_
                && !bool(order.get(key_.waiting, false)) && !order.has(key_.escort)) {
            unit.erase(key_.guard_return);
            if (unit.erase(key_.scan_tick)) {
                unit.erase(key_.cached_target);
            }
            sim->call(move_order_, unit, order, dt);
            return;
        }
        sim->call(regular_orders_, unit, dt);
    }

    void guard(Node *sim, Dictionary &unit, const Dictionary &units, const Dictionary &directives,
            int64_t tick, double dt, double default_chase, Vector2 position) const {
        Vector2 post = position;
        if (bool(unit[key_.has_home])) {
            post = unit[key_.home];
        } else {
            unit[key_.home] = post;
            unit[key_.has_home] = true;
        }

        const bool scan_due = tick >= int64_t(unit.get(key_.scan_tick, 0));
        const int64_t cached = scan_due ? 0 : int64_t(unit.get(key_.cached_target, 0));
        const bool can_acquire = scan_due || (cached != 0 && units.has(cached));
        const double distance = position.distance_to(post);
        if (!can_acquire && distance <= 0.35) {
            unit.erase(key_.guard_return);
            return;
        }

        const double chase = unit.get(key_.chase, default_chase);
        const bool yielding = double(unit[key_.pushed]) > 0.0 || unit.has(key_.choke);
        bool range_only = bool(unit[key_.immobile]) || bool(unit[key_.worker]) || yielding || distance >= chase;
        if (!range_only) {
            const Dictionary directive = directives.get(unit[key_.owner], empty_);
            range_only = bool(directive.get(key_.enabled, false)) && String(directive.get(key_.mode, "")) == skirmish_;
        }

        const Variant enemy = can_acquire ? sim->call(acquire_, unit, range_only, empty_, post) : Variant(empty_);
        sim->call(finish_guard_, unit, enemy, dt, post, distance, chase, yielding, range_only);
    }

    static void decay(Dictionary &unit, const StringName &key, double dt) {
        const double value = unit[key];
        if (value > 0.0) {
            unit[key] = std::max(0.0, value - dt);
        }
    }

    const std::vector<StringName> scripted_states_ = {
        "expires_tick", "campaign_incapacitated", "transit_finish", "archon_warp_finish",
        "stasis_until", "recall_channel", "build_site_yield", "support",
        "harrier_descent", "construction_hop", "construction_roof_tag",
        "howitzer_transition", "vehicle_transition", "sky_transition",
        "agent_snipe", "agent_strike", "gravity_lifted_by", "gravity_lift_target",
        "siphon_target", "caustic_spray", "crawler_transition", "burrow_transition",
        "flight_transition", "brood_morph", "carapace_morph_until", "fighter_mode_until",
        "transfuse_until", "power_field_until", "power_field_transition", "energy_profile",
        "pulsar_active", "campaign_weapon", "auto_repair",
    };
    const StringName script_turn_ = "_step_unit_order", attack_speed_ = "_attack_speed_multiplier",
        valid_windup_ = "_can_continue_windup", end_windup_ = "_finish_unit_windup",
        regular_orders_ = "_step_regular_orders", move_order_ = "_step_move_order",
        acquire_ = "_acquire_automatic_target", finish_guard_ = "_finish_idle_guard",
        windup_ = "windup", backswing_ = "backswing", move_ = "move",
        monument_ = "propaganda_statue", triage_ = "triage_specialist",
        defense_drone_ = "point_defense_drone", flagship_ = "flagship_starfall";
    const String idle_ = "idle", skirmish_ = "skirmish";
    Dictionary common_kinds_;
    const Dictionary empty_;

    struct Keys {
        StringName kind = "unit_type", owner = "owner", structure = "is_structure", worker = "is_worker",
            immobile = "is_immobile", burrowed = "burrowed", pos = "pos", prev_pos = "prev_pos",
            vel = "vel", stun = "vaelis_stun_until", health = "hp", max_health = "max_hp",
            regen = "hp_regen", regen_delay = "hp_regen_delay", time_out = "out_of_combat_timer",
            surge = "surge_timer", charge = "charge_timer", phase_cooldown = "phase_cooldown",
            slow = "slow_timer", max_shields = "max_shields", shields = "shields",
            cooldown = "weapon_cooldown", pushed = "pushed_timer",
            attack = "attack_state", attack_timer = "attack_state_timer", attack_target = "attack_target_tag",
            facing = "facing", orders = "orders", order_kind = "type", waiting = "waiting_for_turn",
            escort = "_medic_escort", home = "home_pos", has_home = "has_home_pos",
            guard_return = "guard_return", scan_tick = "_auto_target_scan_tick", cached_target = "_auto_target_tag",
            chase = "guard_chase_radius", choke = "choke_yield", enabled = "enabled", mode = "mode",
            min_range = "min_range", target_priority = "target_priority", flight_height = "flight_height",
            radius = "radius", attributes = "attributes", rock = "is_destructible_rock";
    } key_;
};
} // namespace

void register_starfall_combat() {
    godot::ClassDB::register_class<StarfallCombatStepper>();
}
