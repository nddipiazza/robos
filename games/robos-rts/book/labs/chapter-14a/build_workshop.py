"""Rebuild the chapter's Blender checkpoint and Godot-ready Workshop."""

import argparse
from pathlib import Path
import sys

import bpy


def build(source, destination):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(source))
    garage = next(obj for obj in bpy.context.scene.objects if obj.type == "MESH")
    garage.name = "WorkshopShell"
    bpy.context.view_layer.objects.active = garage
    garage.scale = (5.4, 5.4, 5.4)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)

    bpy.ops.mesh.primitive_cube_add(size=1.0, location=(0.0, 0.0, 2.86))
    roof = bpy.context.object
    roof.name = "Surf_team_roof"
    roof.dimensions = (2.7, 1.35, 0.36)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    material = bpy.data.materials.new("RoofPaint")
    material.use_nodes = True
    paint = (0.90, 0.37, 0.035, 1.0)
    material.diffuse_color = paint
    shader = material.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = paint
    shader.inputs["Roughness"].default_value = 0.65
    roof.data.materials.append(material)

    bpy.ops.object.empty_add(type="PLAIN_AXES", location=(0.24, -3.096, 0.0))
    bpy.context.object.name = "RallyPoint"

    bpy.ops.object.select_all(action="DESELECT")
    garage.select_set(True)
    roof.select_set(True)
    bpy.context.view_layer.objects.active = roof
    bpy.ops.file.pack_all()
    destination.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(destination / "workshop.blend"), compress=True)
    bpy.ops.export_scene.gltf(
        filepath=str(destination / "workshop.glb"),
        export_format="GLB",
        export_yup=True,
        export_animations=False,
    )


if __name__ == "__main__":
    arguments = argparse.ArgumentParser(description=__doc__)
    arguments.add_argument("source", type=Path, help="building-garage.glb beside its Textures directory")
    arguments.add_argument("destination", type=Path)
    args = arguments.parse_args(sys.argv[sys.argv.index("--") + 1:])
    build(args.source.resolve(), args.destination.resolve())
