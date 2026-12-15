#include "starfall/crowd_grid.hpp"

#include <algorithm>
#include <cmath>
#include <tuple>
#include <utility>

namespace starfall {
namespace {

int cell(float coordinate) {
    return static_cast<int>(std::floor(coordinate / CrowdGrid::cell_size));
}

bool march_contacts_sampled(std::int64_t tick, Tag tag) {
    constexpr int steer_interval = 6;
    constexpr int contact_interval = 3;
    return (tick % contact_interval + tag % contact_interval) % contact_interval == 0
        || tick % steer_interval == tag % steer_interval;
}

} // namespace

void CrowdGrid::rebuild(const std::vector<Body> &bodies) {
    bodies_ = bodies;
    indices_.clear();
    indices_.reserve(bodies.size());
    for (auto &layer : layers_) {
        layer.entries.clear();
        layer.max_radius = 0.0;
    }
    for (std::size_t index = 0; index < bodies_.size(); ++index) {
        const auto &body = bodies_[index];
        auto &layer = layers_[body.has(airborne)];
        layer.entries.push_back({cell(body.position.x), cell(body.position.y), index});
        layer.max_radius = std::max(layer.max_radius, body.radius);
        indices_.emplace(body.tag, index);
    }
    for (auto &layer : layers_) {
        std::sort(layer.entries.begin(), layer.entries.end(), [](const Entry &a, const Entry &b) {
            return std::tie(a.x, a.y, a.index) < std::tie(b.x, b.y, b.index);
        });
    }
}

bool CrowdGrid::set_position(Tag tag, Point position) {
    const auto entry = indices_.find(tag);
    if (entry == indices_.end()) {
        return false;
    }
    // GDScript indexes the position at tick start, then reads the live position.
    bodies_[entry->second].position = position;
    return true;
}

void CrowdGrid::neighbors(const Body &unit, double reach_scale, std::int64_t tick,
                          std::vector<Tag> &result) const {
    result.clear();
    if (unit.has(burrowed) && !unit.has(burrow_mobile)) {
        return;
    }

    const auto &layer = layers_[unit.has(airborne)];
    const float reach = static_cast<float>((unit.radius + layer.max_radius) * reach_scale + 0.5);
    const int first_x = cell(unit.position.x - reach);
    const int last_x = cell(unit.position.x + reach);
    const int first_y = cell(unit.position.y - reach);
    const int last_y = cell(unit.position.y + reach);
    const bool contacts_only = reach_scale == contact_scale;

    for (int x = first_x; x <= last_x; ++x) {
        const auto start = std::lower_bound(layer.entries.begin(), layer.entries.end(), std::pair{x, first_y},
            [](const Entry &entry, const std::pair<int, int> &position) {
                return std::pair{entry.x, entry.y} < position;
            });
        for (auto entry = start; entry != layer.entries.end() && entry->x == x && entry->y <= last_y; ++entry) {
            const auto &other = bodies_[entry->index];
            if (other.tag == unit.tag || other.has(walkable_structure)) {
                continue;
            }
            if (contacts_only && other.tag < unit.tag
                && (unit.has(marching) || !other.has(marching) || march_contacts_sampled(tick, other.tag))) {
                continue;
            }
            const float dx = unit.position.x - other.position.x;
            const float dy = unit.position.y - other.position.y;
            // Match Godot's single-precision Vector2 distance calculation.
            const float distance_squared = dx * dx + dy * dy;
            const double bound = (unit.radius + other.radius) * reach_scale + 0.5;
            if (distance_squared > bound * bound) {
                continue;
            }
            if (unit.has(burrowed) ? !other.has(structure) && !other.has(burrow_mobile) : other.has(burrowed)) {
                continue;
            }
            if (!other.has(structure) && (unit.has(mineral_walker) || other.has(mineral_walker))) {
                continue;
            }
            result.push_back(other.tag);
        }
    }
}

} // namespace starfall
