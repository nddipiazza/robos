#include "starfall/crowd_grid.hpp"

#include <algorithm>
#include <chrono>
#include <iomanip>
#include <iostream>

using namespace starfall;

namespace {

void run(int count, bool choke) {
    constexpr int warmup = 60;
    constexpr int ticks = 500;
    std::vector<Body> bodies;
    std::vector<Tag> candidates;
    std::vector<double> times;
    times.reserve(ticks);
    CrowdGrid grid;
    std::size_t candidate_count = 0;
    const int columns = choke ? 8 : 20;
    const float spacing = choke ? 0.8f : 1.6f;
    for (int i = 0; i < count; ++i) {
        bodies.push_back({i + 1, {spacing * (i % columns), spacing * (i / columns)}, 0.5,
                          i % 13 == 0 ? airborne : marching});
    }

    for (int tick = -warmup; tick < ticks; ++tick) {
        const auto start = std::chrono::steady_clock::now();
        grid.rebuild(bodies);
        for (auto &unit : bodies) {
            grid.neighbors(unit, 1.55, tick + warmup, candidates);
            if (tick >= 0) {
                candidate_count += candidates.size();
            }
            unit.position.x += 0.05f;
            grid.set_position(unit.tag, unit.position);
        }
        const auto elapsed = std::chrono::steady_clock::now() - start;
        if (tick >= 0) {
            times.push_back(std::chrono::duration<double, std::milli>(elapsed).count());
        }
    }

    std::sort(times.begin(), times.end());
    std::cout << (choke ? "choke" : "open") << ',' << count << ','
              << times[ticks / 2] << ',' << times[ticks * 95 / 100 - 1] << ','
              << candidate_count / ticks << '\n';
}

} // namespace

int main() {
    std::cout << "layout,bodies,median_grid_ms,p95_grid_ms,candidates_per_tick\n";
    std::cout << std::fixed << std::setprecision(3);
    for (int count : {40, 400, 1600}) {
        run(count, false);
        run(count, true);
    }
}
