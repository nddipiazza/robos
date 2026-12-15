#include "starfall/crowd_grid.hpp"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/callable.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector2i.hpp>

#include <cmath>
#include <unordered_map>
#include <vector>

namespace {

using namespace godot;
using starfall::Tag;

constexpr int steer_ticks = 6;
constexpr int contact_ticks = 3;
constexpr double contact_slop = 0.008;
constexpr float walk_cell_size = 8.0f;
constexpr double walk_cell_clearance = 2.0;
constexpr double pi = 3.14159265358979323846;

struct Actor {
    Dictionary unit;
    std::vector<Tag> neighbors;
    Vector2 position;
    Vector2 velocity;
    Vector2 steer;
    Tag tag;
    double radius;
    double speed;
    int owner;
    int push_priority;
    std::uint32_t flags;
    bool immobile;
    bool stunned;
    bool cliff_walk;
    bool idle;
    bool orders_empty;
    bool build_site_yield;
    bool can_steer;
    bool can_contact;
    bool effect_only;
    bool queried;
    bool moved;
    bool velocity_changed;
    bool steer_changed;
    bool pushed;
    bool clear_path;

    bool has(starfall::BodyFlag flag) const { return (flags & flag) != 0; }
    starfall::Body body() const { return {tag, {position.x, position.y}, radius, flags}; }
};

bool marches_contact(Tag tag, std::int64_t tick) {
    return (tick + tag) % contact_ticks == 0 || tick % steer_ticks == tag % steer_ticks;
}

bool allied_seat(int owner) {
    return owner == 1 || owner == 2;
}

Vector2i walk_cell(Vector2 point) {
    return Vector2i((point / walk_cell_size).floor());
}

std::uint64_t cell_key(Vector2i cell) {
    return (std::uint64_t{static_cast<std::uint32_t>(cell.x)} << 32) | static_cast<std::uint32_t>(cell.y);
}

class StarfallCrowdStepper : public RefCounted {
    GDCLASS(StarfallCrowdStepper, RefCounted)

public:
    void configure(Callable open_cell, Callable ground_clip, Callable air_clip, Callable blocked,
                   Callable clear_line, Callable move_speed) {
        open_cell_ = open_cell;
        ground_clip_ = ground_clip;
        air_clip_ = air_clip;
        blocked_ = blocked;
        clear_line_ = clear_line;
        move_speed_ = move_speed;
    }

    bool step(const Array &tags, const Dictionary &units, const Dictionary &mineral_walkers,
              const Dictionary &footprints, std::int64_t tick, double dt, bool coop, bool ladder,
              std::int64_t terrain_epoch, bool nav_dirty) {
        tick_ = tick;
        dt_ = dt;
        coop_ = coop;
        nav_dirty_ = nav_dirty;
        footprints_ = footprints;
        if (terrain_epoch != terrain_epoch_) {
            terrain_epoch_ = terrain_epoch;
            open_cells_.clear();
        }
        if (!snapshot(tags, units, mineral_walkers, ladder)) {
            return false;
        }
        grid_.rebuild(bodies_);
        // The snapshot is private until both passes finish. A scripted
        // interaction can decline the batch without applying a partial move.
        for (std::size_t i = 0; i < actor_count_; ++i) {
            auto &actor = actors_[i];
            if (actor.can_steer && !steer_actor(actor)) {
                return false;
            }
        }
        for (std::size_t i = 0; i < actor_count_; ++i) {
            auto &actor = actors_[i];
            if (actor.can_contact) {
                resolve_contacts(actor);
            }
        }
        for (std::size_t i = 0; i < actor_count_; ++i) {
            auto &actor = actors_[i];
            if (actor.moved) {
                actor.unit[key_.pos] = actor.position;
            }
            if (actor.velocity_changed) {
                actor.unit[key_.vel] = actor.velocity;
            }
            if (actor.steer_changed) {
                actor.unit[key_.march_steer] = actor.steer;
            }
            if (actor.pushed) {
                actor.unit[key_.pushed_timer] = 0.35;
            }
            if (actor.clear_path) {
                Array path = actor.unit[key_.path];
                path.clear();
            }
        }
        return true;
    }

protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("configure", "open_cell", "ground_clip", "air_clip", "blocked",
                            "clear_line", "move_speed"), &StarfallCrowdStepper::configure);
        ClassDB::bind_method(D_METHOD("step", "tags", "units", "mineral_walkers", "footprints", "tick",
                            "dt", "coop", "ladder", "terrain_epoch", "nav_dirty"), &StarfallCrowdStepper::step);
    }

