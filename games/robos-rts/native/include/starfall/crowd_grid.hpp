#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <unordered_map>
#include <vector>

namespace starfall {

using Tag = std::int64_t;

enum BodyFlag : std::uint32_t {
    airborne = 1u << 0,
    structure = 1u << 1,
    walkable_structure = 1u << 2,
    burrowed = 1u << 3,
    burrow_mobile = 1u << 4,
    mineral_walker = 1u << 5,
    marching = 1u << 6,
};

struct Point {
    float x;
    float y;
};

struct Body {
    Tag tag;
    Point position;
    double radius;
    std::uint32_t flags = 0;

    bool has(BodyFlag flag) const { return (flags & flag) != 0; }
};

// SimEngine supplies the blocking bodies in tick order. Positions and radii
// must be finite, radii nonnegative, and the queried cells fit in int.
class CrowdGrid {
public:
    static constexpr float cell_size = 4.0f;
    static constexpr double contact_scale = 0.92;

    void rebuild(const std::vector<Body> &bodies);
    bool set_position(Tag tag, Point position);
    void neighbors(const Body &unit, double reach_scale, std::int64_t tick,
                   std::vector<Tag> &result) const;

private:
    struct Entry {
        int x;
        int y;
        std::size_t index;
    };

    struct Layer {
        std::vector<Entry> entries;
        double max_radius = 0.0;
    };

    std::vector<Body> bodies_;
    std::array<Layer, 2> layers_;
    std::unordered_map<Tag, std::size_t> indices_;
};

} // namespace starfall
