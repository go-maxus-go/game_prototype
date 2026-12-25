#!/usr/bin/env python3
"""Authors a custom Throw_Stone animation directly onto a Mixamo-rigged goblin GLB
and saves the updated GLB (preserving all existing meshes, textures, rig, and clips).

Choreography (frames 0..36):
  0      : Grounded ready stance (cloned from Idle frame 0)
  7..10  : Gloved right hand reaches across belly into stone satchel on left hip
  16..19 : Big overhand windup (right arm & rock pulled high behind right shoulder,
           left arm aiming forward toward target)
  23..25 : Explosive forward overhand throw / release straight toward -Y
  29     : Follow-through across body
  36     : Recover smoothly to ready stance

Usage:
  blender --background --python tools/add_throw_animation.py -- \
    --input "source_assets/Meshy_AI_Goblin_Rock_Thrower_Rigged_20261225_animate.glb"
"""

import argparse
import math
import os
import shutil
import sys
import tempfile

import bpy
import mathutils


def parse_args():
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []
    p = argparse.ArgumentParser(description="Add Throw_Stone animation to a rigged goblin GLB.")
    p.add_argument("--input", required=True, help="Path to source .glb file")
    p.add_argument("--output", default=None, help="Output .glb path (defaults to overwriting --input)")
    p.add_argument("--action-name", default="Throw_Stone_SmartRigArmature", help="Name of new animation clip")
    return p.parse_args(argv)


def world_euler_to_bone_local_quat(armature, bone_name, rx_deg, ry_deg, rz_deg):
    """Converts a world-space XYZ Euler rotation (degrees) into bone-local quaternion."""
    bone = armature.data.bones.get(bone_name)
    if bone is None:
        return mathutils.Quaternion()
    r_bone = bone.matrix_local.to_3x3()
    w_rot = mathutils.Euler(
        (math.radians(rx_deg), math.radians(ry_deg), math.radians(rz_deg)),
        "XYZ",
    ).to_matrix()
    local_mat = r_bone.inverted() @ w_rot @ r_bone
    return local_mat.to_quaternion()


def aim_bone_toward_world_dir(armature, bone_name, target_world_dir):
    """Returns bone-local quaternion rotating bone's rest Y-axis to [target_world_dir]."""
    bone = armature.data.bones.get(bone_name)
    if bone is None:
        return mathutils.Quaternion()
    r_bone = bone.matrix_local.to_3x3()
    rest_dir = (r_bone @ mathutils.Vector((0.0, 1.0, 0.0))).normalized()
    tgt = mathutils.Vector(target_world_dir).normalized()
    w_quat = rest_dir.rotation_difference(tgt)
    w_rot = w_quat.to_matrix()
    local_mat = r_bone.inverted() @ w_rot @ r_bone
    return local_mat.to_quaternion()


def set_pose_bone_quat(armature, bone_name, quat, frame):
    pb = armature.pose.bones.get(bone_name)
    if pb is None:
        return
    pb.rotation_mode = "QUATERNION"
    pb.rotation_quaternion = quat
    pb.keyframe_insert(data_path="rotation_quaternion", frame=frame)


def set_pose_bone_loc(armature, bone_name, loc, frame):
    pb = armature.pose.bones.get(bone_name)
    if pb is None:
        return
    pb.location = loc
    pb.keyframe_insert(data_path="location", frame=frame)


