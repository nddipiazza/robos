extends Node3D
## Draws one building: a six-sided block that rises from the ground while it
## is being built, and a ring that shows when it's selected.

@onready var body: MeshInstance3D = $Body
@onready var ring: MeshInstance3D = $Ring


func setup(color: Color, radius: float) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	body.material_override = material
	# The scene is built for a radius of 1, so scale it to fit.
	scale = Vector3(radius, radius * 0.8, radius)


func set_selected(on: bool) -> void:
	ring.visible = on


## 0.0 for a fresh building site, 1.0 for a finished building.
func set_built_fraction(fraction: float) -> void:
	body.scale.y = lerpf(0.1, 1.0, fraction)
	body.position.y = body.scale.y * 0.5