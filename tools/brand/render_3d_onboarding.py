"""Procedural headless Blender 4.5+ script for 6 bespoke 3D onboarding props.

Customer (Warm Obsidian + Champagne Brass + Pearl Ivory):
  1. onboarding_3d_customer_1.png — Luxury pocket chronometer (30m queue arc)
  2. onboarding_3d_customer_2.png — Tegal map plaque with 3 brass pins & gold arc
  3. onboarding_3d_customer_3.png — Perforated ticket stub + angled dark-glass QR medallion

Partner (Carbon Titanium + Machined Steel + Brass Rail + Emerald Jewel):
  4. onboarding_3d_partner_1.png — 3-chair dispatch console with LIVE emerald jewel
  5. onboarding_3d_partner_2.png — Angled QRIS cashier stand + emerald verified coin
  6. onboarding_3d_partner_3.png — Octagonal titanium stopwatch + 3 balanced workload bars

Usage:
  blender --background --python tools/brand/render_3d_onboarding.py -- --out /path/to/dir
"""

import argparse
import math
import os
import sys
import time

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def set_smooth(obj: bpy.types.Object) -> None:
    mesh = obj.data
    if isinstance(mesh, bpy.types.Mesh):
        for p in mesh.polygons:
            p.use_smooth = True


def add_bevel(obj: bpy.types.Object, width: float = 0.025, segments: int = 4) -> None:
    mod = obj.modifiers.new(name="Bevel", type="BEVEL")
    mod.width = width
    mod.segments = segments
    mod.limit_method = "ANGLE"
    mod.angle_limit = math.radians(30)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=mod.name)
    set_smooth(obj)


def make_rbox(
    name: str,
    size: tuple[float, float, float],
    location: tuple[float, float, float] = (0, 0, 0),
    rotation: tuple[float, float, float] = (0, 0, 0),
    bevel: float = 0.03,
    segments: int = 4,
    mat: bpy.types.Material | None = None,
) -> bpy.types.Object:
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=location, rotation=rotation)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = size
    bpy.ops.object.transform_apply(scale=True)
    if bevel > 0:
        add_bevel(obj, width=bevel, segments=segments)
    if mat is not None:
        obj.data.materials.append(mat)
    return obj


def make_cyl(
    name: str,
    radius: float,
    depth: float,
    location: tuple[float, float, float] = (0, 0, 0),
    rotation: tuple[float, float, float] = (0, 0, 0),
    vertices: int = 64,
    bevel: float = 0.02,
    mat: bpy.types.Material | None = None,
) -> bpy.types.Object:
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=vertices, radius=radius, depth=depth, location=location, rotation=rotation
    )
    obj = bpy.context.active_object
    obj.name = name
    if bevel > 0:
        add_bevel(obj, width=bevel, segments=4)
    else:
        set_smooth(obj)
    if mat is not None:
        obj.data.materials.append(mat)
    return obj


def make_arc_wedge(
    name: str,
    inner_r: float,
    outer_r: float,
    a_start_deg: float,
    a_end_deg: float,
    height: float,
    z: float,
    mat: bpy.types.Material,
    steps: int = 36,
) -> bpy.types.Object:
    mesh = bpy.data.meshes.new(f"{name}_mesh")
    bm = bmesh.new()
    bot_out, bot_in, top_out, top_in = [], [], [], []
    for i in range(steps + 1):
        t = i / steps
        ang = math.radians(a_start_deg + (a_end_deg - a_start_deg) * t)
        ca, sa = math.cos(ang), math.sin(ang)
        bot_out.append(bm.verts.new((ca * outer_r, sa * outer_r, z)))
        bot_in.append(bm.verts.new((ca * inner_r, sa * inner_r, z)))
        top_out.append(bm.verts.new((ca * outer_r, sa * outer_r, z + height)))
        top_in.append(bm.verts.new((ca * inner_r, sa * inner_r, z + height)))
    for i in range(steps):
        bm.faces.new([top_in[i], top_out[i], top_out[i + 1], top_in[i + 1]])
        bm.faces.new([bot_out[i], bot_in[i], bot_in[i + 1], bot_out[i + 1]])
        bm.faces.new([bot_out[i], bot_out[i + 1], top_out[i + 1], top_out[i]])
        bm.faces.new([bot_in[i + 1], bot_in[i], top_in[i], top_in[i + 1]])
    bm.faces.new([bot_in[0], bot_out[0], top_out[0], top_in[0]])
    bm.faces.new([bot_out[-1], bot_in[-1], top_in[-1], top_out[-1]])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=0.008, segments=2, affect="EDGES", clamp_overlap=True)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat)
    set_smooth(obj)
    return obj


