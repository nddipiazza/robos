extends Node3D
## Draws one unit: a coloured body and a ring that shows when it's selected.

@onready var body: MeshInstance3D = $Body
@onready var ring: MeshInstance3D = $Ring


func setup(color: Color, radius: float) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	body.material_override = material
	# The scene is built for a unit of radius 0.5, so scale it to fit.
	scale = Vector3.ONE * (radius / 0.5)


func set_selected(on: bool) -> void:
	ring.visible = on
