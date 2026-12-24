"""Headless Blender 4.5+ script for Geges SmartBarber final 3D brand logos.

Reads exact pixel-traced contours of main:assets/images/ivon_high.png from
tools/brand/ivon_contours.json and renders:
  1. Customer full emblem (borderless matte obsidian squircle + exact G & pierced blade)
  2. Customer adaptive foreground (transparent RGBA, safe-zone scaled for Android 66/108dp)
  3. Partner full emblem (borderless cool carbon-slate squircle + exact G & blade + bold MITRA)
  4. Partner adaptive foreground (transparent RGBA, safe-zone scaled for Android 66/108dp)

Usage:
  blender --background --python tools/brand/render_3d_logos.py -- --mode draft --only partner --out /path/to/dir
  blender --background --python tools/brand/render_3d_logos.py -- --mode final --out /path/to/dir
"""

import argparse
import json
import math
import os
import pathlib
import sys
import time

import bmesh
import bpy
from mathutils import Vector

SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
CONTOURS_PATH = SCRIPT_DIR / "ivon_contours.json"
FONT_BOLD_PATH = "/usr/share/fonts/noto/NotoSans-Bold.ttf"
SVG_SCALE = 2.0 / 512.0


def svg_to_xy(sx: float, sy: float) -> tuple[float, float]:
    return ((sx - 256.0) * SVG_SCALE, (256.0 - sy) * SVG_SCALE)


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def set_smooth(obj: bpy.types.Object, smooth: bool = True) -> None:
    mesh = obj.data
    if not isinstance(mesh, bpy.types.Mesh):
        return
    for poly in mesh.polygons:
        poly.use_smooth = smooth


def add_edge_split(obj: bpy.types.Object, angle_deg: float = 36.0) -> None:
    mod = obj.modifiers.new(name="EdgeSplit", type="EDGE_SPLIT")
    mod.split_angle = math.radians(angle_deg)
    mod.use_edge_angle = True
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=mod.name)


def convert_to_mesh(obj: bpy.types.Object, smooth: bool = True) -> bpy.types.Object:
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.convert(target="MESH")
    set_smooth(obj, smooth)
    return obj


def make_poly_curve(
    name: str,
    points_xy: list[tuple[float, float]],
    *,
    extrude: float,
    bevel_depth: float,
    bevel_resolution: int = 5,
    z: float = 0.0,
    material: bpy.types.Material | None = None,
) -> bpy.types.Object:
    curve = bpy.data.curves.new(name=f"{name}_curve", type="CURVE")
    curve.dimensions = "2D"
    curve.fill_mode = "BOTH"
    curve.extrude = extrude
    curve.bevel_depth = bevel_depth
    curve.bevel_resolution = bevel_resolution
    curve.resolution_u = 16

    spline = curve.splines.new(type="POLY")
    spline.points.add(len(points_xy) - 1)
    for i, (x, y) in enumerate(points_xy):
        spline.points[i].co = (x, y, 0.0, 1.0)
    spline.use_cyclic_u = True

    obj = bpy.data.objects.new(name, curve)
    bpy.context.collection.objects.link(obj)
    obj.location.z = z
    if material is not None:
        obj.data.materials.append(material)
    return obj


def rounded_rect_points(
    half_w: float, half_h: float, radius: float, segs_per_corner: int = 24
) -> list[tuple[float, float]]:
    pts: list[tuple[float, float]] = []
    corners = [
        (half_w - radius, half_h - radius, 0.0, math.pi / 2),
        (-half_w + radius, half_h - radius, math.pi / 2, math.pi),
        (-half_w + radius, -half_h + radius, math.pi, 3 * math.pi / 2),
        (half_w - radius, -half_h + radius, 3 * math.pi / 2, 2 * math.pi),
    ]
    for cx, cy, a0, a1 in corners:
        for i in range(segs_per_corner):
            t = i / segs_per_corner
            ang = a0 + (a1 - a0) * t
            pts.append((cx + math.cos(ang) * radius, cy + math.sin(ang) * radius))
    return pts