def make_curve_tube(
    name: str,
    points: list[tuple[float, float, float]],
    radius: float,
    mat: bpy.types.Material,
) -> bpy.types.Object:
    cdata = bpy.data.curves.new(name=f"{name}_c", type="CURVE")
    cdata.dimensions = "3D"
    cdata.bevel_depth = radius
    cdata.bevel_resolution = 6
    spline = cdata.splines.new(type="NURBS")
    spline.points.add(len(points) - 1)
    for i, (x, y, z) in enumerate(points):
        spline.points[i].co = (x, y, z, 1.0)
    spline.use_endpoint_u = True
    obj = bpy.data.objects.new(name, cdata)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat)
    return obj


def make_ring_mesh(
    name: str,
    outer_r: float,
    inner_r: float,
    height: float,
    location: tuple[float, float, float] = (0, 0, 0),
    rotation: tuple[float, float, float] = (0, 0, 0),
    segments: int = 64,
    mat: bpy.types.Material | None = None,
) -> bpy.types.Object:
    obj = make_arc_wedge(name, inner_r, outer_r, 0.0, 359.5, height, -height / 2, mat, steps=segments)
    obj.location = location
    obj.rotation_euler = rotation
    return obj


def make_octagon_prism(
    name: str,
    outer_r: float,
    height: float,
    location: tuple[float, float, float] = (0, 0, 0),
    bevel: float = 0.025,
    mat: bpy.types.Material | None = None,
) -> bpy.types.Object:
    return make_cyl(name, outer_r, height, location=location, rotation=(0, 0, math.pi / 8), vertices=8, bevel=bevel, mat=mat)


# --- Materials ---


def mat_metal(name: str, rgb: tuple[float, float, float], rough: float = 0.22, metallic: float = 0.96) -> bpy.types.Material:
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*rgb, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Coat Weight"].default_value = 0.14
    bsdf.inputs["Coat Roughness"].default_value = 0.14
    return m


def mat_obsidian(name: str, rgb: tuple[float, float, float], rough: float = 0.34, coat: float = 0.18) -> bpy.types.Material:
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*rgb, 1.0)
    bsdf.inputs["Metallic"].default_value = 0.16
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Specular IOR Level"].default_value = 0.56
    bsdf.inputs["Coat Weight"].default_value = coat
    bsdf.inputs["Coat Roughness"].default_value = 0.18
    return m


def mat_ivory(name: str, rgb: tuple[float, float, float] = (0.84, 0.79, 0.71), rough: float = 0.22) -> bpy.types.Material:
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*rgb, 1.0)
    bsdf.inputs["Metallic"].default_value = 0.04
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Coat Weight"].default_value = 0.45
    bsdf.inputs["Coat Roughness"].default_value = 0.08
    return m


def mat_emerald_glow(name: str, strength: float = 0.65) -> bpy.types.Material:
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.004, 0.30, 0.14, 1.0)
    bsdf.inputs["Metallic"].default_value = 0.05
    bsdf.inputs["Roughness"].default_value = 0.05
    bsdf.inputs["Coat Weight"].default_value = 1.0
    bsdf.inputs["Coat Roughness"].default_value = 0.02
    bsdf.inputs["Emission Color"].default_value = (0.01, 0.76, 0.35, 1.0)
    bsdf.inputs["Emission Strength"].default_value = strength
    return m


def customer_palette():
    return {
        "obsidian": mat_obsidian("CustObsidian", (0.012, 0.010, 0.008), 0.32, 0.22),
        "well": mat_obsidian("CustWell", (0.005, 0.005, 0.005), 0.45, 0.06),
        "brass": mat_metal("CustBrass", (0.74, 0.50, 0.22), 0.21, 0.97),
        "brass_bright": mat_metal("CustBrassBright", (0.90, 0.72, 0.42), 0.14, 0.98),
        "ivory": mat_ivory("CustIvory", (0.85, 0.80, 0.72), 0.22),
    }


def partner_palette():
    return {
        "titanium": mat_metal("PartTitanium", (0.036, 0.054, 0.078), 0.27, 0.86),
        "slate": mat_obsidian("PartSlate", (0.009, 0.015, 0.024), 0.42, 0.10),
        "steel": mat_metal("PartSteel", (0.28, 0.36, 0.46), 0.22, 0.95),
        "brass": mat_metal("PartBrass", (0.74, 0.51, 0.23), 0.21, 0.97),
        "platinum": mat_ivory("PartPlatinum", (0.80, 0.85, 0.91), 0.20),
        "emerald": mat_emerald_glow("PartEmerald", 0.38),
    }


