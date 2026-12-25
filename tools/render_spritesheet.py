#!/usr/bin/env python3
"""Reusable Blender headless 3D-to-2D 8-direction sprite sheet renderer.

Matches Combat Prototype's exact Direction8.spriteRow order:
  Row 0: East      (+90 deg)
  Row 1: SouthEast (+45 deg)
  Row 2: South     (  0 deg, facing camera)
  Row 3: SouthWest (-45 deg)
  Row 4: West      (-90 deg)
  Row 5: NorthWest (-135 deg)
  Row 6: North     (180 deg, facing away)
  Row 7: NorthEast (+135 deg)

Usage example:
  blender --background --python tools/render_spritesheet.py -- \
    --input "source_assets/Meshy_AI_Rigged_Fat_Yellow_Goblin_20261225_animate.glb" \
    --output-dir "assets/images/monsters/yellow_goblin" \
    --frame-size 128 \
    --frames 12 \
    --attach-goblin-club
"""

import argparse
import math
import os
import sys
import tempfile

import bpy
import mathutils
from PIL import Image


# Exact row order for Direction8 in lib/combat/combat_controller.dart
# Assumes model natively faces -Y (standard Mixamo / Meshy glTF import in Blender)
DIRECTION_ANGLES_DEG = [
    ("E", 90.0),    # Row 0: East
    ("SE", 45.0),   # Row 1: SouthEast
    ("S", 0.0),     # Row 2: South
    ("SW", -45.0),  # Row 3: SouthWest
    ("W", -90.0),   # Row 4: West
    ("NW", -135.0), # Row 5: NorthWest
    ("N", 180.0),   # Row 6: North
    ("NE", 135.0),  # Row 7: NorthEast
]

# Maps substring matches in Blender action names to clean output filenames
DEFAULT_CLIP_MAP = [
    ("Idle", "Idle"),
    ("Walk", "Walk"),
    ("Run", "Run"),
    ("Throw", "Attack"),
    ("Attack", "Attack"),
    ("Hit", "Hit"),
    ("Dead", "Death"),
    ("Death", "Death"),
]


def parse_args():
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []

    p = argparse.ArgumentParser(description="Render 8-direction 2D sprite sheets from a rigged GLB.")
    p.add_argument("--input", required=True, help="Path to rigged/animated .glb or .fbx file")
    p.add_argument("--output-dir", required=True, help="Directory to write PNG sprite sheets")
    p.add_argument("--frame-size", type=int, default=128, help="Tile width & height in pixels")
    p.add_argument("--frames", type=int, default=12, help="Number of animation frames per direction")
    p.add_argument("--samples", type=int, default=16, help="Cycles render samples per pixel")
    p.add_argument("--camera-pitch", type=float, default=36.0, help="Top-down camera pitch in degrees")
    p.add_argument("--ortho-scale", type=float, default=2.0, help="Orthographic camera view size in meters")
    p.add_argument("--target-z", type=float, default=0.50, help="Camera look-at height in meters")
    p.add_argument("--clips", nargs="*", default=None, help="Optional subset of output clip names (e.g. Idle Walk Attack Death)")
    p.add_argument("--attach-goblin-club", action="store_true", help="Attach a stylized stick + tied stone club to RightHand")
    p.add_argument("--attach-throw-stone", action="store_true", help="Attach a chunky gray thrown rock to RightHand during Attack grab/windup frames")
    p.add_argument("--hand-bone", default="mixamorig:RightHand", help="Bone name to attach weapon prop to")
    p.add_argument("--preview-only", action="store_true", help="Render only 1 clip (Attack) to quickly check framing")
    return p.parse_args(argv)


def make_principled_material(name, base_color, roughness=0.75, metallic=0.0):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (*base_color, 1.0)
        bsdf.inputs["Roughness"].default_value = roughness
        bsdf.inputs["Metallic"].default_value = metallic
    return mat


