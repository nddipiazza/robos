#include "starfall/crowd_grid.hpp"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>

#include <algorithm>
#include <cmath>
#include <limits>

void register_starfall_stepper();
void register_starfall_combat();

namespace {

using namespace godot;

class StarfallCrowdGrid : public RefCounted {
    GDCLASS(StarfallCrowdGrid, RefCounted)

public:
    bool rebuild(const PackedInt64Array &tags, const PackedVector2Array &positions,
                 const PackedFloat64Array &radii, const PackedInt32Array &flags) {
        const auto size = tags.size();
        if (positions.size() != size || radii.size() != size || flags.size() != size) {
            return false;
        }
        bodies_.clear();
        bodies_.reserve(size);
        double max_radius = 0.0;
        for (std::int64_t i = 0; i < size; ++i) {
            if (!valid_position(positions[i]) || !valid_radius(radii[i])) {
                return false;
            }
            bodies_.push_back({tags[i], point(positions[i]), radii[i], static_cast<std::uint32_t>(flags[i])});
            max_radius = std::max(max_radius, radii[i]);
        }
        grid_.rebuild(bodies_);
        max_radius_ = max_radius;
        return true;
    }

    bool set_position(std::int64_t tag, Vector2 position) {
        return valid_position(position) && grid_.set_position(tag, point(position));
    }

    PackedInt64Array neighbors(std::int64_t tag, Vector2 position, double radius, std::int64_t flags,
                               double reach_scale, std::int64_t tick) {
        PackedInt64Array result;
        const double reach = (radius + max_radius_) * reach_scale + 0.5;
        if (!valid_position(position) || !valid_radius(radius) || reach_scale < 0.0
            || !valid_radius(reach)) {
            return result;
        }
        const starfall::Body unit{tag, point(position), radius, static_cast<std::uint32_t>(flags)};
        grid_.neighbors(unit, reach_scale, tick, candidates_);
        result.resize(static_cast<std::int64_t>(candidates_.size()));
        if (!candidates_.empty()) {
            std::copy(candidates_.begin(), candidates_.end(), result.ptrw());
        }
        return result;
    }

protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("rebuild", "tags", "positions", "radii", "flags"), &StarfallCrowdGrid::rebuild);
        ClassDB::bind_method(D_METHOD("set_position", "tag", "position"), &StarfallCrowdGrid::set_position);
        ClassDB::bind_method(D_METHOD("neighbors", "tag", "position", "radius", "flags", "reach_scale", "tick"),
                             &StarfallCrowdGrid::neighbors);
    }

private:
    // Leave room for both position and reach before converting to cell indices.
    static constexpr double coordinate_limit = std::numeric_limits<int>::max() / 2.0;

    static starfall::Point point(Vector2 position) {
        return {static_cast<float>(position.x), static_cast<float>(position.y)};
    }

    static bool valid_position(Vector2 position) {
        return std::abs(position.x) <= coordinate_limit && std::abs(position.y) <= coordinate_limit;
    }

    static bool valid_radius(double radius) {
        return radius >= 0.0 && radius <= coordinate_limit;
    }

    starfall::CrowdGrid grid_;
    std::vector<starfall::Body> bodies_;
    std::vector<starfall::Tag> candidates_;
    double max_radius_ = 0.0;
};

void register_starfall(ModuleInitializationLevel level) {
    if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
        ClassDB::register_class<StarfallCrowdGrid>();
        register_starfall_stepper();
        register_starfall_combat();
    }
}

void unregister_starfall(ModuleInitializationLevel) {}

} // namespace

extern "C" GDExtensionBool GDE_EXPORT starfall_native_init(
    GDExtensionInterfaceGetProcAddress get_proc_address, GDExtensionClassLibraryPtr library,
    GDExtensionInitialization *initialization) {
    godot::GDExtensionBinding::InitObject binding(get_proc_address, library, initialization);
    binding.register_initializer(register_starfall);
    binding.register_terminator(unregister_starfall);
    binding.set_minimum_library_initialization_level(godot::MODULE_INITIALIZATION_LEVEL_SCENE);
    return binding.init();
}