private:
    struct Keys {
        const StringName pos{"pos"}, vel{"vel"}, radius{"radius"}, speed{"speed"}, owner{"owner"};
        const StringName flight_height{"flight_height"}, structure{"is_structure"}, walkable{"is_walkable_structure"};
        const StringName burrowed{"burrowed"}, burrow_mobile{"burrow_mobile"}, uprooted{"crawler_uprooted"};
        const StringName orders{"orders"}, march_lane{"_march_lane"}, march_steer{"_march_steer"};
        const StringName immobile{"is_immobile"}, stun{"vaelis_stun_until"}, gas{"gas_extracting"};
        const StringName nonblocking{"nonblocking"}, road_vehicle{"campaign_road_vehicle"};
        const StringName construction_hop{"construction_hop"}, construction_roof{"construction_roof_tag"};
        const StringName unit_type{"unit_type"}, build_site_yield{"build_site_yield"}, choke_yield{"choke_yield"};
        const StringName cliff_walk{"cliff_walk"}, attributes{"attributes"}, massive{"Massive"};
        const StringName attack_state{"attack_state"}, idle{"idle"}, push_priority{"push_priority"};
        const StringName path{"path"}, pushed_timer{"pushed_timer"};
        const StringName nova{"rift_nova"}, shade{"mirage_shade"};
    } key_;

    bool snapshot(const Array &tags, const Dictionary &units, const Dictionary &mineral_walkers, bool ladder) {
        std::size_t count = 0;
        bodies_.clear();
        indices_.clear();
        if (actors_.size() < static_cast<std::size_t>(tags.size())) {
            actors_.resize(tags.size());
        }
        for (std::int64_t i = 0; i < tags.size(); ++i) {
            const Tag tag = tags[i];
            const Variant value = units.get(tag, Variant());
            if (value.get_type() != Variant::DICTIONARY) {
                continue;
            }
            const Dictionary unit = value;
            if (unit.has(key_.construction_hop)) {
                return false;
            }
            if (unit.has(key_.construction_roof) || unit.get(key_.road_vehicle, false)) {
                continue;
            }
            const bool airborne = double(unit[key_.flight_height]) > 0.0;
            const bool structure = unit[key_.structure];
            if (structure && !airborne && !unit.get(key_.uprooted, false)) {
                continue;
            }
            if (unit.has(key_.choke_yield)) {
                return false;
            }
            const bool buried = unit.get(key_.burrowed, false);
            if (ladder && !airborne && !buried && Array(unit[key_.attributes]).has(key_.massive)) {
                return false;
            }
            const bool nonblocking = unit.get(key_.nonblocking, false);
            const bool burrow_mobile = unit.get(key_.burrow_mobile, false);
            const Array orders = unit[key_.orders];
            const bool marching = !airborne && !nonblocking && !orders.is_empty()
                && Dictionary(orders[0]).has(key_.march_lane);
            const StringName kind = unit[key_.unit_type];
            auto &actor = actors_[count];
            actor.unit = unit;
            actor.tag = tag;
            actor.position = unit[key_.pos];
            actor.velocity = unit[key_.vel];
            actor.radius = unit[key_.radius];
            actor.speed = unit[key_.speed];
            actor.owner = unit[key_.owner];
            actor.push_priority = unit[key_.push_priority];
            actor.immobile = unit[key_.immobile];
            actor.stunned = std::int64_t(unit.get(key_.stun, 0)) > tick_;
            actor.cliff_walk = unit.get(key_.cliff_walk, false);
            actor.idle = StringName(unit[key_.attack_state]) == key_.idle;
            actor.orders_empty = orders.is_empty();
            actor.build_site_yield = unit.has(key_.build_site_yield);
            actor.can_steer = !actor.immobile && !actor.stunned && !unit.get(key_.gas, false);
            actor.can_contact = !nonblocking && (!buried || burrow_mobile);
            actor.effect_only = kind == key_.nova || kind == key_.shade;
            actor.flags = (airborne ? starfall::airborne : 0u) | (structure ? starfall::structure : 0u)
                | (bool(unit[key_.walkable]) ? starfall::walkable_structure : 0u)
                | (buried ? starfall::burrowed : 0u) | (burrow_mobile ? starfall::burrow_mobile : 0u)
                | (mineral_walkers.has(tag) ? starfall::mineral_walker : 0u) | (marching ? starfall::marching : 0u);
            actor.queried = actor.moved = actor.velocity_changed = actor.steer_changed = actor.pushed = actor.clear_path = false;
            actor.neighbors.clear();
            indices_.emplace(tag, count++);
            if (!nonblocking) {
                bodies_.push_back(actor.body());
            }
        }
        actor_count_ = count;
        return true;
    }

    bool open_at(Vector2 position, double radius) {
        return radius <= walk_cell_clearance && !nav_dirty_ && cell_open(walk_cell(position));
    }

    bool cell_open(Vector2i cell) {
        if (footprints_.has(cell)) {
            return false;
        }
        const auto key = cell_key(cell);
        const auto known = open_cells_.find(key);
        if (known != open_cells_.end()) {
            return known->second;
        }
        const bool open = open_cell_.call(cell);
        open_cells_.emplace(key, open);
        return open;
    }

    void move(Actor &actor, Vector2 target) {
        if (actor.stunned) {
            return;
        }
        if (actor.has(starfall::airborne)) {
            target = air_clip_.call(target, actor.radius);
        } else if (walk_cell(actor.position) != walk_cell(target) || !open_at(target, actor.radius)) {
            target = ground_clip_.call(target, actor.radius, actor.cliff_walk, actor.position);
        }
        if (target != actor.position) {
            actor.position = target;
            actor.moved = true;
            grid_.set_position(actor.tag, {target.x, target.y});
        }
    }

    bool should_yield(const Actor &actor, const Actor &other, Vector2 direction, Vector2 across) {
        if (direction.dot((other.position - actor.position).normalized()) < 0.65) {
            return false;
        }
        if (!other.orders_empty
            && (other.velocity.dot(direction) >= -0.25
                || (std::abs(direction.x) >= std::abs(direction.y) ? direction.x : direction.y) < 0.0)) {
            return false;
        }
        const auto midpoint = (actor.position + other.position) * 0.5f;
        const auto side = across * static_cast<real_t>(actor.radius + other.radius + 0.6);
        const auto first = midpoint + side;
        const auto second = midpoint - side;
        return !open_at(first, other.radius) && !open_at(second, other.radius)
            && bool(blocked_.call(first, other.radius, other.cliff_walk))
            && bool(blocked_.call(second, other.radius, other.cliff_walk));
    }

    bool steer_actor(Actor &actor) {
        const auto position = actor.position;
        const auto desired = actor.velocity;
        if (actor.effect_only) {
            move(actor, position + desired * static_cast<real_t>(dt_));
            return true;
        }
        const bool dense = actor.has(starfall::marching);
        const double desired_squared = desired.length_squared();
        const bool moving = desired_squared > 0.05;
        const bool sample_steer = !dense || tick_ % steer_ticks == actor.tag % steer_ticks;
        const bool sample_contacts = !dense || (tick_ + actor.tag) % contact_ticks == 0;
        const bool steer_now = moving && sample_steer;
        if (sample_steer || sample_contacts) {
            const double reach = steer_now ? (dense ? 1.55 : 2.0) : starfall::CrowdGrid::contact_scale;
            grid_.neighbors(actor.body(), reach, tick_, actor.neighbors);
        }
        actor.queried = true;
        Vector2 force;
        if (moving && !sample_steer) {
            const Dictionary &unit = actor.unit;
            force = unit.get(key_.march_steer, Vector2());
        }
        if (steer_now) {
            const auto direction = desired.normalized();
            const auto across = direction.orthogonal();
            const bool can_yield = !actor.has(starfall::airborne)
                && (dense || tick_ % 4 == actor.tag % 4) && !actor.build_site_yield;
            const bool allied_coop = dense && coop_ && allied_seat(actor.owner);
            for (auto tag : actor.neighbors) {
                auto &other = actors_[indices_.at(tag)];
                const auto delta = position - other.position;
                const double minimum = actor.radius + other.radius;
                const double distance_squared = delta.length_squared();
                if (distance_squared >= 4.0 * minimum * minimum) {
                    continue;
                }
                const bool same_owner = actor.owner == other.owner;
                const bool in_formation = dense && other.has(starfall::marching)
                    && (same_owner || (allied_coop && allied_seat(other.owner)));
                const bool flows = in_formation && other.velocity.dot(direction) > 0.8 * other.velocity.length()
                    && other.velocity.length_squared() > 0.05;
                if (can_yield && same_owner && !flows && !other.build_site_yield && other.idle
                    && !other.immobile && should_yield(actor, other, direction, across)) {
                    return false;
                }
                const double comfort = minimum * (flows ? 1.1 : 1.55);
                if (distance_squared >= comfort * comfort) {
                    continue;
                }
                const double distance = std::sqrt(distance_squared);
                auto normal = distance >= 0.001 ? delta / static_cast<real_t>(distance)
                    : Vector2(1, 0).rotated(static_cast<real_t>(double((actor.tag * 73) % 360) * pi / 180.0));
                if (flows) {
                    normal = across * normal.dot(across);
                }
                force += normal * static_cast<real_t>((comfort - distance) / comfort)
                    * static_cast<real_t>(actor.speed) * static_cast<real_t>(0.85);
                if (same_owner && distance < minimum * 1.25 && other.orders_empty && other.idle
                    && !other.immobile && actor.push_priority >= other.push_priority) {
                    const auto perpendicular = across.dot(other.position - position) < 0.0 ? -across : across;
                    const auto push = (perpendicular * 0.75f - normal * 0.25f).normalized();
                    move(other, other.position + push * static_cast<real_t>(actor.speed)
                        * static_cast<real_t>(dt_) * 0.9f);
                    other.pushed = true;
                }
            }
            if (dense) {
                actor.steer = force;
                actor.steer_changed = true;
            }
        }
        auto velocity = desired + force;
        if (!force.is_zero_approx()) {
            const double speed = dense ? 0.0 : double(move_speed_.call(actor.unit, position));
            const double max_squared = dense ? desired_squared : speed * speed;
            if (max_squared > 0.0 && velocity.length_squared() > max_squared) {
                velocity = velocity.normalized() * static_cast<real_t>(std::sqrt(max_squared));
            }
        }
        if (velocity.length_squared() > 0.001) {
            move(actor, position + velocity * static_cast<real_t>(dt_));
        }
        actor.velocity_changed = velocity != actor.velocity;
        actor.velocity = velocity;
        if (!actor.has(starfall::airborne) && moving && tick_ % 16 == actor.tag % 16) {
            const double minimum = actor.speed * dt_ * 0.2;
            if (position.distance_squared_to(actor.position) < minimum * minimum) {
                const Dictionary &unit = actor.unit;
                const Array path = unit[key_.path];
                if (!path.is_empty() && !bool(blocked_.call(actor.position, actor.radius, actor.cliff_walk))
                    && !bool(clear_line_.call(actor.position, path[0], actor.radius, actor.cliff_walk))) {
                    actor.clear_path = true;
                }
            }
        }
        return true;
    }

    void resolve_contacts(Actor &actor) {
        constexpr double contact_scale = starfall::CrowdGrid::contact_scale;
        if (!actor.queried) {
            grid_.neighbors(actor.body(), contact_scale, tick_, actor.neighbors);
        }
        const bool marching = actor.has(starfall::marching);
        const bool allied_coop = marching && coop_ && allied_seat(actor.owner);
        for (auto tag : actor.neighbors) {
            auto &other = actors_[indices_.at(tag)];
            const bool other_marching = other.has(starfall::marching);
            if (tag < actor.tag && (marching || !other_marching || marches_contact(tag, tick_))) {
                continue;
            }
            const auto diff = actor.position - other.position;
            const double distance_squared = diff.length_squared();
            const double radius_sum = actor.radius + other.radius;
            double minimum = radius_sum * contact_scale;
            if (distance_squared >= minimum * minimum) {
                continue;
            }
            if (marching && other_marching && (actor.owner == other.owner || (allied_coop && allied_seat(other.owner)))) {
                minimum = radius_sum * 0.78;
                const double limit = minimum - contact_slop;
                if (distance_squared >= limit * limit) {
                    continue;
                }
            }
            if (actor.immobile && other.immobile) {
                continue;
            }
            const double distance = std::sqrt(distance_squared);
            const auto normal = distance > 0.001 ? diff / static_cast<real_t>(distance) : Vector2(1, 0);
            const auto correction = normal * static_cast<real_t>(minimum - distance);
            if (other.immobile) {
                move(actor, actor.position + correction);
            } else if (actor.immobile) {
                move(other, other.position - correction);
            } else {
                move(actor, actor.position + correction * 0.5f);
                move(other, other.position - correction * 0.5f);
            }
        }
    }

    Callable open_cell_, ground_clip_, air_clip_, blocked_, clear_line_, move_speed_;
    Dictionary footprints_;
    starfall::CrowdGrid grid_;
    std::vector<Actor> actors_;
    std::vector<starfall::Body> bodies_;
    std::unordered_map<Tag, std::size_t> indices_;
    std::unordered_map<std::uint64_t, bool> open_cells_;
    std::size_t actor_count_ = 0;
    std::int64_t tick_ = 0;
    std::int64_t terrain_epoch_ = -1;
    double dt_ = 0.0;
    bool coop_ = false;
    bool nav_dirty_ = false;
};

} // namespace

void register_starfall_stepper() {
    ClassDB::register_class<StarfallCrowdStepper>();
}