def create_goblin_stone_club(armature, hand_bone_name):
    """Creates a chunky, readable wooden stick + rope + stone club parented to the hand bone."""
    bone = armature.data.bones.get(hand_bone_name)
    if bone is None:
        print(f"[warn] Bone {hand_bone_name!r} not found; skipping club attachment.")
        return None

    wood_mat = make_principled_material("GoblinClubWood", (0.28, 0.16, 0.08), roughness=0.85)
    stone_mat = make_principled_material("GoblinClubStone", (0.36, 0.39, 0.43), roughness=0.82)
    rope_mat = make_principled_material("GoblinClubRope", (0.64, 0.52, 0.30), roughness=0.92)

    club_root = bpy.data.objects.new("GoblinClubRoot", None)
    bpy.context.scene.collection.objects.link(club_root)

    # 1. Slightly tapered gnarled wooden stick (local +Z along shaft from grip toward stone head)
    bpy.ops.mesh.primitive_cone_add(
        vertices=10,
        radius1=0.036,
        radius2=0.052,
        depth=0.78,
        location=(0.0, 0.0, 0.31),
    )
    shaft = bpy.context.active_object
    shaft.name = "GoblinClubShaft"
    shaft.data.materials.append(wood_mat)
    shaft.parent = club_root

    # 2. Chunky faceted gray stone tied near the tip
    bpy.ops.mesh.primitive_ico_sphere_add(
        subdivisions=1,
        radius=0.175,
        location=(0.0, 0.02, 0.62),
    )
    stone = bpy.context.active_object
    stone.name = "GoblinClubStone"
    stone.scale = (1.18, 0.94, 0.90)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    stone.data.materials.append(stone_mat)
    stone.parent = club_root

    # 3. Criss-cross rope bindings wrapping the stone onto the wooden stick
    for idx, rot in enumerate([(0.38, 0.48, 0.0), (-0.38, -0.48, 0.2), (1.48, 0.1, 0.0)]):
        bpy.ops.mesh.primitive_torus_add(
            major_segments=18,
            minor_segments=8,
            major_radius=0.155 if idx < 2 else 0.064,
            minor_radius=0.022,
            location=(0.0, 0.01, 0.61 if idx < 2 else 0.47),
            rotation=rot,
        )
        rope = bpy.context.active_object
        rope.name = f"GoblinClubRope_{idx}"
        rope.data.materials.append(rope_mat)
        rope.parent = club_root

    # Parent club root cleanly onto the hand bone!
    # In Blender bone parenting, child origin sits at the bone's TAIL in bone-local space.
    club_root.parent = armature
    club_root.parent_type = "BONE"
    club_root.parent_bone = hand_bone_name
    # Extend the stick cleanly outward from the fist along the natural club-swing axis
    club_root.location = (0.0, 0.0, 0.0)
    club_root.rotation_euler = (math.radians(95.0), math.radians(0.0), math.radians(85.0))
    return club_root


def create_thrown_stone_prop(armature, hand_bone_name):
    """Creates a chunky faceted gray rock parented to the throwing hand bone."""
    bone = armature.data.bones.get(hand_bone_name)
    if bone is None:
        print(f"[warn] Bone {hand_bone_name!r} not found; skipping thrown stone.")
        return None

    stone_mat = make_principled_material("GoblinThrownStone", (0.14, 0.155, 0.175), roughness=0.88)
    bpy.ops.mesh.primitive_ico_sphere_add(
        subdivisions=1,
        radius=0.115,
        location=(0.0, 0.0, 0.0),
    )
    stone = bpy.context.active_object
    stone.name = "GoblinThrownStoneProp"
    stone.scale = (1.15, 0.92, 0.85)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    stone.data.materials.append(stone_mat)

    stone.parent = armature
    stone.parent_type = "BONE"
    stone.parent_bone = hand_bone_name
    stone.location = (0.0, 0.04, 0.0)
    stone.hide_render = True
    return stone