# --- Studio Setup ---


def setup_world(tint_rgb: tuple[float, float, float], strength: float) -> None:
    world = bpy.data.worlds.new("StudioWorld")
    bpy.context.scene.world = world
    world.use_nodes = True
    nt = world.node_tree
    nodes, links = nt.nodes, nt.links
    nodes.clear()
    out = nodes.new("ShaderNodeOutputWorld")
    bg_refl = nodes.new("ShaderNodeBackground")
    bg_refl.inputs["Color"].default_value = (*tint_rgb, 1.0)
    bg_refl.inputs["Strength"].default_value = strength
    bg_cam = nodes.new("ShaderNodeBackground")
    bg_cam.inputs["Color"].default_value = (0, 0, 0, 0)
    bg_cam.inputs["Strength"].default_value = 0.0
    lp = nodes.new("ShaderNodeLightPath")
    mix = nodes.new("ShaderNodeMixShader")
    links.new(lp.outputs["Is Camera Ray"], mix.inputs["Fac"])
    links.new(bg_refl.outputs["Background"], mix.inputs[1])
    links.new(bg_cam.outputs["Background"], mix.inputs[2])
    links.new(mix.outputs["Shader"], out.inputs["Surface"])


def add_area(name, loc, target, energy, color, sx, sy, spread_deg=60.0):
    ld = bpy.data.lights.new(name=name, type="AREA")
    ld.shape = "RECTANGLE"
    ld.size, ld.size_y = sx, sy
    ld.energy, ld.color = energy, color
    ld.spread = math.radians(spread_deg)
    obj = bpy.data.objects.new(name, ld)
    bpy.context.collection.objects.link(obj)
    obj.location = loc
    obj.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    return obj


