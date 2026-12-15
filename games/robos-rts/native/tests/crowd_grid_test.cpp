#include "starfall/crowd_grid.hpp"

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <iostream>
#include <random>

using namespace starfall;

namespace {

void check(bool condition, const char *message) {
    if (!condition) {
        std::cerr << message << '\n';
        std::exit(1);
    }
}

void movement_and_order() {
    CrowdGrid grid;
    const Body unit{50, {0.0f, 0.0f}, 0.5};
    std::vector<Tag> result;
    grid.rebuild({
        {9, {0.1f, 0.0f}, 0.5},
        {3, {-0.1f, -0.1f}, 0.5},
        {4, {0.2f, 0.0f}, 0.5},
        {1, {8.0f, 0.0f}, 0.5},
        {5, {0.2f, 0.0f}, 0.5, airborne},
    });
    grid.neighbors(unit, 2.0, 0, result);
    check(result == std::vector<Tag>{3, 9, 4}, "Cell and insertion order, negative cells, and air separation");

    check(grid.set_position(9, {12.0f, 0.0f}), "Known tag must update");
    check(grid.set_position(1, {0.0f, 0.0f}), "Known tag must update");
    check(!grid.set_position(100, {0.0f, 0.0f}), "Unknown tag must be rejected");
    grid.neighbors(unit, 2.0, 0, result);
    check(result == std::vector<Tag>{3, 4}, "Live positions must use tick-start cells");

    grid.rebuild({{1, {0.0f, 0.0f}, 0.5}});
    grid.neighbors(unit, 2.0, 0, result);
    check(result == std::vector<Tag>{1}, "Rebuild must replace old cells and body positions");
    grid.rebuild({});
    grid.neighbors(unit, 2.0, 0, result);
    check(result.empty(), "An empty tick must clear prior results");
}

void collision_rules() {
    CrowdGrid grid;
    std::vector<Tag> result;
    grid.rebuild({
        {3, {0.0f, 0.0f}, 0.5, marching},
        {6, {0.0f, 0.0f}, 0.5},
        {7, {0.0f, 0.0f}, 0.5, mineral_walker},
        {8, {0.0f, 0.0f}, 0.5, structure},
        {9, {0.0f, 0.0f}, 0.5, walkable_structure | structure},
        {11, {0.0f, 0.0f}, 0.5, burrowed},
        {12, {0.0f, 0.0f}, 0.5, burrowed | burrow_mobile},
    });
    Body unit{5, {0.0f, 0.0f}, 0.5};
    grid.neighbors(unit, CrowdGrid::contact_scale, 1, result);
    check(result == std::vector<Tag>{3, 6, 8}, "Regular neighbor must handle an unsampled marcher");
    grid.neighbors(unit, CrowdGrid::contact_scale, 3, result);
    check(result == std::vector<Tag>{6, 8}, "Sampled marcher handles its own smaller tag contact");
    grid.neighbors(unit, 2.0, 3, result);
    check(result == std::vector<Tag>{3, 6, 8}, "Steering must see both sides of a contact");
    unit.flags = mineral_walker;
    grid.neighbors(unit, 2.0, 3, result);
    check(result == std::vector<Tag>{8}, "Mineral walking ignores mobile bodies");
    unit.flags = burrowed;
    grid.neighbors(unit, 2.0, 3, result);
    check(result.empty(), "An immobile burrowed unit has no collision query");
    unit.flags |= burrow_mobile;
    grid.neighbors(unit, 2.0, 3, result);
    check(result == std::vector<Tag>{8, 12}, "A burrowed mover only collides with structures and burrow movers");
}

void compare_with_full_scan() {
    CrowdGrid grid;
    std::mt19937 random(617);
    std::uniform_real_distribution<float> coordinate(-35.0f, 35.0f);
    std::uniform_real_distribution<double> radius(0.2, 4.9);
    std::vector<Tag> actual;
    std::vector<Tag> expected;
    for (int tick = 0; tick < 8; ++tick) {
        std::vector<Body> bodies;
        for (Tag tag = 1; tag <= 400; ++tag) {
            bodies.push_back({tag, {coordinate(random), coordinate(random)}, radius(random),
                              tag % 7 == 0 ? airborne : 0u});
        }
        grid.rebuild(bodies);
        for (const auto &unit : bodies) {
            grid.neighbors(unit, 1.55, tick, actual);
            std::sort(actual.begin(), actual.end());
            expected.clear();
            for (const auto &other : bodies) {
                if (unit.tag == other.tag || unit.flags != other.flags) {
                    continue;
                }
                const float dx = unit.position.x - other.position.x;
                const float dy = unit.position.y - other.position.y;
                const double limit = (unit.radius + other.radius) * 1.55 + 0.5;
                if (dx * dx + dy * dy <= limit * limit) {
                    expected.push_back(other.tag);
                }
            }
            check(actual == expected, "Grid must match full scan for mixed radii on both layers");
        }
    }
}

} // namespace

int main() {
    movement_and_order();
    collision_rules();
    compare_with_full_scan();
    std::cout << "Crowd grid passed 3200 full-scan comparisons and collision rule checks\n";
}