def main():
    args = parse_args()
    out_path = args.output or args.input

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=args.input)

    arm = next((o for o in bpy.data.objects if o.type == "ARMATURE"), None)
    if arm is None:
        raise RuntimeError("No armature found in GLB!")

    if arm.animation_data is None:
        arm.animation_data_create()

    # Sample frame 0 of Idle (if present) as the grounded base pose for legs/feet/fingers
    idle_action = next(
        (a for a in bpy.data.actions if "idle" in a.name.lower()),
        None,
    )
    base_quats = {}
    base_hips_loc = mathutils.Vector((0.0, 0.0, 0.0))
    if idle_action is not None:
        arm.animation_data.action = idle_action
        bpy.context.scene.frame_set(0)
        bpy.context.view_layer.update()
        for pb in arm.pose.bones:
            pb.rotation_mode = "QUATERNION"
            base_quats[pb.name] = pb.rotation_quaternion.copy()
        hips_pb = arm.pose.bones.get("mixamorig:Hips")
        if hips_pb:
            base_hips_loc = hips_pb.location.copy()

    # Remove any previous Throw_Stone action so re-running stays clean
    existing = bpy.data.actions.get(args.action_name)
    if existing is not None:
        bpy.data.actions.remove(existing)

    throw_action = bpy.data.actions.new(name=args.action_name)
    throw_action.use_fake_user = True
    arm.animation_data.action = throw_action

    # Keyframe timestamps (30 fps -> 36 frames = 1.2s)
    # 0: ready, 8: reach bag, 11: grab stone, 17: big overhead windup,
    # 20: hold peak, 24: explosive forward release, 29: follow-through, 36: recover
    keyframes = [0, 8, 11, 17, 20, 24, 29, 36]

    # First stamp the grounded base pose (legs/feet/fingers) across all keyframes
    for fr in keyframes:
        for pb in arm.pose.bones:
            pb.rotation_mode = "QUATERNION"
            pb.rotation_quaternion = base_quats.get(pb.name, mathutils.Quaternion())
            pb.keyframe_insert(data_path="rotation_quaternion", frame=fr)
        set_pose_bone_loc(arm, "mixamorig:Hips", base_hips_loc.copy(), fr)

    # Helper: compose world-space delta rotation on top of rest pose for torso/head/arms
    # Reminder: goblin faces -Y, +Z is up, -X is goblin's right, +X is goblin's left (bag hip!)
    def pose_frame(
        frame,
        hips_offset=(0.0, 0.0, 0.0),
        hips_rot=(0.0, 0.0, 0.0),
        spine_rot=(0.0, 0.0, 0.0),
        spine1_rot=(0.0, 0.0, 0.0),
        spine2_rot=(0.0, 0.0, 0.0),
        head_rot=(0.0, 0.0, 0.0),
        r_shoulder_rot=(0.0, 0.0, 0.0),
        r_arm_dir=None,
        r_forearm_dir=None,
        l_arm_dir=None,
        l_forearm_dir=None,
    ):
        # Hips offset in bone-local coords (for Hips, local Y is world +Z, local Z is world -Y)
        hips_bone = arm.data.bones.get("mixamorig:Hips")
        if hips_bone:
            r_h = hips_bone.matrix_local.to_3x3()
            local_off = r_h.inverted() @ mathutils.Vector(hips_offset)
            set_pose_bone_loc(arm, "mixamorig:Hips", base_hips_loc + local_off, frame)

        for bname, rot in [
            ("mixamorig:Hips", hips_rot),
            ("mixamorig:Spine", spine_rot),
            ("mixamorig:Spine1", spine1_rot),
            ("mixamorig:Spine2", spine2_rot),
            ("mixamorig:Head", head_rot),
            ("mixamorig:RightShoulder", r_shoulder_rot),
        ]:
            q = world_euler_to_bone_local_quat(arm, bname, *rot)
            set_pose_bone_quat(arm, bname, q, frame)

        # Arms: aim UpperArm in world space (accounting for parent torso twist!), then ForeArm
        torso_z = hips_rot[2] + spine_rot[2] + spine1_rot[2] + spine2_rot[2]
        torso_x = hips_rot[0] + spine_rot[0] + spine1_rot[0] + spine2_rot[0]
        inv_torso = mathutils.Euler(
            (math.radians(-torso_x), 0.0, math.radians(-torso_z)), "XYZ"
        ).to_matrix()

        if r_arm_dir is not None:
            adj_arm = inv_torso @ mathutils.Vector(r_arm_dir)
            q_arm = aim_bone_toward_world_dir(arm, "mixamorig:RightArm", adj_arm)
            set_pose_bone_quat(arm, "mixamorig:RightArm", q_arm, frame)

            if r_forearm_dir is not None:
                # Compute relative rotation from aimed RightArm to desired ForeArm world direction
                arm_b = arm.data.bones["mixamorig:RightArm"]
                fa_b = arm.data.bones["mixamorig:RightForeArm"]
                r_arm_rest = arm_b.matrix_local.to_3x3()
                r_fa_rest = fa_b.matrix_local.to_3x3()
                arm_world_mat = r_arm_rest @ q_arm.to_matrix() @ r_arm_rest.inverted()
                fa_current_dir = (arm_world_mat @ (r_fa_rest @ mathutils.Vector((0, 1, 0)))).normalized()
                adj_fa = (inv_torso @ mathutils.Vector(r_forearm_dir)).normalized()
                w_delta = fa_current_dir.rotation_difference(adj_fa).to_matrix()
                fa_basis = arm_world_mat @ r_fa_rest
                q_fa = (fa_basis.inverted() @ w_delta @ fa_basis).to_quaternion()
                set_pose_bone_quat(arm, "mixamorig:RightForeArm", q_fa, frame)

        if l_arm_dir is not None:
            adj_l = inv_torso @ mathutils.Vector(l_arm_dir)
            q_l = aim_bone_toward_world_dir(arm, "mixamorig:LeftArm", adj_l)
            set_pose_bone_quat(arm, "mixamorig:LeftArm", q_l, frame)

            if l_forearm_dir is not None:
                arm_b = arm.data.bones["mixamorig:LeftArm"]
                fa_b = arm.data.bones["mixamorig:LeftForeArm"]
                r_arm_rest = arm_b.matrix_local.to_3x3()
                r_fa_rest = fa_b.matrix_local.to_3x3()
                arm_world_mat = r_arm_rest @ q_l.to_matrix() @ r_arm_rest.inverted()
                fa_current_dir = (arm_world_mat @ (r_fa_rest @ mathutils.Vector((0, 1, 0)))).normalized()
                adj_fa = (inv_torso @ mathutils.Vector(l_forearm_dir)).normalized()
                w_delta = fa_current_dir.rotation_difference(adj_fa).to_matrix()
                fa_basis = arm_world_mat @ r_fa_rest
                q_fa = (fa_basis.inverted() @ w_delta @ fa_basis).to_quaternion()
                set_pose_bone_quat(arm, "mixamorig:LeftForeArm", q_fa, frame)

    # Frame 0: Ready combat stance
    pose_frame(
        0,
        hips_rot=(0.0, 0.0, -5.0),
        spine_rot=(-4.0, 0.0, 0.0),
        r_arm_dir=(-0.65, -0.30, -0.70),
        r_forearm_dir=(-0.20, -0.85, -0.35),
        l_arm_dir=(0.65, -0.25, -0.72),
        l_forearm_dir=(0.35, -0.75, -0.50),
    )

    # Frame 8: Reach gloved right hand across belly into stone bag on left hip (+X, -Y, -Z)
    pose_frame(
        8,
        hips_offset=(0.0, -0.02, -0.03),
        hips_rot=(-5.0, 0.0, 8.0),
        spine_rot=(-8.0, 0.0, 10.0),
        spine1_rot=(-8.0, 0.0, 12.0),
        head_rot=(-10.0, 0.0, -18.0),
        r_arm_dir=(0.20, -0.65, -0.73),
        r_forearm_dir=(0.82, -0.28, -0.48),
        l_arm_dir=(0.85, 0.25, -0.45),
        l_forearm_dir=(0.75, 0.30, -0.55),
    )

    # Frame 11: Dip & grab rock from bag
    pose_frame(
        11,
        hips_offset=(0.0, -0.02, -0.04),
        hips_rot=(-6.0, 0.0, 10.0),
        spine_rot=(-9.0, 0.0, 12.0),
        spine1_rot=(-9.0, 0.0, 14.0),
        head_rot=(-12.0, 0.0, -22.0),
        r_arm_dir=(0.28, -0.62, -0.73),
        r_forearm_dir=(0.88, -0.22, -0.42),
        l_arm_dir=(0.88, 0.30, -0.38),
        l_forearm_dir=(0.80, 0.35, -0.45),
    )

    # Frame 17: Dramatic overhand windup — pull rock HIGH & BACK behind right shoulder!
    # Left arm points straight forward (-Y) to aim at the hero!
    pose_frame(
        17,
        hips_offset=(0.02, 0.04, 0.01),
        hips_rot=(5.0, 0.0, -14.0),
        spine_rot=(7.0, 0.0, -14.0),
        spine1_rot=(8.0, 0.0, -14.0),
        head_rot=(-12.0, 0.0, 36.0),
        r_arm_dir=(-0.72, 0.50, 0.48),
        r_forearm_dir=(-0.22, 0.42, 0.88),
        l_arm_dir=(0.28, -0.92, 0.15),
        l_forearm_dir=(0.10, -0.98, 0.12),
    )

    # Frame 20: Peak cocked coil right before snap
    pose_frame(
        20,
        hips_offset=(0.02, 0.05, 0.02),
        hips_rot=(6.0, 0.0, -16.0),
        spine_rot=(8.0, 0.0, -16.0),
        spine1_rot=(9.0, 0.0, -16.0),
        head_rot=(-14.0, 0.0, 42.0),
        r_arm_dir=(-0.68, 0.56, 0.52),
        r_forearm_dir=(-0.15, 0.52, 0.84),
        l_arm_dir=(0.25, -0.94, 0.18),
        l_forearm_dir=(0.08, -0.99, 0.14),
    )

    # Frame 24: EXPLOSIVE OVERHAND RELEASE straight forward toward -Y!
    pose_frame(
        24,
        hips_offset=(-0.01, -0.07, -0.03),
        hips_rot=(-8.0, 0.0, 12.0),
        spine_rot=(-10.0, 0.0, 12.0),
        spine1_rot=(-12.0, 0.0, 12.0),
        head_rot=(18.0, 0.0, -30.0),
        r_arm_dir=(-0.22, -0.94, 0.24),
        r_forearm_dir=(-0.08, -0.99, 0.10),
        l_arm_dir=(0.70, 0.55, -0.45),
        l_forearm_dir=(0.60, 0.62, -0.50),
    )

    # Frame 29: Follow-through swing down & across
    pose_frame(
        29,
        hips_offset=(0.0, -0.05, -0.03),
        hips_rot=(-6.0, 0.0, 14.0),
        spine_rot=(-8.0, 0.0, 10.0),
        spine1_rot=(-8.0, 0.0, 8.0),
        head_rot=(12.0, 0.0, -24.0),
        r_arm_dir=(0.15, -0.78, -0.60),
        r_forearm_dir=(0.45, -0.68, -0.58),
        l_arm_dir=(0.75, 0.35, -0.55),
        l_forearm_dir=(0.65, 0.20, -0.72),
    )

    # Frame 36: Recover back to ready stance
    pose_frame(
        36,
        hips_rot=(0.0, 0.0, -5.0),
        spine_rot=(-4.0, 0.0, 0.0),
        r_arm_dir=(-0.65, -0.30, -0.70),
        r_forearm_dir=(-0.20, -0.85, -0.35),
        l_arm_dir=(0.65, -0.25, -0.72),
        l_forearm_dir=(0.35, -0.75, -0.50),
    )

    # Smooth Bezier interpolation on all fcurves
    for fc in throw_action.fcurves:
        for kp in fc.keyframe_points:
            kp.interpolation = "BEZIER"
            kp.handle_left_type = "AUTO_CLAMPED"
            kp.handle_right_type = "AUTO_CLAMPED"

    # Push every action onto its own muted NLA track so glTF exporter writes ALL clips!
    for track in list(arm.animation_data.nla_tracks):
        arm.animation_data.nla_tracks.remove(track)
    arm.animation_data.action = None

    for act in sorted(bpy.data.actions, key=lambda a: a.name):
        track = arm.animation_data.nla_tracks.new()
        track.name = act.name
        start_f = int(math.floor(act.frame_range[0]))
        strip = track.strips.new(act.name, start_f, act)
        strip.name = act.name

    # Export atomically to temp file first, then overwrite target safely
    with tempfile.TemporaryDirectory() as tmp_dir:
        tmp_glb = os.path.join(tmp_dir, "out.glb")
        bpy.ops.export_scene.gltf(
            filepath=tmp_glb,
            export_format="GLB",
            export_animations=True,
            export_nla_strips=True,
            export_nla_strips_merged_animation_name="",
            export_image_format="AUTO",
        )
        shutil.copy2(tmp_glb, out_path)

    print(f"Saved updated GLB with {len(bpy.data.actions)} animations -> {out_path}")
    for act in sorted(bpy.data.actions, key=lambda a: a.name):
        print(f"  - {act.name} ({act.frame_range[0]:.1f}..{act.frame_range[1]:.1f})")


if __name__ == "__main__":
    main()
