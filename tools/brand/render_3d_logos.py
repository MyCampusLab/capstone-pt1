"""Procedural headless Blender 4.5+ script for Geges SmartBarber 3D brand emblems.

Usage:
  blender --background --python tools/brand/render_3d_logos.py -- --mode draft --out /path/to/dir
  blender --background --python tools/brand/render_3d_logos.py -- --mode final --out /path/to/dir
"""

import argparse
import math
import os
import sys
import time

import bmesh
import bpy
from mathutils import Matrix, Vector

SVG_SCALE = 2.0 / 512.0


def svg_to_xy(sx: float, sy: float) -> tuple[float, float]:
    return ((sx - 256.0) * SVG_SCALE, (256.0 - sy) * SVG_SCALE)


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def set_smooth_with_bevel_normals(obj: bpy.types.Object) -> None:
    mesh = obj.data
    if not isinstance(mesh, bpy.types.Mesh):
        return
    for poly in mesh.polygons:
        poly.use_smooth = True


def convert_to_mesh(obj: bpy.types.Object) -> bpy.types.Object:
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.convert(target="MESH")
    set_smooth_with_bevel_normals(obj)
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
    fill_mode: str = "BOTH",
) -> bpy.types.Object:
    curve = bpy.data.curves.new(name=f"{name}_curve", type="CURVE")
    curve.dimensions = "2D"
    curve.fill_mode = fill_mode
    curve.extrude = extrude
    curve.bevel_depth = bevel_depth
    curve.bevel_resolution = bevel_resolution
    curve.resolution_u = 24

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