def setup_scene_lighting_and_camera(args):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = args.samples
    scene.cycles.use_adaptive_sampling = True
    scene.cycles.max_bounces = 3
    scene.cycles.diffuse_bounces = 2
    scene.cycles.glossy_bounces = 1
    scene.cycles.transparent_max_bounces = 4
    scene.cycles.use_denoising = False
    scene.render.use_persistent_data = True

    scene.render.resolution_x = args.frame_size
    scene.render.resolution_y = args.frame_size
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.compression = 15

    # Crisp standard color management (vibrant yellow goblin pops on dark stone arenas)
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    scene.view_settings.exposure = 0.05

    # Soft cool-neutral ambient world fill so undersides never crush to pure black
    world = bpy.data.worlds.new("SpriteWorld")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.28, 0.30, 0.36, 1.0)
        bg.inputs["Strength"].default_value = 0.85

    # Key sun light from upper front-left (classic isometric ARPG lighting)
    key_data = bpy.data.lights.new(name="KeySun", type="SUN")
    key_data.energy = 3.2
    key_data.color = (1.0, 0.96, 0.88)
    key_data.angle = math.radians(14.0)
    key_obj = bpy.data.objects.new(name="KeySun", object_data=key_data)
    scene.collection.objects.link(key_obj)
    key_obj.rotation_euler = (math.radians(48.0), math.radians(12.0), math.radians(-32.0))

    # Cool rim light from behind-right to cleanly separate dark silhouettes from the dungeon floor
    rim_data = bpy.data.lights.new(name="RimSun", type="SUN")
    rim_data.energy = 1.15
    rim_data.color = (0.72, 0.85, 1.0)
    rim_data.angle = math.radians(22.0)
    rim_obj = bpy.data.objects.new(name="RimSun", object_data=rim_data)
    scene.collection.objects.link(rim_obj)
    rim_obj.rotation_euler = (math.radians(55.0), math.radians(0.0), math.radians(145.0))

    # Orthographic top-down isometric camera sitting on -Y looking toward +Y
    cam_data = bpy.data.cameras.new("IsoCam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = args.ortho_scale
    cam_data.clip_start = 0.1
    cam_data.clip_end = 100.0
    cam_obj = bpy.data.objects.new("IsoCam", cam_data)
    scene.collection.objects.link(cam_obj)

    dist = 8.0
    pitch_rad = math.radians(args.camera_pitch)
    cam_y = -dist * math.cos(pitch_rad)
    cam_z = args.target_z + dist * math.sin(pitch_rad)
    cam_obj.location = (0.0, cam_y, cam_z)

    target = mathutils.Vector((0.0, 0.0, args.target_z))
    direction = target - cam_obj.location
    cam_obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam_obj
    return cam_obj


def cleanup_non_character_helpers():
    """Remove unused glTF helper meshes (e.g. Icosphere in glTF_not_exported)."""
    helper_col = bpy.data.collections.get("glTF_not_exported")
    if helper_col is not None:
        for obj in list(helper_col.objects):
            bpy.data.objects.remove(obj, do_unlink=True)
        bpy.data.collections.remove(helper_col)


def resolve_actions_to_render(args):
    chosen = []
    seen_out_names = set()
    for action in sorted(bpy.data.actions, key=lambda a: a.name):
        out_name = None
        for substr, clean_name in DEFAULT_CLIP_MAP:
            if substr.lower() in action.name.lower():
                out_name = clean_name
                break
        if out_name is None:
            out_name = action.name.split("_")[0]
        if out_name in seen_out_names:
            continue
        if args.clips and out_name not in args.clips:
            continue
        if args.preview_only and out_name != "Attack":
            continue
        seen_out_names.add(out_name)
        chosen.append((out_name, action))
    return chosen


def render_clip_sheet(armature, out_name, action, args, tmp_dir, throw_stone=None):
    scene = bpy.context.scene
    if armature.animation_data is None:
        armature.animation_data_create()
    armature.animation_data.action = action

    f_start, f_end = action.frame_range
    is_looping = out_name in ("Idle", "Walk", "Run")
    num_frames = args.frames

    # For looping clips exclude duplicate last frame; for one-shot clips (Attack/Hit/Death) include end frame!
    if num_frames <= 1:
        frame_times = [f_start]
    elif is_looping:
        frame_times = [f_start + (f_end - f_start) * (i / num_frames) for i in range(num_frames)]
    else:
        frame_times = [f_start + (f_end - f_start) * (i / (num_frames - 1)) for i in range(num_frames)]

    tile = args.frame_size
    sheet = Image.new("RGBA", (tile * num_frames, tile * 8), (0, 0, 0, 0))
    frame_path = os.path.join(tmp_dir, "frame.png")

    for row_idx, (dir_label, angle_deg) in enumerate(DIRECTION_ANGLES_DEG):
        armature.rotation_mode = "XYZ"
        armature.rotation_euler = (0.0, 0.0, math.radians(angle_deg))

        for col_idx, f_val in enumerate(frame_times):
            if throw_stone is not None:
                # Show rock in gloved hand from grab (frame ~30%) through windup up to release (~66%)!
                norm_t = col_idx / max(1, num_frames - 1)
                show_stone = (out_name == "Attack") and (0.26 <= norm_t <= 0.66)
                throw_stone.hide_render = not show_stone

            f_int = int(math.floor(f_val))
            f_sub = f_val - f_int
            scene.frame_set(f_int, subframe=f_sub)
            bpy.context.view_layer.update()

            scene.render.filepath = frame_path
            bpy.ops.render.render(write_still=True)

            with Image.open(frame_path) as tile_img:
                sheet.paste(tile_img.convert("RGBA"), (col_idx * tile, row_idx * tile))

        print(f"  [{out_name}] Row {row_idx} ({dir_label}) done")

    if throw_stone is not None:
        throw_stone.hide_render = True

    os.makedirs(args.output_dir, exist_ok=True)
    out_path = os.path.join(args.output_dir, f"{out_name}.png")
    sheet.save(out_path, optimize=True)
    print(f"Saved {out_path} ({sheet.width}x{sheet.height}, {num_frames}x8)")


def main():
    args = parse_args()

    bpy.ops.wm.read_factory_settings(use_empty=True)
    ext = os.path.splitext(args.input)[1].lower()
    if ext in (".glb", ".gltf"):
        bpy.ops.import_scene.gltf(filepath=args.input)
    elif ext == ".fbx":
        bpy.ops.import_scene.fbx(filepath=args.input)
    else:
        raise RuntimeError(f"Unsupported model extension: {ext}")

    cleanup_non_character_helpers()

    armature = next((o for o in bpy.data.objects if o.type == "ARMATURE"), None)
    if armature is None:
        raise RuntimeError("No armature found in imported model!")

    # Clear any NLA strips so direct action assignment plays cleanly
    if armature.animation_data:
        for track in list(armature.animation_data.nla_tracks):
            armature.animation_data.nla_tracks.remove(track)

    if args.attach_goblin_club:
        create_goblin_stone_club(armature, args.hand_bone)
    throw_stone = None
    if args.attach_throw_stone:
        throw_stone = create_thrown_stone_prop(armature, args.hand_bone)

    setup_scene_lighting_and_camera(args)
    clips = resolve_actions_to_render(args)
    if not clips:
        raise RuntimeError("No matching animations found to render!")

    print(f"Rendering {len(clips)} clip(s) from {args.input} -> {args.output_dir}")
    with tempfile.TemporaryDirectory() as tmp_dir:
        for out_name, action in clips:
            render_clip_sheet(armature, out_name, action, args, tmp_dir, throw_stone=throw_stone)


if __name__ == "__main__":
    main()