def setup_studio(is_partner: bool, cam_loc=(0.0, -3.9, 2.35), target=(0.0, 0.0, 0.14), lens=50.0):
    if is_partner:
        setup_world((0.14, 0.20, 0.27), 0.30)
        add_area("Key", (-2.8, -1.6, 3.3), target, 62.0, (0.88, 0.94, 1.0), 2.1, 1.6, 62)
        add_area("Strip", (-0.6, 2.2, 2.8), target, 34.0, (1.0, 0.98, 0.95), 3.0, 0.38, 52)
        add_area("Rim", (3.0, 1.2, 1.6), target, 46.0, (0.64, 0.84, 1.0), 1.4, 2.2, 58)
        add_area("Fill", (1.6, -2.9, 1.0), target, 20.0, (1.0, 0.86, 0.65), 2.0, 1.0, 74)
    else:
        setup_world((0.18, 0.14, 0.10), 0.28)
        add_area("Key", (-2.8, -1.7, 3.3), target, 60.0, (1.0, 0.93, 0.82), 2.1, 1.6, 62)
        add_area("Strip", (-0.5, 2.2, 2.8), target, 32.0, (1.0, 0.94, 0.84), 3.0, 0.38, 52)
        add_area("Rim", (3.0, 1.2, 1.6), target, 42.0, (0.85, 0.90, 1.0), 1.4, 2.2, 58)
        add_area("Fill", (1.5, -2.9, 0.95), target, 22.0, (1.0, 0.82, 0.56), 2.0, 1.0, 74)

    cd = bpy.data.cameras.new("Cam")
    cd.lens = lens
    cd.sensor_width = 36.0
    cam = bpy.data.objects.new("Cam", cd)
    bpy.context.collection.objects.link(cam)
    cam.location = cam_loc
    cam.rotation_euler = (Vector(target) - Vector(cam_loc)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.camera = cam


def configure_cycles(res: int = 512, samples: int = 32):
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    s.cycles.device = "CPU"
    s.cycles.threads_mode = "AUTO"
    s.cycles.samples = samples
    s.cycles.use_adaptive_sampling = True
    s.cycles.adaptive_threshold = 0.03
    s.cycles.use_denoising = True
    s.cycles.denoiser = "OPENIMAGEDENOISE"
    s.cycles.max_bounces = 4
    s.cycles.diffuse_bounces = 2
    s.cycles.glossy_bounces = 3
    s.cycles.transparent_max_bounces = 4
    s.render.resolution_x = res
    s.render.resolution_y = res
    s.render.film_transparent = True
    s.render.image_settings.file_format = "PNG"
    s.render.image_settings.color_mode = "RGBA"
    s.view_settings.view_transform = "AgX"
    try:
        s.view_settings.look = "AgX - High Contrast"
    except TypeError:
        s.view_settings.look = "None"
    s.view_settings.exposure = -0.25


def parent_group(name: str, rot: tuple[float, float, float] = (0, 0, 0)):
    root = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(root)
    root.rotation_euler = rot
    return root


def attach_all(root: bpy.types.Object, objs: list[bpy.types.Object]):
    for o in objs:
        o.parent = root


# --- 3 Customer Props ---


def build_customer_1_chronometer():
    """Luxury barbershop pocket chronometer with brass 30m arc wedge."""
    clear_scene()
    configure_cycles()
    p = customer_palette()
    root = parent_group("Chrono", rot=(math.radians(24), math.radians(-10), math.radians(-12)))
    parts = []

    parts.append(make_cyl("Body", 0.96, 0.24, (0, 0, 0), bevel=0.04, mat=p["obsidian"]))
    parts.append(make_ring_mesh("Bezel", 0.98, 0.84, 0.14, (0, 0, 0.10), mat=p["brass"]))
    parts.append(make_cyl("DialWell", 0.84, 0.04, (0, 0, 0.105), bevel=0.01, mat=p["well"]))

    # Knurled crown + stem + bow loop at 12 o'clock (+Y)
    parts.append(make_cyl("Stem", 0.09, 0.22, (0, 1.03, 0.02), (math.pi / 2, 0, 0), 32, 0.01, p["brass"]))
    parts.append(make_cyl("Crown", 0.16, 0.14, (0, 1.18, 0.02), (math.pi / 2, 0, 0), 18, 0.018, p["brass_bright"]))
    parts.append(make_ring_mesh("Bow", 0.28, 0.22, 0.05, (0, 1.32, 0.02), (0, 0, 0), 48, p["brass"]))

    # 12 radial hour indices (quarter ticks in brass, others ivory)
    for i in range(12):
        ang = math.radians(i * 30.0)
        is_q = i % 3 == 0
        r = 0.71
        l = 0.15 if is_q else 0.09
        w = 0.048 if is_q else 0.028
        parts.append(
            make_rbox(
                f"Tick_{i}",
                (w, l, 0.032),
                (math.sin(ang) * r, math.cos(ang) * r, 0.14),
                (0, 0, -ang),
                bevel=0.006,
                segments=2,
                mat=p["brass_bright"] if is_q else p["ivory"],
            )
        )

    # Raised warm-brass 30-minute estimated-duration arc wedge (12 -> 4 o'clock)
    parts.append(make_arc_wedge("TimeArc", 0.44, 0.61, -30.0, 90.0, 0.042, 0.125, p["brass_bright"], steps=32))

    # Ivory minute hand + brass hour hand + center cap
    parts.append(make_rbox("HourHand", (0.058, 0.42, 0.032), (0.14, 0.12, 0.175), (0, 0, math.radians(-50)), 0.008, 2, p["brass_bright"]))
    parts.append(make_rbox("MinHand", (0.042, 0.62, 0.034), (-0.06, 0.22, 0.198), (0, 0, math.radians(15)), 0.008, 2, p["ivory"]))
    parts.append(make_cyl("Pin", 0.085, 0.06, (0, 0, 0.21), bevel=0.015, mat=p["brass_bright"]))

    attach_all(root, parts)
    setup_studio(False, cam_loc=(0.0, -3.55, 2.25), target=(0.0, 0.12, 0.10), lens=50.0)


def _add_map_pin(name: str, x: float, y: float, z: float, scale: float, p: dict, is_hero: bool):
    objs = []
    # Pin stem
    objs.append(make_cyl(f"{name}_Stem", 0.035 * scale, 0.34 * scale, (x, y, z + 0.17 * scale), bevel=0.006, mat=p["brass"]))
    # Disc/head tilted forward toward camera
    bpy.ops.mesh.primitive_uv_sphere_add(segments=36, ring_count=20, radius=0.16 * scale, location=(x, y, z + 0.42 * scale))
    head = bpy.context.active_object
    head.name = f"{name}_Head"
    head.scale = (1.0, 0.62, 1.0)
    head.data.materials.append(p["brass_bright"] if is_hero else p["brass"])
    set_smooth(head)
    objs.append(head)
    # Pearl ivory inner jewel core
    bpy.ops.mesh.primitive_uv_sphere_add(segments=28, ring_count=16, radius=0.085 * scale, location=(x, y - 0.078 * scale, z + 0.42 * scale))
    core = bpy.context.active_object
    core.name = f"{name}_Core"
    core.scale = (1.0, 0.45, 1.0)
    core.data.materials.append(p["ivory"])
    set_smooth(core)
    objs.append(core)
    # Ground ring collar
    objs.append(make_ring_mesh(f"{name}_Ring", 0.17 * scale, 0.12 * scale, 0.025, (x, y, z + 0.015), mat=p["ivory"] if is_hero else p["brass"]))
    return objs


def build_customer_2_map():
    """Tilted obsidian Tegal map plaque with 3 brass location pins and gold route arc."""
    clear_scene()
    configure_cycles()
    p = customer_palette()
    root = parent_group("MapPlaque", rot=(math.radians(8), math.radians(-6), math.radians(-14)))
    parts = []

    # Thick beveled obsidian map base plaque + thin brass perimeter frame
    parts.append(make_rbox("Base", (2.15, 1.55, 0.18), (0, 0, 0), bevel=0.06, segments=5, mat=p["obsidian"]))
    parts.append(make_rbox("BrassBorder", (2.02, 1.42, 0.03), (0, 0, 0.095), bevel=0.01, segments=3, mat=p["brass"]))
    parts.append(make_rbox("MapSurface", (1.92, 1.32, 0.035), (0, 0, 0.105), bevel=0.01, segments=3, mat=p["well"]))

    # Subtle raised street grid strips on plaque
    for gx in (-0.52, 0.0, 0.52):
        parts.append(make_rbox(f"GridX_{gx}", (0.028, 1.24, 0.016), (gx, 0, 0.126), bevel=0.003, segments=1, mat=p["obsidian"]))
    for gy in (-0.30, 0.28):
        parts.append(make_rbox(f"GridY_{gy}", (1.84, 0.028, 0.016), (0, gy, 0.126), bevel=0.003, segments=1, mat=p["obsidian"]))

    # 3 Tegal barbershop pins
    parts.extend(_add_map_pin("PinHero", 0.05, 0.18, 0.125, 1.38, p, True))
    parts.extend(_add_map_pin("PinLeft", -0.64, -0.22, 0.125, 0.96, p, False))
    parts.extend(_add_map_pin("PinRight", 0.68, -0.18, 0.125, 0.96, p, False))

    # Elevated curved gold route arcs connecting pins
    parts.append(make_curve_tube("RouteL", [(-0.64, -0.22, 0.16), (-0.35, -0.02, 0.52), (0.05, 0.18, 0.22)], 0.022, p["brass_bright"]))
    parts.append(make_curve_tube("RouteR", [(0.05, 0.18, 0.22), (0.38, 0.0, 0.46), (0.68, -0.18, 0.16)], 0.020, p["brass"]))

    attach_all(root, parts)
    setup_studio(False, cam_loc=(0.0, -3.55, 2.20), target=(0.0, 0.04, 0.26), lens=48.0)


def _add_qr_blocks(prefix: str, cx: float, cy: float, cz: float, size: float, p_dark, p_light, rot_euler):
    objs = []
    # Build crisp minimal 3x3 finder blocks + data pixels on local plane
    g = bpy.data.objects.new(f"{prefix}_Root", None)
    bpy.context.collection.objects.link(g)
    g.location = (cx, cy, cz)
    g.rotation_euler = rot_euler

    step = size / 7.0
    # Three 3x3 hollow finder corners
    for ox, oy in ((-2.0, 2.0), (2.0, 2.0), (-2.0, -2.0)):
        objs.append(make_rbox(f"{prefix}_F_{ox}_{oy}", (step * 2.5, step * 2.5, 0.025), (ox * step, oy * step, 0.02), bevel=0.004, segments=2, mat=p_light))
        objs.append(make_rbox(f"{prefix}_Fi_{ox}_{oy}", (step * 1.6, step * 1.6, 0.032), (ox * step, oy * step, 0.022), bevel=0.003, segments=1, mat=p_dark))
        objs.append(make_rbox(f"{prefix}_Fc_{ox}_{oy}", (step * 0.85, step * 0.85, 0.038), (ox * step, oy * step, 0.024), bevel=0.003, segments=1, mat=p_light))

    # Minimal data pips bottom-right & middle
    for dx, dy in ((0.0, 0.0), (1.0, -1.0), (2.0, -1.0), (1.0, -2.2), (2.2, -2.2), (0.0, -1.2), (-0.4, 1.4)):
        objs.append(make_rbox(f"{prefix}_D_{dx}_{dy}", (step * 0.72, step * 0.72, 0.03), (dx * step, dy * step, 0.022), bevel=0.003, segments=1, mat=p_light))

    for o in objs:
        o.parent = g
    return [g]


def build_customer_3_ticket_qr():
    """Obsidian & brass perforated ticket stub paired with floating dark-glass QR medallion."""
    clear_scene()
    configure_cycles()
    p = customer_palette()
    root = parent_group("TicketQR", rot=(math.radians(8), math.radians(-8), math.radians(-10)))
    parts = []

    # Sculpted horizontal ticket stub (left/back)
    parts.append(make_rbox("TicketBody", (1.62, 0.92, 0.14), (-0.34, -0.05, 0.0), (0, 0, math.radians(-8)), bevel=0.04, segments=4, mat=p["obsidian"]))
    parts.append(make_rbox("TicketTrim", (1.52, 0.82, 0.03), (-0.34, -0.05, 0.068), (0, 0, math.radians(-8)), bevel=0.01, segments=2, mat=p["brass"]))
    parts.append(make_rbox("TicketFace", (1.44, 0.74, 0.035), (-0.34, -0.05, 0.076), (0, 0, math.radians(-8)), bevel=0.01, segments=2, mat=p["well"]))

    # Perforation bar dots along ticket seam
    for iy in (-0.24, -0.08, 0.08, 0.24):
        parts.append(make_cyl(f"Perf_{iy}", 0.028, 0.05, (-0.70, iy, 0.095), vertices=16, bevel=0.004, mat=p["brass_bright"]))

    # Ticket graphic bars (number header + service line)
    parts.append(make_rbox("BarTop", (0.48, 0.14, 0.028), (-0.32, 0.14, 0.105), (0, 0, math.radians(-8)), bevel=0.006, segments=2, mat=p["brass_bright"]))
    parts.append(make_rbox("BarMid", (0.66, 0.07, 0.024), (-0.28, -0.06, 0.105), (0, 0, math.radians(-8)), bevel=0.005, segments=2, mat=p["ivory"]))
    parts.append(make_rbox("BarBot", (0.42, 0.055, 0.024), (-0.38, -0.20, 0.105), (0, 0, math.radians(-8)), bevel=0.004, segments=2, mat=p["ivory"]))

    # Floating angled dark-glass QR medallion (right/front)
    qr_rot = (math.radians(52), math.radians(-10), math.radians(14))
    parts.append(make_rbox("QRBrassFrame", (1.06, 1.06, 0.09), (0.58, -0.26, 0.44), qr_rot, bevel=0.032, segments=4, mat=p["brass"]))
    parts.append(make_rbox("QRGlass", (0.94, 0.94, 0.105), (0.58, -0.26, 0.45), qr_rot, bevel=0.026, segments=4, mat=p["obsidian"]))
    parts.extend(_add_qr_blocks("CustQR", 0.58, -0.29, 0.49, 0.72, p["well"], p["ivory"], qr_rot))

    attach_all(root, parts)
    setup_studio(False, cam_loc=(0.0, -3.65, 2.05), target=(0.05, -0.10, 0.25), lens=48.0)


# --- 3 Partner Props ---


def build_partner_1_dispatch_console():
    """Machined carbon-titanium 3-chair dispatch console with brass rail & LIVE emerald jewel."""
    clear_scene()
    configure_cycles()
    p = partner_palette()
    root = parent_group("DispatchConsole", rot=(math.radians(6), math.radians(-8), math.radians(-14)))
    parts = []

    # Wide chamfered base chassis
    parts.append(make_rbox("Base", (2.15, 1.32, 0.18), (0, 0, 0), bevel=0.05, segments=4, mat=p["titanium"]))
    parts.append(make_rbox("BaseWell", (1.96, 1.12, 0.035), (0, 0, 0.092), bevel=0.012, segments=2, mat=p["slate"]))

    # 3 stepped chair-slot columns (Chair #1 active with brass rail & emerald dome)
    xs = (-0.60, 0.0, 0.60)
    heights = (0.76, 0.54, 0.40)
    for idx, (x, h) in enumerate(zip(xs, heights)):
        is_active = idx == 0
        # Slot pillar
        parts.append(make_rbox(f"Col_{idx}", (0.46, 0.78, h), (x, 0.05, 0.10 + h / 2), bevel=0.032, segments=4, mat=p["titanium"]))
        if is_active:
            # Brushed brass active side rail framing chair #1
            parts.append(make_rbox("ActiveRail", (0.50, 0.82, 0.06), (x, 0.05, 0.10 + h + 0.01), bevel=0.015, segments=3, mat=p["brass"]))
            # Gunmetal collar + emerald LIVE jewel dome
            parts.append(make_cyl("JewelCollar", 0.135, 0.08, (x, 0.05, 0.16 + h), bevel=0.016, mat=p["slate"]))
            bpy.ops.mesh.primitive_uv_sphere_add(segments=36, ring_count=20, radius=0.092, location=(x, 0.05, 0.195 + h))
            dome = bpy.context.active_object
            dome.name = "EmeraldLiveDome"
            dome.scale = (1.0, 1.0, 0.72)
            dome.data.materials.append(p["emerald"])
            set_smooth(dome)
            parts.append(dome)
        else:
            # Stacked queue tokens on chairs #2 & #3
            count = 3 if idx == 1 else 2
            for t in range(count):
                parts.append(
                    make_rbox(
                        f"Token_{idx}_{t}",
                        (0.36, 0.58, 0.065),
                        (x, 0.05, 0.135 + h + t * 0.088),
                        bevel=0.016,
                        segments=3,
                        mat=p["platinum"] if t == count - 1 else p["steel"],
                    )
                )

    # Front brushed-brass rail bar tying console together
    parts.append(make_rbox("FrontRail", (1.88, 0.08, 0.06), (0, -0.46, 0.135), bevel=0.014, segments=3, mat=p["brass"]))

    attach_all(root, parts)
    setup_studio(True, cam_loc=(0.0, -3.75, 2.05), target=(0.0, 0.02, 0.42), lens=48.0)


def build_partner_2_cashier_qris():
    """Machined titanium QRIS cashier stand + ivory receipt + floating emerald verified coin."""
    clear_scene()
    configure_cycles()
    p = partner_palette()
    root = parent_group("CashierStand", rot=(math.radians(6), math.radians(-10), math.radians(-14)))
    parts = []

    # Heavy beveled pedestal foot
    parts.append(make_rbox("Foot", (1.58, 1.16, 0.16), (-0.08, 0.0, 0.0), bevel=0.045, segments=4, mat=p["titanium"]))
    parts.append(make_rbox("FootRail", (1.36, 0.07, 0.05), (-0.08, -0.45, 0.095), bevel=0.012, segments=2, mat=p["brass"]))

    # Angled machined screen stand
    screen_rot = (math.radians(68), 0, 0)
    parts.append(make_rbox("ScreenHousing", (1.32, 1.38, 0.15), (-0.14, 0.14, 0.72), screen_rot, bevel=0.045, segments=4, mat=p["titanium"]))
    parts.append(make_rbox("ScreenBrassTrim", (1.18, 1.24, 0.04), (-0.14, 0.09, 0.73), screen_rot, bevel=0.015, segments=3, mat=p["brass"]))
    parts.append(make_rbox("ScreenSlate", (1.08, 1.14, 0.045), (-0.14, 0.075, 0.73), screen_rot, bevel=0.012, segments=3, mat=p["slate"]))
    parts.extend(_add_qr_blocks("PartQR", -0.14, 0.03, 0.75, 0.80, p["slate"], p["platinum"], screen_rot))

    # Crisp ivory receipt slip tucked on front-left side of base
    parts.append(make_rbox("Receipt", (0.58, 0.72, 0.04), (-0.42, -0.34, 0.105), (0, 0, math.radians(10)), bevel=0.01, segments=2, mat=p["platinum"]))
    parts.append(make_rbox("RecLine1", (0.36, 0.05, 0.02), (-0.42, -0.22, 0.128), (0, 0, math.radians(10)), bevel=0.004, segments=1, mat=p["titanium"]))
    parts.append(make_rbox("RecLine2", (0.28, 0.04, 0.02), (-0.46, -0.36, 0.128), (0, 0, math.radians(10)), bevel=0.004, segments=1, mat=p["brass"]))

    # Floating glossy emerald verification badge coin (right/front)
    coin_rot = (math.radians(74), math.radians(-14), math.radians(18))
    parts.append(make_cyl("VerifyRim", 0.34, 0.09, (0.68, -0.22, 0.76), coin_rot, 48, 0.02, p["brass"]))
    parts.append(make_cyl("VerifyCore", 0.27, 0.105, (0.68, -0.22, 0.76), coin_rot, 48, 0.018, p["emerald"]))
    # Crisp check mark in platinum centered on coin face (in coin's local XY plane)
    cg = parent_group("CheckGroup")
    cg.location = (0.68, -0.22, 0.76)
    cg.rotation_euler = coin_rot
    c1 = make_rbox("CheckA", (0.16, 0.054, 0.036), (-0.09, -0.01, 0.060), (0, 0, math.radians(-45)), 0.008, 2, p["platinum"])
    c2 = make_rbox("CheckB", (0.28, 0.054, 0.036), (0.05, 0.03, 0.060), (0, 0, math.radians(45)), 0.008, 2, p["platinum"])
    attach_all(cg, [c1, c2])
    parts.append(cg)

    attach_all(root, parts)
    setup_studio(True, cam_loc=(0.0, -3.85, 2.05), target=(0.0, 0.0, 0.52), lens=48.0)


def build_partner_3_stopwatch_balance():
    """Octagonal titanium chair stopwatch + 3 balanced workload bars topped with brass caps."""
    clear_scene()
    configure_cycles()
    p = partner_palette()
    root = parent_group("StopwatchBalance", rot=(math.radians(10), math.radians(-6), math.radians(-10)))
    parts = []

    # Shared low machined titanium tray base
    parts.append(make_rbox("Tray", (2.28, 1.32, 0.16), (0, 0, 0), bevel=0.05, segments=4, mat=p["titanium"]))

    # Left: Chamfered octagonal titanium stopwatch tilted slightly upright
    sw_root = parent_group("Watch")
    sw_root.location = (-0.52, 0.06, 0.62)
    sw_root.rotation_euler = (math.radians(66), 0, math.radians(-8))
    w_parts = [
        make_octagon_prism("WatchBody", 0.66, 0.18, (0, 0, 0), 0.032, p["titanium"]),
        make_ring_mesh("WatchBezel", 0.64, 0.54, 0.07, (0, 0, 0.08), segments=8, mat=p["brass"]),
        make_cyl("WatchWell", 0.52, 0.04, (0, 0, 0.08), vertices=8, bevel=0.01, mat=p["slate"]),
        make_arc_wedge("WatchActiveArc", 0.34, 0.45, -15.0, 165.0, 0.038, 0.095, p["emerald"], steps=32),
        make_rbox("WatchNeedle", (0.042, 0.38, 0.032), (0.08, 0.14, 0.135), (0, 0, math.radians(-30)), 0.008, 2, p["platinum"]),
        make_cyl("WatchCap", 0.065, 0.05, (0, 0, 0.14), bevel=0.012, mat=p["brass"]),
        make_cyl("WatchBtn", 0.08, 0.14, (0, 0.71, 0), (math.pi / 2, 0, 0), 24, 0.014, p["brass"]),
    ]
    attach_all(sw_root, w_parts)
    parts.append(sw_root)

    # Right: 3 nearly-balanced machined-steel workload bars with brass top caps
    bar_xs = (0.36, 0.66, 0.96)
    bar_hs = (0.86, 0.78, 0.82)
    for i, (bx, bh) in enumerate(zip(bar_xs, bar_hs)):
        parts.append(make_rbox(f"Bar_{i}", (0.21, 0.36, bh), (bx, 0.02, 0.08 + bh / 2), bevel=0.024, segments=3, mat=p["steel"] if i != 1 else p["titanium"]))
        parts.append(make_rbox(f"Cap_{i}", (0.23, 0.38, 0.065), (bx, 0.02, 0.08 + bh + 0.03), bevel=0.014, segments=3, mat=p["emerald"] if i == 0 else p["brass"]))

    attach_all(root, parts)
    setup_studio(True, cam_loc=(0.0, -3.90, 2.05), target=(0.0, 0.0, 0.48), lens=48.0)


JOBS = [
    ("onboarding_3d_customer_1.png", build_customer_1_chronometer),
    ("onboarding_3d_customer_2.png", build_customer_2_map),
    ("onboarding_3d_customer_3.png", build_customer_3_ticket_qr),
    ("onboarding_3d_partner_1.png", build_partner_1_dispatch_console),
    ("onboarding_3d_partner_2.png", build_partner_2_cashier_qris),
    ("onboarding_3d_partner_3.png", build_partner_3_stopwatch_balance),
]


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    p = argparse.ArgumentParser()
    p.add_argument("--out", required=True)
    p.add_argument("--only", default="")
    return p.parse_args(argv)


def main():
    args = parse_args()
    os.makedirs(args.out, exist_ok=True)
    filter_set = {x.strip() for x in args.only.split(",") if x.strip()}
    for fname, fn in JOBS:
        if filter_set and fname not in filter_set:
            continue
        t0 = time.time()
        fn()
        out_path = os.path.join(args.out, fname)
        bpy.context.scene.render.filepath = out_path
        bpy.ops.render.render(write_still=True)
        print(f"[DONE] {fname} in {time.time() - t0:.2f}s -> {out_path}")


if __name__ == "__main__":
    main()