def make_ring_curve(
    name: str,
    outer_xy: list[tuple[float, float]],
    inner_xy: list[tuple[float, float]],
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

    for pts in (outer_xy, inner_xy):
        spline = curve.splines.new(type="POLY")
        spline.points.add(len(pts) - 1)
        for i, (x, y) in enumerate(pts):
            spline.points[i].co = (x, y, 0.0, 1.0)
        spline.use_cyclic_u = True

    obj = bpy.data.objects.new(name, curve)
    bpy.context.collection.objects.link(obj)
    obj.location.z = z
    if material is not None:
        obj.data.materials.append(material)
    return obj


def rounded_rect_points(
    half_w: float, half_h: float, radius: float, segs_per_corner: int = 16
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


def octagon_points(inset: float, cut: float) -> list[tuple[float, float]]:
    lo = inset
    hi = 512.0 - inset
    raw = [
        (lo + cut, lo),
        (hi - cut, lo),
        (hi, lo + cut),
        (hi, hi - cut),
        (hi - cut, hi),
        (lo + cut, hi),
        (lo, hi - cut),
        (lo, lo + cut),
    ]
    return [svg_to_xy(sx, sy) for sx, sy in raw]


def monogram_g_points() -> list[tuple[float, float]]:
    """Exact seamless G contour matching assets/brand/logo_*.svg."""
    cx, cy = 256.0, 256.0
    r_out = 146.0
    r_in = 86.0

    # SVG angles (Y-down screen space) matching logo_customer.svg arcs
    a_out_start = math.atan2(158.31 - cy, 364.50 - cx)
    a_out_end = math.atan2(324.40 - cy, 384.99 - cx)
    # Sweep=0 (counter-clockwise in Y-down = decreasing angle through top/left/bottom)
    sweep_out = a_out_end - a_out_start - 2.0 * math.pi

    pts_svg: list[tuple[float, float]] = []
    steps_out = 96
    for i in range(steps_out + 1):
        ang = a_out_start + sweep_out * (i / steps_out)
        pts_svg.append((cx + math.cos(ang) * r_out, cy + math.sin(ang) * r_out))

    pts_svg.extend([
        (411.99, 274.0),
        (242.0, 274.0),
        (216.0, 324.40),
        (308.13, 324.40),
    ])

    a_in_start = math.atan2(324.40 - cy, 308.13 - cx)
    a_in_end = math.atan2(198.45 - cy, 319.91 - cx)
    # Sweep=1 (clockwise in Y-down = increasing angle through bottom/left/top)
    sweep_in = (2.0 * math.pi) - (a_in_start - a_in_end)
    steps_in = 72
    for i in range(1, steps_in):
        ang = a_in_start + sweep_in * (i / steps_in)
        pts_svg.append((cx + math.cos(ang) * r_in, cy + math.sin(ang) * r_in))

    return [svg_to_xy(sx, sy) for sx, sy in pts_svg]


def make_wedge_blade(
    name: str,
    pts_top_svg: list[tuple[float, float]],
    *,
    z_base: float,
    z_heights: list[float],
    bevel_width: float,
    material: bpy.types.Material,
) -> bpy.types.Object:
    """Build a crisp faceted 3D razor blade wedge with distinct specular planes."""
    mesh = bpy.data.meshes.new(f"{name}_mesh")
    bm = bmesh.new()
    bottom_verts = [bm.verts.new((*svg_to_xy(sx, sy), z_base)) for sx, sy in pts_top_svg]
    top_verts = [
        bm.verts.new((*svg_to_xy(sx, sy), z_base + h))
        for (sx, sy), h in zip(pts_top_svg, z_heights)
    ]
    n = len(pts_top_svg)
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
    for poly in mesh.polygons:
        poly.use_smooth = False
    return obj


# --- Materials ---


def make_brushed_metal(
    name: str,
    color_rgb: tuple[float, float, float],
    *,
    metallic: float = 0.96,
    rough_min: float = 0.16,
    rough_max: float = 0.28,
    stretch_x: float = 28.0,
    bump_strength: float = 0.035,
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
    bsdf.inputs["Coat Roughness"].default_value = 0.14

    tex_coord = nodes.new("ShaderNodeTexCoord")
    mapping = nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (stretch_x, 220.0, 20.0)
    noise = nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 4.5
    noise.inputs["Detail"].default_value = 8.0
    noise.inputs["Roughness"].default_value = 0.55

    ramp = nodes.new("ShaderNodeMapRange")
    ramp.inputs["To Min"].default_value = rough_min
    ramp.inputs["To Max"].default_value = rough_max

    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = bump_strength
    bump.inputs["Distance"].default_value = 0.004

    links.new(tex_coord.outputs["Object"], mapping.inputs["Vector"])
    links.new(mapping.outputs["Vector"], noise.inputs["Vector"])
    links.new(noise.outputs["Fac"], ramp.inputs["Value"])
    links.new(ramp.outputs["Result"], bsdf.inputs["Roughness"])
    links.new(noise.outputs["Fac"], bump.inputs["Height"])
    links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def make_obsidian_ceramic(
    name: str,
    color_rgb: tuple[float, float, float],
    *,
    rough_min: float = 0.28,
    rough_max: float = 0.39,
    coat_weight: float = 0.25,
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
    bsdf.inputs["Metallic"].default_value = 0.14
    bsdf.inputs["Specular IOR Level"].default_value = 0.55
    bsdf.inputs["Coat Weight"].default_value = coat_weight
    bsdf.inputs["Coat Roughness"].default_value = 0.20

    tex_coord = nodes.new("ShaderNodeTexCoord")
    noise = nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 65.0
    noise.inputs["Detail"].default_value = 6.0
    ramp = nodes.new("ShaderNodeMapRange")
    ramp.inputs["To Min"].default_value = rough_min
    ramp.inputs["To Max"].default_value = rough_max

    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.025
    bump.inputs["Distance"].default_value = 0.002

    links.new(tex_coord.outputs["Object"], noise.inputs["Vector"])
    links.new(noise.outputs["Fac"], ramp.inputs["Value"])
    links.new(ramp.outputs["Result"], bsdf.inputs["Roughness"])
    links.new(noise.outputs["Fac"], bump.inputs["Height"])
    links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def make_pearl_ceramic(
    name: str,
    color_rgb: tuple[float, float, float],
    *,
    roughness: float = 0.20,
    coat_weight: float = 0.65,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color_rgb, 1.0)
    bsdf.inputs["Metallic"].default_value = 0.06
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Specular IOR Level"].default_value = 0.58
    bsdf.inputs["Coat Weight"].default_value = coat_weight
    bsdf.inputs["Coat Roughness"].default_value = 0.07
    bsdf.inputs["Subsurface Weight"].default_value = 0.04
    return mat


def make_emerald_jewel(name: str) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.002, 0.25, 0.11, 1.0)
    bsdf.inputs["Metallic"].default_value = 0.04
    bsdf.inputs["Roughness"].default_value = 0.04
    bsdf.inputs["Coat Weight"].default_value = 1.0
    bsdf.inputs["Coat Roughness"].default_value = 0.02
    bsdf.inputs["Emission Color"].default_value = (0.005, 0.65, 0.28, 1.0)
    bsdf.inputs["Emission Strength"].default_value = 0.55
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
    ramp.color_ramp.elements[0].color = (tint_rgb[0] * 0.25, tint_rgb[1] * 0.25, tint_rgb[2] * 0.25, 1.0)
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
    spread_deg: float = 85.0,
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


def setup_camera(location: tuple[float, float, float], target: tuple[float, float, float], lens: float = 72.0) -> bpy.types.Object:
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


def configure_render(res: int, samples: int, view_look: str = "AgX - Medium High Contrast") -> None:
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
        scene.view_settings.look = view_look
    except TypeError:
        scene.view_settings.look = "None"
    scene.view_settings.exposure = -0.35


# --- Shared Monogram Assembly ---


def build_monogram_group(
    parent_name: str,
    *,
    scale_factor: float,
    z_offset: float,
    ivory_mat: bpy.types.Material,
    brass_upper_mat: bpy.types.Material,
    brass_edge_mat: bpy.types.Material,
) -> bpy.types.Object:
    root = bpy.data.objects.new(parent_name, None)
    bpy.context.collection.objects.link(root)
    root.scale = (scale_factor, scale_factor, scale_factor)
    root.location.z = z_offset

    g_obj = make_poly_curve(
        f"{parent_name}_G",
        monogram_g_points(),
        extrude=0.056,
        bevel_depth=0.017,
        bevel_resolution=6,
        z=0.056,
        material=ivory_mat,
    )
    g_obj = convert_to_mesh(g_obj)
    g_obj.parent = root

    # Upper brushed brass blade facet — strictly coplanar plane sloping up to ridge at y=256
    upper_pts = [(246, 238), (448, 217), (425, 256), (232, 256)]
    upper_blade = make_wedge_blade(
        f"{parent_name}_UpperBlade",
        upper_pts,
        z_base=0.048,
        z_heights=[0.130 + (y - 256.0) * 0.00145 for _, y in upper_pts],
        bevel_width=0.007,
        material=brass_upper_mat,
    )
    upper_blade.parent = root

    # Lower honed cutting edge facet — strictly coplanar wedge sloping down from ridge at y=256
    lower_pts = [(232, 256), (425, 256), (412, 276), (240, 276)]
    lower_edge = make_wedge_blade(
        f"{parent_name}_LowerEdge",
        lower_pts,
        z_base=0.048,
        z_heights=[0.130 - (y - 256.0) * 0.0028 for _, y in lower_pts],
        bevel_width=0.005,
        material=brass_edge_mat,
    )
    lower_edge.parent = root

    # Left tang spur balancing the silhouette
    left_tang = make_wedge_blade(
        f"{parent_name}_LeftTang",
        [(62, 276), (116, 249), (120, 276)],
        z_base=0.046,
        z_heights=[0.072, 0.118, 0.105],
        bevel_width=0.007,
        material=brass_upper_mat,
    )
    left_tang.parent = root

    return root


# --- Emblem Builders ---


def build_customer_scene(res: int, samples: int, cam_dist: float) -> None:
    clear_scene()
    configure_render(res, samples, view_look="AgX - High Contrast")
    setup_world_studio((0.14, 0.11, 0.08), strength=0.22)

    obsidian_mat = make_obsidian_ceramic(
        "ObsidianBody", (0.008, 0.007, 0.006), rough_min=0.30, rough_max=0.40, coat_weight=0.16
    )
    obsidian_inner_mat = make_obsidian_ceramic(
        "ObsidianWell", (0.004, 0.004, 0.004), rough_min=0.44, rough_max=0.54, coat_weight=0.05
    )
    brass_rim_mat = make_brushed_metal(
        "ChampagneBrassRim", (0.68, 0.45, 0.19), metallic=0.97, rough_min=0.19, rough_max=0.28
    )
    brass_upper_mat = make_brushed_metal(
        "ChampagneBrassBlade", (0.72, 0.48, 0.20), metallic=0.97, rough_min=0.18, rough_max=0.27
    )
    brass_edge_mat = make_brushed_metal(
        "ChampagneBrassEdge", (0.86, 0.67, 0.37), metallic=0.98, rough_min=0.12, rough_max=0.19, bump_strength=0.018
    )
    ivory_mat = make_pearl_ceramic("PearlIvory", (0.82, 0.77, 0.69), roughness=0.22, coat_weight=0.45)

    # Outer beveled volcanic-obsidian squircle medallion
    outer_pts = rounded_rect_points(0.86, 0.86, 0.34, segs_per_corner=20)
    body = make_poly_curve(
        "CustomerMedallion",
        outer_pts,
        extrude=0.088,
        bevel_depth=0.036,
        bevel_resolution=7,
        z=-0.095,
        material=obsidian_mat,
    )
    convert_to_mesh(body)

    # Recessed dark inner dial face
    well_pts = rounded_rect_points(0.74, 0.74, 0.27, segs_per_corner=18)
    well = make_poly_curve(
        "CustomerWell",
        well_pts,
        extrude=0.014,
        bevel_depth=0.012,
        bevel_resolution=4,
        z=0.012,
        material=obsidian_inner_mat,
    )
    convert_to_mesh(well)

    # Inlaid champagne-brass bevel trim ring framing the medallion shoulder
    ring_outer = rounded_rect_points(0.785, 0.785, 0.295, segs_per_corner=18)
    ring_inner = rounded_rect_points(0.745, 0.745, 0.272, segs_per_corner=18)
    trim = make_ring_curve(
        "CustomerBrassTrim",
        ring_outer,
        ring_inner,
        extrude=0.020,
        bevel_depth=0.008,
        bevel_resolution=5,
        z=0.018,
        material=brass_rim_mat,
    )
    convert_to_mesh(trim)

    # Sculpted G + two-facet brass razor blade raised cleanly above medallion face
    build_monogram_group(
        "CustomerMonogram",
        scale_factor=0.92,
        z_offset=0.030,
        ivory_mat=ivory_mat,
        brass_upper_mat=brass_upper_mat,
        brass_edge_mat=brass_edge_mat,
    )

    # Raking dark-studio lighting: deep obsidian body + sculpted ivory + gleaming brass edges
    add_area_light("WarmKey", (-2.6, 2.1, 2.3), (0.0, 0.0, 0.08), energy=42.0, color=(1.0, 0.93, 0.83), size_x=1.8, size_y=1.1, spread_deg=58)
    add_area_light("SpecularStrip", (-1.1, 2.4, 2.0), (0.15, -0.05, 0.14), energy=20.0, color=(1.0, 0.95, 0.86), size_x=2.8, size_y=0.26, spread_deg=48)
    add_area_light("CoolRimRight", (2.7, -1.7, 1.3), (0.0, 0.0, 0.04), energy=28.0, color=(0.82, 0.88, 1.0), size_x=1.2, size_y=2.0, spread_deg=58)
    add_area_light("WarmRimBottom", (-0.8, -2.8, 0.95), (0.0, 0.0, 0.02), energy=20.0, color=(1.0, 0.82, 0.56), size_x=2.2, size_y=0.7, spread_deg=70)
    add_area_light("TopEdgeGlint", (1.6, 2.6, 1.65), (0.0, 0.0, 0.05), energy=14.0, color=(1.0, 0.89, 0.72), size_x=1.6, size_y=0.35, spread_deg=50)

    # Subtle 3D tilt revealing bottom thickness & bevel depth
    setup_camera((0.0, -0.36, cam_dist), (0.0, 0.0, 0.04), lens=72.0)


def build_partner_scene(res: int, samples: int, cam_dist: float) -> None:
    clear_scene()
    configure_render(res, samples, view_look="AgX - High Contrast")
    setup_world_studio((0.10, 0.14, 0.19), strength=0.26)

    titanium_mat = make_brushed_metal(
        "CarbonTitanium", (0.024, 0.036, 0.052), metallic=0.88, rough_min=0.24, rough_max=0.34, stretch_x=18.0, bump_strength=0.03
    )
    slate_well_mat = make_obsidian_ceramic(
        "SlateWell", (0.006, 0.010, 0.016), rough_min=0.40, rough_max=0.50, coat_weight=0.06
    )
    steel_ring_mat = make_brushed_metal(
        "MachinedSteelRing", (0.20, 0.27, 0.35), metallic=0.95, rough_min=0.20, rough_max=0.28, stretch_x=24.0
    )
    brass_bezel_mat = make_brushed_metal(
        "PartnerBrassBezel", (0.68, 0.46, 0.20), metallic=0.97, rough_min=0.19, rough_max=0.28
    )
    brass_upper_mat = make_brushed_metal(
        "PartnerBrassBlade", (0.72, 0.49, 0.21), metallic=0.97, rough_min=0.18, rough_max=0.27
    )
    brass_edge_mat = make_brushed_metal(
        "PartnerBrassEdge", (0.88, 0.70, 0.40), metallic=0.98, rough_min=0.12, rough_max=0.19, bump_strength=0.018
    )
    platinum_mat = make_pearl_ceramic("PlatinumIvory", (0.77, 0.82, 0.88), roughness=0.21, coat_weight=0.45)
    emerald_mat = make_emerald_jewel("EmeraldLiveJewel")
    gunmetal_mat = make_brushed_metal(
        "GunmetalCollar", (0.018, 0.024, 0.032), metallic=0.92, rough_min=0.22, rough_max=0.30
    )

    # Outer brushed champagne-brass chamfered octagonal bezel
    outer_bezel = make_ring_curve(
        "PartnerBrassOuterBezel",
        octagon_points(54, 92),
        octagon_points(80, 80),
        extrude=0.095,
        bevel_depth=0.026,
        bevel_resolution=6,
        z=-0.042,
        material=brass_bezel_mat,
    )
    convert_to_mesh(outer_bezel)

    # Precision-machined carbon-titanium octagonal housing body
    housing = make_poly_curve(
        "PartnerHousing",
        octagon_points(76, 82),
        extrude=0.082,
        bevel_depth=0.020,
        bevel_resolution=5,
        z=-0.058,
        material=titanium_mat,
    )
    convert_to_mesh(housing)

    # Recessed slate inner dial well
    dial_well = make_poly_curve(
        "PartnerDialWell",
        octagon_points(102, 71),
        extrude=0.016,
        bevel_depth=0.010,
        bevel_resolution=4,
        z=0.020,
        material=slate_well_mat,
    )
    convert_to_mesh(dial_well)

    # Machined cool-steel inner octagon ring accent
    steel_ring = make_ring_curve(
        "PartnerSteelInnerRing",
        octagon_points(99, 72),
        octagon_points(107, 69),
        extrude=0.018,
        bevel_depth=0.005,
        bevel_resolution=4,
        z=0.026,
        material=steel_ring_mat,
    )
    convert_to_mesh(steel_ring)

    # Centered sculpted platinum G + brushed brass razor blade (0.68 scale inside octagon)
    build_monogram_group(
        "PartnerMonogram",
        scale_factor=0.68,
        z_offset=0.036,
        ivory_mat=platinum_mat,
        brass_upper_mat=brass_upper_mat,
        brass_edge_mat=brass_edge_mat,
    )

    # 3D glossy emerald live indicator pip seated solidly in gunmetal collar at SVG (401, 111)
    jx, jy = svg_to_xy(401.0, 111.0)
    bpy.ops.mesh.primitive_cylinder_add(vertices=48, radius=0.095, depth=0.062, location=(jx, jy, 0.060))
    collar = bpy.context.active_object
    collar.name = "PartnerJewelCollar"
    collar.data.materials.append(gunmetal_mat)
    bevel_mod = collar.modifiers.new(name="Bevel", type="BEVEL")
    bevel_mod.width = 0.012
    bevel_mod.segments = 4
    bpy.ops.object.modifier_apply(modifier=bevel_mod.name)
    set_smooth_with_bevel_normals(collar)

    bpy.ops.mesh.primitive_uv_sphere_add(segments=48, ring_count=24, radius=0.062, location=(jx, jy, 0.078))
    jewel = bpy.context.active_object
    jewel.name = "PartnerEmeraldJewel"
    jewel.scale = (1.0, 1.0, 0.68)
    jewel.data.materials.append(emerald_mat)
    set_smooth_with_bevel_normals(jewel)

    # Raking architectural studio key + sharp diagonal strip + cool-steel rim + subtle emerald glint
    add_area_light("CoolKey", (-2.6, 2.1, 2.35), (0.0, 0.0, 0.08), energy=44.0, color=(0.88, 0.94, 1.0), size_x=1.8, size_y=1.1, spread_deg=56)
    add_area_light("ArchStrip", (-1.0, 2.4, 2.05), (0.15, -0.05, 0.14), energy=22.0, color=(0.98, 0.99, 1.0), size_x=2.8, size_y=0.26, spread_deg=48)
    add_area_light("SteelRimRight", (2.75, -1.55, 1.35), (0.0, 0.0, 0.05), energy=34.0, color=(0.68, 0.84, 1.0), size_x=1.2, size_y=2.0, spread_deg=56)
    add_area_light("BrassRimBottom", (-0.8, -2.8, 0.95), (0.0, 0.0, 0.02), energy=22.0, color=(1.0, 0.84, 0.60), size_x=2.2, size_y=0.7, spread_deg=70)
    add_area_light("TopEdgeGlint", (1.6, 2.6, 1.65), (0.0, 0.0, 0.05), energy=14.0, color=(0.88, 0.93, 1.0), size_x=1.6, size_y=0.35, spread_deg=50)
    plight = bpy.data.lights.new(name="EmeraldGlint", type="POINT")
    plight.energy = 0.42
    plight.color = (0.04, 0.88, 0.42)
    plight.shadow_soft_size = 0.03
    pobj = bpy.data.objects.new("EmeraldGlint", plight)
    bpy.context.collection.objects.link(pobj)
    pobj.location = (jx - 0.045, jy + 0.045, 0.16)

    setup_camera((0.0, -0.36, cam_dist), (0.0, 0.0, 0.04), lens=72.0)


def parse_args() -> argparse.Namespace:
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []
    p = argparse.ArgumentParser()
    p.add_argument("--mode", choices=["draft", "final"], default="draft")
    p.add_argument("--out", required=True)
    p.add_argument("--only", choices=["all", "customer", "partner"], default="all")
    return p.parse_args(argv)


def main() -> None:
    args = parse_args()
    os.makedirs(args.out, exist_ok=True)
    if args.mode == "draft":
        res, samples = 512, 24
        jobs = [
            ("customer", "logo_3d_customer_draft.png", 4.55),
            ("partner", "logo_3d_partner_draft.png", 4.45),
        ]
    else:
        res, samples = 1024, 48
        # Full-frame (~86% fill) and Adaptive foreground (radius strictly <= 126/432 = 29.2% from center)
        jobs = [
            ("customer", "logo_3d_customer_1024.png", 4.55),
            ("customer", "logo_3d_customer_fg_1024.png", 7.85),
            ("partner", "logo_3d_partner_1024.png", 4.45),
            ("partner", "logo_3d_partner_fg_1024.png", 7.65),
        ]

    for kind, filename, cam_dist in jobs:
        if args.only != "all" and args.only != kind:
            continue
        t0 = time.time()
        if kind == "customer":
            build_customer_scene(res, samples, cam_dist)
        else:
            build_partner_scene(res, samples, cam_dist)
        out_path = os.path.join(args.out, filename)
        bpy.context.scene.render.filepath = out_path
        bpy.ops.render.render(write_still=True)
        print(f"[DONE] {filename} ({res}x{res}, {samples}spp) in {time.time() - t0:.2f}s -> {out_path}")


if __name__ == "__main__":
    main()