def make_wedge_blade_xy(
    name: str,
    pts_xy: list[tuple[float, float]],
    *,
    z_base: float,
    z_heights: list[float],
    bevel_width: float,
    material: bpy.types.Material,
) -> bpy.types.Object:
    mesh = bpy.data.meshes.new(f"{name}_mesh")
    bm = bmesh.new()
    bottom_verts = [bm.verts.new((x, y, z_base)) for x, y in pts_xy]
    top_verts = [bm.verts.new((x, y, z_base + h)) for (x, y), h in zip(pts_xy, z_heights)]
    n = len(pts_xy)
    bm.faces.new(bottom_verts[::-1])
    bm.faces.new(top_verts)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new([bottom_verts[i], bottom_verts[j], top_verts[j], top_verts[i]])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if bevel_width > 0:
        bmesh.ops.bevel(
            bm,
            geom=list(bm.edges),
            offset=bevel_width,
            segments=3,
            affect="EDGES",
            clamp_overlap=True,
        )
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(material)
    set_smooth(obj, False)
    return obj


# --- Materials ---


def make_matte_tile(
    name: str,
    color_a: tuple[float, float, float],
    color_b: tuple[float, float, float],
    *,
    rough_min: float = 0.34,
    rough_max: float = 0.44,
    specular_ior: float = 0.28,
    coat_weight: float = 0.14,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    nodes = nt.nodes
    links = nt.links
    nodes.clear()

    out = nodes.new("ShaderNodeOutputMaterial")
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Metallic"].default_value = 0.12
    bsdf.inputs["Specular IOR Level"].default_value = specular_ior
    bsdf.inputs["Coat Weight"].default_value = coat_weight
    bsdf.inputs["Coat Roughness"].default_value = 0.24

    tex_coord = nodes.new("ShaderNodeTexCoord")
    mapping = nodes.new("ShaderNodeMapping")
    mapping.inputs["Rotation"].default_value = (0.0, 0.0, math.radians(-35.0))
    grad = nodes.new("ShaderNodeTexGradient")
    ramp_col = nodes.new("ShaderNodeValToRGB")
    ramp_col.color_ramp.elements[0].position = 0.10
    ramp_col.color_ramp.elements[0].color = (*color_a, 1.0)
    ramp_col.color_ramp.elements[1].position = 0.90
    ramp_col.color_ramp.elements[1].color = (*color_b, 1.0)

    noise = nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 90.0
    noise.inputs["Detail"].default_value = 5.0
    ramp_r = nodes.new("ShaderNodeMapRange")
    ramp_r.inputs["To Min"].default_value = rough_min
    ramp_r.inputs["To Max"].default_value = rough_max

    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.014
    bump.inputs["Distance"].default_value = 0.002

    links.new(tex_coord.outputs["Generated"], mapping.inputs["Vector"])
    links.new(mapping.outputs["Vector"], grad.inputs["Vector"])
    links.new(grad.outputs["Fac"], ramp_col.inputs["Fac"])
    links.new(ramp_col.outputs["Color"], bsdf.inputs["Base Color"])
    links.new(tex_coord.outputs["Object"], noise.inputs["Vector"])
    links.new(noise.outputs["Fac"], ramp_r.inputs["Value"])
    links.new(ramp_r.outputs["Result"], bsdf.inputs["Roughness"])
    links.new(noise.outputs["Fac"], bump.inputs["Height"])
    links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def make_satin_metal(
    name: str,
    color_rgb: tuple[float, float, float],
    *,
    metallic: float = 0.86,
    rough_min: float = 0.18,
    rough_max: float = 0.27,
    bump_strength: float = 0.020,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    nodes = nt.nodes
    links = nt.links
    nodes.clear()

    out = nodes.new("ShaderNodeOutputMaterial")
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Base Color"].default_value = (*color_rgb, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Coat Weight"].default_value = 0.12
    bsdf.inputs["Coat Roughness"].default_value = 0.15

    tex_coord = nodes.new("ShaderNodeTexCoord")
    mapping = nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (24.0, 200.0, 20.0)
    noise = nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 4.5
    noise.inputs["Detail"].default_value = 7.0
    ramp = nodes.new("ShaderNodeMapRange")
    ramp.inputs["To Min"].default_value = rough_min
    ramp.inputs["To Max"].default_value = rough_max

    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = bump_strength
    bump.inputs["Distance"].default_value = 0.003

    links.new(tex_coord.outputs["Object"], mapping.inputs["Vector"])
    links.new(mapping.outputs["Vector"], noise.inputs["Vector"])
    links.new(noise.outputs["Fac"], ramp.inputs["Value"])
    links.new(ramp.outputs["Result"], bsdf.inputs["Roughness"])
    links.new(noise.outputs["Fac"], bump.inputs["Height"])
    links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def make_ceramic(
    name: str,
    color_rgb: tuple[float, float, float],
    *,
    roughness: float = 0.19,
    coat_weight: float = 0.42,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color_rgb, 1.0)
    bsdf.inputs["Metallic"].default_value = 0.03
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Specular IOR Level"].default_value = 0.54
    bsdf.inputs["Coat Weight"].default_value = coat_weight
    bsdf.inputs["Coat Roughness"].default_value = 0.08
    return mat


# --- Lighting & Camera ---


def setup_world_studio(tint_rgb: tuple[float, float, float], strength: float) -> None:
    world = bpy.data.worlds.new("StudioWorld")
    bpy.context.scene.world = world
    world.use_nodes = True
    nt = world.node_tree
    nodes = nt.nodes
    links = nt.links
    nodes.clear()

    out = nodes.new("ShaderNodeOutputWorld")
    bg_refl = nodes.new("ShaderNodeBackground")
    tex_coord = nodes.new("ShaderNodeTexCoord")
    sep = nodes.new("ShaderNodeSeparateXYZ")
    ramp = nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.0
    ramp.color_ramp.elements[0].color = (tint_rgb[0] * 0.28, tint_rgb[1] * 0.28, tint_rgb[2] * 0.28, 1.0)
    ramp.color_ramp.elements[1].position = 0.72
    ramp.color_ramp.elements[1].color = (*tint_rgb, 1.0)
    bg_refl.inputs["Strength"].default_value = strength

    bg_cam = nodes.new("ShaderNodeBackground")
    bg_cam.inputs["Color"].default_value = (0.0, 0.0, 0.0, 0.0)
    bg_cam.inputs["Strength"].default_value = 0.0

    lp = nodes.new("ShaderNodeLightPath")
    mix = nodes.new("ShaderNodeMixShader")

    links.new(tex_coord.outputs["Generated"], sep.inputs["Vector"])
    links.new(sep.outputs["Z"], ramp.inputs["Fac"])
    links.new(ramp.outputs["Color"], bg_refl.inputs["Color"])
    links.new(lp.outputs["Is Camera Ray"], mix.inputs["Fac"])
    links.new(bg_refl.outputs["Background"], mix.inputs[1])
    links.new(bg_cam.outputs["Background"], mix.inputs[2])
    links.new(mix.outputs["Shader"], out.inputs["Surface"])


def add_area_light(
    name: str,
    location: tuple[float, float, float],
    target: tuple[float, float, float],
    energy: float,
    color: tuple[float, float, float],
    size_x: float,
    size_y: float,
    spread_deg: float = 75.0,
) -> bpy.types.Object:
    ldata = bpy.data.lights.new(name=name, type="AREA")
    ldata.shape = "RECTANGLE"
    ldata.size = size_x
    ldata.size_y = size_y
    ldata.energy = energy
    ldata.color = color
    ldata.spread = math.radians(spread_deg)
    obj = bpy.data.objects.new(name, ldata)
    bpy.context.collection.objects.link(obj)
    obj.location = location
    direction = Vector(target) - Vector(location)
    obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    return obj


def setup_camera(location: tuple[float, float, float], target: tuple[float, float, float], lens: float = 74.0) -> bpy.types.Object:
    cdata = bpy.data.cameras.new("Cam")
    cdata.lens = lens
    cdata.sensor_width = 36.0
    cam = bpy.data.objects.new("Cam", cdata)
    bpy.context.collection.objects.link(cam)
    cam.location = location
    direction = Vector(target) - Vector(location)
    cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.camera = cam
    return cam


def configure_render(res: int, samples: int) -> None:
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.threads_mode = "AUTO"
    scene.cycles.samples = samples
    scene.cycles.use_adaptive_sampling = True
    scene.cycles.adaptive_threshold = 0.025
    scene.cycles.use_denoising = True
    scene.cycles.denoiser = "OPENIMAGEDENOISE"
    scene.cycles.max_bounces = 6
    scene.cycles.diffuse_bounces = 2
    scene.cycles.glossy_bounces = 4
    scene.cycles.transparent_max_bounces = 4

    scene.render.resolution_x = res
    scene.render.resolution_y = res
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "8"

    scene.view_settings.view_transform = "AgX"
    try:
        scene.view_settings.look = "AgX - High Contrast"
    except TypeError:
        scene.view_settings.look = "None"
    scene.view_settings.exposure = -0.25


# --- Geometry Builders ---


def build_base_squircle(mat: bpy.types.Material, name: str = "SquircleBody") -> bpy.types.Object:
    outer_pts = rounded_rect_points(0.88, 0.88, 0.28, segs_per_corner=24)
    body = make_poly_curve(
        name,
        outer_pts,
        extrude=0.072,
        bevel_depth=0.032,
        bevel_resolution=8,
        z=-0.095,
        material=mat,
    )
    return convert_to_mesh(body, smooth=True)


def build_original_monogram(
    parent_name: str,
    contours: dict,
    *,
    scale_factor: float,
    x_offset: float,
    y_offset: float,
    z_offset: float,
    ivory_mat: bpy.types.Material,
    bronze_mat: bpy.types.Material,
    bronze_edge_mat: bpy.types.Material,
) -> bpy.types.Object:
    root = bpy.data.objects.new(parent_name, None)
    bpy.context.collection.objects.link(root)
    root.scale = (scale_factor, scale_factor, scale_factor)
    root.location = (x_offset, y_offset, z_offset)

    g_pts_xy = [svg_to_xy(sx, sy) for sx, sy in contours["g_white_512"]]
    g_obj = make_poly_curve(
        f"{parent_name}_G",
        g_pts_xy,
        extrude=0.048,
        bevel_depth=0.007,
        bevel_resolution=5,
        z=0.048,
        material=ivory_mat,
    )
    g_obj = convert_to_mesh(g_obj, smooth=True)
    add_edge_split(g_obj, 36.0)
    g_obj.parent = root

    br_xy = [svg_to_xy(sx, sy) for sx, sy in contours["blade_right_512"]]
    y_min_br = min(y for _, y in br_xy)
    br_heights = [0.112 - (y - y_min_br) * 0.14 for _, y in br_xy]
    upper_blade = make_wedge_blade_xy(
        f"{parent_name}_UpperRightBlade",
        br_xy,
        z_base=0.040,
        z_heights=br_heights,
        bevel_width=0.004,
        material=bronze_mat,
    )
    upper_blade.parent = root

    bl_c, br_c = br_xy[3], br_xy[2]
    strip_xy = [
        (bl_c[0] + 0.002, bl_c[1] + 0.018),
        (br_c[0] + 0.012, br_c[1] + 0.018),
        (br_c[0], br_c[1]),
        (bl_c[0], bl_c[1]),
    ]
    edge_strip = make_wedge_blade_xy(
        f"{parent_name}_EdgeStrip",
        strip_xy,
        z_base=0.048,
        z_heights=[0.110, 0.106, 0.098, 0.102],
        bevel_width=0.0025,
        material=bronze_edge_mat,
    )
    edge_strip.parent = root

    bl_xy = [svg_to_xy(sx, sy) for sx, sy in contours["blade_left_512"]]
    left_tail = make_wedge_blade_xy(
        f"{parent_name}_LeftTailBlade",
        bl_xy,
        z_base=0.032,
        z_heights=[0.060, 0.102, 0.092],
        bevel_width=0.0035,
        material=bronze_mat,
    )
    left_tail.parent = root
    return root


def build_mitra_text(
    name: str,
    *,
    location: tuple[float, float, float],
    size: float,
    space_char: float,
    material: bpy.types.Material,
) -> bpy.types.Object:
    font_curve = bpy.data.curves.new(name=f"{name}_curve", type="FONT")
    font_curve.body = "MITRA"
    font_curve.font = bpy.data.fonts.load(FONT_BOLD_PATH)
    font_curve.size = size
    font_curve.space_character = space_char
    font_curve.align_x = "CENTER"
    font_curve.align_y = "CENTER"
    font_curve.extrude = 0.014
    font_curve.bevel_depth = 0.0012
    font_curve.bevel_resolution = 2
    font_curve.resolution_u = 16

    text_obj = bpy.data.objects.new(name, font_curve)
    bpy.context.collection.objects.link(text_obj)
    text_obj.location = location
    text_obj.data.materials.append(material)
    text_obj = convert_to_mesh(text_obj, smooth=False)
    bm = bmesh.new()
    bm.from_mesh(text_obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0001)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(text_obj.data)
    bm.free()
    set_smooth(text_obj, False)
    return text_obj


# --- Scene Builders ---


def add_customer_lights() -> None:
    add_area_light("WarmKey", (-2.6, 2.2, 2.5), (0.0, 0.0, 0.08), energy=48.0, color=(1.0, 0.95, 0.89), size_x=2.1, size_y=1.3, spread_deg=60)
    add_area_light("SoftFront", (0.25, -0.35, 3.0), (0.0, 0.0, 0.08), energy=12.0, color=(1.0, 0.92, 0.82), size_x=2.0, size_y=1.4, spread_deg=70)
    add_area_light("CoolRim", (2.8, -1.7, 1.45), (0.0, 0.0, 0.04), energy=28.0, color=(0.84, 0.90, 1.0), size_x=1.4, size_y=2.2, spread_deg=56)
    add_area_light("BottomGlint", (-0.6, -2.9, 0.95), (0.0, 0.0, 0.02), energy=18.0, color=(1.0, 0.84, 0.62), size_x=2.2, size_y=0.7, spread_deg=68)


def add_partner_lights() -> None:
    add_area_light("CoolKey", (-2.6, 2.2, 2.55), (0.0, 0.0, 0.08), energy=50.0, color=(0.90, 0.95, 1.0), size_x=2.1, size_y=1.3, spread_deg=60)
    add_area_light("SoftFront", (0.20, -0.45, 3.0), (0.0, -0.05, 0.08), energy=14.0, color=(0.96, 0.95, 0.92), size_x=2.2, size_y=1.5, spread_deg=72)
    add_area_light("SteelRim", (2.8, -1.6, 1.45), (0.0, 0.0, 0.04), energy=32.0, color=(0.72, 0.86, 1.0), size_x=1.4, size_y=2.2, spread_deg=56)
    add_area_light("WarmBottom", (-0.5, -2.9, 0.95), (0.0, -0.15, 0.02), energy=18.0, color=(1.0, 0.86, 0.64), size_x=2.2, size_y=0.7, spread_deg=68)


def build_customer_scene(contours: dict, res: int, samples: int, *, foreground_only: bool) -> None:
    clear_scene()
    configure_render(res, samples)
    setup_world_studio((0.12, 0.11, 0.10), strength=0.22)

    tile_mat = make_matte_tile("ObsidianMatte", (0.004, 0.004, 0.004), (0.026, 0.024, 0.022), rough_min=0.34, rough_max=0.44, specular_ior=0.28, coat_weight=0.14)
    ivory_mat = make_ceramic("PearlWhite", (0.91, 0.89, 0.85), roughness=0.19, coat_weight=0.45)
    bronze_mat = make_satin_metal("HeritageBronze", (0.76, 0.47, 0.19), metallic=0.84, rough_min=0.20, rough_max=0.29)
    edge_mat = make_satin_metal("BronzeEdge", (0.92, 0.70, 0.39), metallic=0.90, rough_min=0.13, rough_max=0.20)

    if not foreground_only:
        build_base_squircle(tile_mat, "CustomerSquircle")

    build_original_monogram(
        "CustomerMonogram",
        contours,
        # Foreground-only stays comfortably inside Android 66dp/108dp adaptive circle safe zone (~58% span).
        scale_factor=0.60 if foreground_only else 0.92,
        x_offset=0.010 if foreground_only else 0.015,
        y_offset=0.003 if foreground_only else 0.005,
        z_offset=-0.022,
        ivory_mat=ivory_mat,
        bronze_mat=bronze_mat,
        bronze_edge_mat=edge_mat,
    )
    add_customer_lights()
    if foreground_only:
        setup_camera((0.0, -0.14, 4.45), (0.0, 0.0, 0.02), lens=74.0)
    else:
        setup_camera((0.0, -0.22, 4.45), (0.0, 0.0, 0.02), lens=74.0)


def build_partner_scene(contours: dict, res: int, samples: int, *, foreground_only: bool) -> None:
    clear_scene()
    configure_render(res, samples)
    setup_world_studio((0.10, 0.14, 0.20), strength=0.26)

    tile_mat = make_matte_tile("SlateMatte", (0.004, 0.008, 0.015), (0.016, 0.026, 0.040), rough_min=0.34, rough_max=0.44, specular_ior=0.28, coat_weight=0.14)
    white_mat = make_ceramic("PlatinumWhite", (0.89, 0.92, 0.95), roughness=0.19, coat_weight=0.44)
    brass_mat = make_satin_metal("PartnerBronze", (0.78, 0.50, 0.21), metallic=0.82, rough_min=0.19, rough_max=0.28)
    edge_mat = make_satin_metal("PartnerEdge", (0.94, 0.74, 0.42), metallic=0.88, rough_min=0.13, rough_max=0.20)
    mitra_mat = make_ceramic("MitraWarmIvory", (0.95, 0.90, 0.78), roughness=0.24, coat_weight=0.25)

    if not foreground_only:
        build_base_squircle(tile_mat, "PartnerSquircle")

    fg_scale = 0.64 if foreground_only else 1.0
    build_original_monogram(
        "PartnerMonogram",
        contours,
        scale_factor=0.69 * fg_scale,
        x_offset=0.016 * fg_scale,
        y_offset=0.195 * fg_scale,
        z_offset=-0.022,
        ivory_mat=white_mat,
        bronze_mat=brass_mat,
        bronze_edge_mat=edge_mat,
    )
    build_mitra_text(
        "PartnerMitraText",
        location=(0.0, -0.490 * fg_scale, 0.016),
        size=0.254 * fg_scale,
        space_char=1.18,
        material=mitra_mat,
    )
    add_partner_lights()
    if foreground_only:
        setup_camera((0.0, -0.14, 4.45), (0.0, 0.0, 0.02), lens=74.0)
    else:
        setup_camera((0.0, -0.22, 4.45), (0.0, 0.0, 0.02), lens=74.0)


def parse_args() -> argparse.Namespace:
    argv = sys.argv
    argv = argv[argv.index("--") + 1 :] if "--" in argv else []
    p = argparse.ArgumentParser()
    p.add_argument("--mode", choices=["draft", "final"], default="final")
    p.add_argument("--out", required=True)
    p.add_argument("--only", choices=["all", "customer", "partner"], default="all")
    return p.parse_args(argv)


def main() -> None:
    args = parse_args()
    os.makedirs(args.out, exist_ok=True)
    contours = json.loads(CONTOURS_PATH.read_text())

    if args.mode == "draft":
        res, samples = 512, 24
        jobs = [
            ("customer", "logo_3d_customer_draft.png", False),
            ("partner", "logo_3d_partner_draft.png", False),
        ]
    else:
        res, samples = 1024, 48
        jobs = [
            ("customer", "logo_3d_customer_1024.png", False),
            ("customer", "logo_3d_customer_fg_1024.png", True),
            ("partner", "logo_3d_partner_1024.png", False),
            ("partner", "logo_3d_partner_fg_1024.png", True),
        ]

    for kind, fname, fg in jobs:
        if args.only != "all" and args.only != kind:
            continue
        t0 = time.time()
        if kind == "customer":
            build_customer_scene(contours, res, samples, foreground_only=fg)
        else:
            build_partner_scene(contours, res, samples, foreground_only=fg)
        out_path = os.path.join(args.out, fname)
        bpy.context.scene.render.filepath = out_path
        bpy.ops.render.render(write_still=True)
        print(f"[DONE] {fname} ({res}x{res}, {samples}spp) in {time.time() - t0:.2f}s -> {out_path}")


if __name__ == "__main__":
    main()
