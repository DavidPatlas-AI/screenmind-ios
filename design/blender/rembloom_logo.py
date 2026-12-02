# Rembloom memory bloom.
#
# Builds the mark, glass materials, lights and cameras, then renders the
# splash, the iOS icon and the small in-app icons. The script is the source
# of the model: run it with Blender's Python, not a system bpy install.
#
#   blender --background --python design/blender/rembloom_logo.py -- \
#       --out /tmp/rembloom-out --mode all --repo /path/to/screenmind-ios
#
# Modes: preview, beauty, icons, splash, usdz, all
# Aurora Dark glass: violet, teal and pink rim light on #06060C.
# The app name stays ScreenMind. The wordmark in the splash is Rembloom.

import math
import os
import shutil
import subprocess
import sys

import bpy
import bmesh
import mathutils

FPS = 24
FRAME_END = 58  # 58/24 = 2.42s
VIOLET = (0.545, 0.361, 0.965, 1.0)  # #8B5CF6
TEAL = (0.055, 0.647, 0.643, 1.0)  # #0EA5A4
PINK = (0.925, 0.282, 0.600, 1.0)  # #EC4899
CREAM = (0.941, 0.671, 0.988, 1.0)  # #F0ABFC
CANVAS_DARK = (0.024, 0.024, 0.047, 1.0)  # #06060C

PALETTES = {
    "light": {
        "teal": VIOLET,
        "cream": CREAM,
        "emission": (0.62, 0.32, 1.0, 1.0),
        "cream_emission": (1.0, 0.45, 0.72, 1.0),
        "world": CANVAS_DARK,
        "transmission": 0.72,
        "icon_transmission": 0.58,
        "rough": 0.06,
    },
    "dark": {
        "teal": VIOLET,
        "cream": (0.22, 0.48, 0.62, 1.0),
        "emission": (0.55, 0.22, 0.98, 1.0),
        "cream_emission": (0.25, 0.95, 0.88, 1.0),
        "world": CANVAS_DARK,
        "transmission": 0.68,
        "icon_transmission": 0.55,
        "rough": 0.05,
    },
    "tinted": {
        "teal": (0.82, 0.82, 0.86, 1.0),
        "cream": (0.96, 0.96, 0.98, 1.0),
        "emission": (1.0, 1.0, 1.0, 1.0),
        "cream_emission": (0.92, 0.92, 0.95, 1.0),
        "world": CANVAS_DARK,
        "transmission": 0.45,
        "icon_transmission": 0.2,
        "rough": 0.1,
    },
}


def argv_after_split():
    raw = sys.argv
    if "--" in raw:
        raw = raw[raw.index("--") + 1 :]
    else:
        raw = []
    out = "/tmp/rembloom-out"
    mode = "preview"
    repo = ""
    only = set()
    index = 0
    while index < len(raw):
        token = raw[index]
        if token == "--out":
            out = raw[index + 1]
            index += 2
        elif token == "--mode":
            mode = raw[index + 1]
            index += 2
        elif token == "--repo":
            repo = raw[index + 1]
            index += 2
        elif token == "--only":
            only = set(raw[index + 1].split(","))
            index += 2
        else:
            index += 1
    return out, mode, repo, only


def fresh_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.eevee.taa_render_samples = 16
    scene.eevee.use_bloom = True
    scene.eevee.bloom_threshold = 0.8
    scene.eevee.bloom_intensity = 0.12
    scene.eevee.use_ssr = True
    scene.eevee.use_ssr_refraction = True
    scene.render.fps = FPS
    scene.frame_start = 1
    scene.frame_end = FRAME_END
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.use_persistent_data = True
    scene.render.resolution_percentage = 100
    return scene


def principled(name):
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    node = material.node_tree.nodes.get("Principled BSDF")
    node.inputs["Roughness"].default_value = 0.05
    node.inputs["IOR"].default_value = 1.52
    node.inputs["Coat Weight"].default_value = 0.7
    node.inputs["Coat Roughness"].default_value = 0.04
    node.inputs["Specular IOR Level"].default_value = 0.7
    material.use_screen_refraction = True
    material.blend_method = "HASHED"
    material.shadow_method = "NONE"
    return material, node


def shadow_material():
    material = bpy.data.materials.new("soft_shadow")
    material.use_nodes = True
    node = material.node_tree.nodes.get("Principled BSDF")
    node.inputs["Base Color"].default_value = (0.05, 0.08, 0.07, 1)
    node.inputs["Roughness"].default_value = 1.0
    node.inputs["Alpha"].default_value = 0.22
    material.blend_method = "BLEND"
    return material


class Materials:
    def __init__(self):
        self.hero_teal, self.hero_teal_node = principled("hero_teal")
        self.hero_cream, self.hero_cream_node = principled("hero_cream")
        self.icon_teal, self.icon_teal_node = principled("icon_teal")
        self.icon_cream, self.icon_cream_node = principled("icon_cream")
        self.shadow = shadow_material()
        self.halo, self.halo_node = principled("halo")
        self.halo.blend_method = "BLEND"
        self.palette = "light"

    def apply(self, name, icon_level):
        self.palette = name
        colors = PALETTES[name]
        self._glass(self.hero_teal_node, colors, colors["transmission"], 0.22, 0.35)
        self._glass(self.hero_cream_node, colors, colors["transmission"] * 0.35, 0.45, 0.7, cream=True)
        icon_emit = {"quiet": 0.16, "medium": 0.28, "strong": 0.55}[icon_level]
        icon_colors = dict(colors)
        self._glass(self.icon_teal_node, icon_colors, colors["icon_transmission"], icon_emit, icon_emit * 0.2)
        self._glass(self.icon_cream_node, icon_colors, colors["icon_transmission"] * 0.45, icon_emit * 0.4, icon_emit * 0.35, cream=True)
        halo_color = colors["emission"]
        self.halo_node.inputs["Base Color"].default_value = halo_color
        self.halo_node.inputs["Emission Color"].default_value = halo_color
        self.halo_node.inputs["Emission Strength"].default_value = 0.35 if icon_level == "strong" else 0.0
        self.halo_node.inputs["Alpha"].default_value = 0.28 if icon_level == "strong" else 0.0
        self.halo_node.inputs["Transmission Weight"].default_value = 0.0
        world = bpy.context.scene.world
        if world and world.use_nodes:
            background = world.node_tree.nodes.get("Background")
            if background:
                background.inputs["Color"].default_value = colors["world"]
                background.inputs["Strength"].default_value = 0.55

    def _glass(self, node, colors, transmission, emit, cream_emit, cream=False):
        node.inputs["Base Color"].default_value = colors["cream"] if cream else colors["teal"]
        node.inputs["Emission Color"].default_value = colors["cream_emission"] if cream else colors["emission"]
        node.inputs["Emission Strength"].default_value = cream_emit if cream else emit
        node.inputs["Transmission Weight"].default_value = transmission
        node.inputs["Roughness"].default_value = colors["rough"] if not cream else min(0.22, colors["rough"] + 0.08)
        node.inputs["Alpha"].default_value = 1.0


def link_object(obj, parent=None):
    bpy.context.scene.collection.objects.link(obj)
    if parent is not None:
        obj.parent = parent
    return obj


def mesh_object(name, bm, material, parent=None, location=(0, 0, 0), rotation=(0, 0, 0), scale=(1, 1, 1)):
    mesh = bpy.data.meshes.new(name)
    bm.normal_update()
    for face in bm.faces:
        face.smooth = True
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = location
    obj.rotation_euler = rotation
    obj.scale = scale
    if material is not None:
        obj.data.materials.append(material)
    return link_object(obj, parent)


def rounded_box(name, size, bevel, material, parent=None, location=(0, 0, 0), rotation=(0, 0, 0)):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for vert in bm.verts:
        vert.co.x *= size[0]
        vert.co.y *= size[1]
        vert.co.z *= size[2]
    limit = min(size) * 0.42
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=min(bevel, limit), segments=2, profile=0.65, affect="EDGES")
    return mesh_object(name, bm, material, parent, location, rotation)


def uv_sphere(name, radius, material, parent=None, location=(0, 0, 0), scale=(1, 1, 1), segments=16):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segments, v_segments=max(8, segments // 2), radius=radius)
    for vert in bm.verts:
        vert.co.x *= scale[0]
        vert.co.y *= scale[1]
        vert.co.z *= scale[2]
    return mesh_object(name, bm, material, parent, location)


def cylinder_between(name, start, end, radius, material, parent=None, sides=8):
    start_v = mathutils.Vector(start)
    end_v = mathutils.Vector(end)
    direction = end_v - start_v
    length = max(direction.length, 0.0001)
    bm = bmesh.new()
    bmesh.ops.create_cone(
        bm, cap_ends=True, segments=sides, radius1=radius, radius2=radius, depth=length
    )
    obj = mesh_object(name, bm, material, parent)
    obj.location = (start_v + end_v) / 2
    obj.rotation_euler = direction.to_track_quat("Z", "Y").to_euler()
    return obj


def make_torus(name, major, minor, material, parent=None, location=(0, 0, 0), rotation=(0, 0, 0), major_seg=18, minor_seg=8):
    bm = bmesh.new()
    rings = []
    for i in range(major_seg):
        angle = i / major_seg * math.tau
        ring = []
        for j in range(minor_seg):
            beta = j / minor_seg * math.tau
            x = (major + minor * math.cos(beta)) * math.cos(angle)
            y = (major + minor * math.cos(beta)) * math.sin(angle)
            z = minor * math.sin(beta)
            ring.append(bm.verts.new((x, y, z)))
        rings.append(ring)
    bm.verts.ensure_lookup_table()
    for i in range(major_seg):
        nxt = rings[(i + 1) % major_seg]
        cur = rings[i]
        for j in range(minor_seg):
            bm.faces.new((cur[j], nxt[j], nxt[(j + 1) % minor_seg], cur[(j + 1) % minor_seg]))
    return mesh_object(name, bm, material, parent, location, rotation)


def make_star(name, material, parent=None, outer=0.72, inner=0.32, depth=0.22):
    bm = bmesh.new()
    points = []
    for i in range(10):
        radius = outer if i % 2 == 0 else inner
        angle = -math.pi / 2 + i * math.pi / 5
        points.append((radius * math.cos(angle), 0.0, radius * math.sin(angle) + 0.55))
    top = [bm.verts.new((x, depth / 2, z)) for x, _, z in points]
    bottom = [bm.verts.new((x, -depth / 2, z)) for x, _, z in points]
    bm.faces.new(top)
    bm.faces.new(list(reversed(bottom)))
    for i in range(10):
        j = (i + 1) % 10
        bm.faces.new((top[i], bottom[i], bottom[j], top[j]))
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    return mesh_object(name, bm, material, parent)


def lathe(name, profile, material, parent=None, location=(0, 0, 0), rotation=(0, 0, 0), segments=24):
    bm = bmesh.new()
    rings = []
    for radius, z in profile:
        ring = []
        for i in range(segments):
            angle = i / segments * math.tau
            ring.append(bm.verts.new((radius * math.cos(angle), radius * math.sin(angle), z)))
        rings.append(ring)
    for i in range(len(rings) - 1):
        for j in range(segments):
            k = (j + 1) % segments
            bm.faces.new((rings[i][j], rings[i][k], rings[i + 1][k], rings[i + 1][j]))
    if profile[0][0] < 0.02:
        bm.faces.new(list(reversed(rings[0])))
    if profile[-1][0] < 0.02:
        bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    return mesh_object(name, bm, material, parent, location, rotation)


def make_petal(name, material, parent, length, width, arch, thickness):
    bm = bmesh.new()
    segs_u, segs_v = 12, 7
    grid = {}
    for iu in range(segs_u + 1):
        u = iu / segs_u
        envelope = math.sin(math.pi * u) ** 0.78
        envelope *= 0.62 + 0.38 * (1.0 - u)
        for iv in range(segs_v + 1):
            v = iv / segs_v * 2.0 - 1.0
            x = v * width * envelope
            y = u * length
            z = arch * math.sin(math.pi * u) * (1.0 - 0.45 * v * v)
            z -= 0.05 * (v * v) * envelope
            grid[(iu, iv)] = bm.verts.new((x, y, z))
    for iu in range(segs_u):
        for iv in range(segs_v):
            bm.faces.new(
                (
                    grid[(iu, iv)],
                    grid[(iu + 1, iv)],
                    grid[(iu + 1, iv + 1)],
                    grid[(iu, iv + 1)],
                )
            )
    bmesh.ops.solidify(bm, geom=list(bm.faces), thickness=thickness)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    return mesh_object(name, bm, material, parent)


def key_euler(obj, axis, degrees, frame):
    obj.rotation_euler[axis] = math.radians(degrees)
    obj.keyframe_insert(data_path="rotation_euler", frame=frame, index=axis)


def ease(obj):
    action = obj.animation_data.action if obj.animation_data else None
    if action is None:
        return
    for curve in action.fcurves:
        for point in curve.keyframe_points:
            point.interpolation = "BEZIER"
            point.easing = "EASE_IN_OUT"


def build_bloom(materials):
    root = link_object(bpy.data.objects.new("bloom_root", None))
    hinges = []
    meshes = []
    for index in range(8):
        hinge = link_object(bpy.data.objects.new(f"hinge_outer_{index}", None), root)
        hinge.rotation_euler[2] = index * math.tau / 8.0 + math.radians(6)
        petal = make_petal(
            f"petal_outer_{index}",
            materials.hero_teal,
            hinge,
            length=1.18 + (index % 3) * 0.06,
            width=0.40 - (index % 2) * 0.04,
            arch=0.30 + (index % 2) * 0.05,
            thickness=0.028,
        )
        petal.rotation_euler.z = math.radians(7 if index % 2 == 0 else -8)
        petal.scale = (0.92 + (index % 3) * 0.06, 1.0, 1.0)
        hinges.append((hinge, "outer", index))
        meshes.append(petal)
    for index in range(5):
        hinge = link_object(bpy.data.objects.new(f"hinge_inner_{index}", None), root)
        hinge.rotation_euler[2] = index * math.tau / 5.0 + math.radians(18)
        petal = make_petal(
            f"petal_inner_{index}",
            materials.hero_cream,
            hinge,
            length=0.74,
            width=0.30,
            arch=0.26,
            thickness=0.03,
        )
        hinges.append((hinge, "inner", index))
        meshes.append(petal)
    core = uv_sphere("bloom_core", 0.2, materials.hero_cream, root, (0, 0, 0.34), segments=20)
    meshes.append(core)
    for hinge, kind, index in hinges:
        stagger = (index % 4) * 2
        if kind == "outer":
            key_euler(hinge, 0, 82, 1)
            key_euler(hinge, 0, 80, 10 + stagger)
            key_euler(hinge, 0, 34, 34 + stagger)
            key_euler(hinge, 0, 46, 46)
            key_euler(hinge, 0, 42, FRAME_END)
        else:
            key_euler(hinge, 0, 76, 1)
            key_euler(hinge, 0, 74, 14)
            key_euler(hinge, 0, 48, 40)
            key_euler(hinge, 0, 46, FRAME_END)
        ease(hinge)
    root.scale = (0.86, 0.86, 0.86)
    root.keyframe_insert(data_path="scale", frame=1)
    root.scale = (1.04, 1.04, 1.04)
    root.keyframe_insert(data_path="scale", frame=36)
    root.scale = (1.0, 1.0, 1.0)
    root.keyframe_insert(data_path="scale", frame=FRAME_END)
    ease(root)
    emit = materials.hero_cream_node.inputs["Emission Strength"]
    for frame, value in ((1, 0.15), (14, 2.4), (30, 0.9), (FRAME_END, 0.55)):
        emit.default_value = value
        emit.keyframe_insert(data_path="default_value", frame=frame)
    teal_emit = materials.hero_teal_node.inputs["Emission Strength"]
    for frame, value in ((1, 0.08), (16, 0.7), (FRAME_END, 0.22)):
        teal_emit.default_value = value
        teal_emit.keyframe_insert(data_path="default_value", frame=frame)
    return root, meshes


def empty_root(name):
    return link_object(bpy.data.objects.new(name, None))


def add_halo(root, materials):
    return make_torus(
        f"halo_{root.name}",
        0.86,
        0.028,
        materials.icon_teal,
        root,
        (0, 0.2, 0.5),
        (math.pi / 2, 0, 0),
        major_seg=20,
        minor_seg=6,
    )


def seat(root):
    bpy.context.view_layer.update()
    points = []
    for obj in root.children_recursive:
        if obj.type != "MESH":
            continue
        for corner in obj.bound_box:
            points.append(obj.matrix_world @ mathutils.Vector(corner))
    if not points:
        return
    xs = [point.x for point in points]
    zs = [point.z for point in points]
    ys = [point.y for point in points]
    root.location.x -= (min(xs) + max(xs)) / 2
    root.location.y -= (min(ys) + max(ys)) / 2
    root.location.z -= min(zs) - 0.02


def build_icons(materials):
    teal = materials.icon_teal
    cream = materials.icon_cream
    roots = []

    memory = empty_root("TabMemory")
    for index in range(6):
        hinge = link_object(bpy.data.objects.new(f"mini_hinge_{index}", None), memory)
        hinge.rotation_euler = (math.radians(58), 0, index * math.tau / 6)
        make_petal(f"mini_petal_{index}", teal, hinge, 0.62, 0.24, 0.16, 0.045)
    uv_sphere("mini_core", 0.16, cream, memory, (0, 0, 0.22), segments=14)
    roots.append(memory)

    collections = empty_root("TabCollections")
    spots = [(-0.32, 0.0, 0.26), (0.32, 0.0, 0.26), (-0.32, 0.0, 0.9), (0.32, 0.0, 0.9)]
    for index, spot in enumerate(spots):
        rounded_box(
            f"tile_{index}",
            (0.5, 0.16, 0.5),
            0.08,
            cream if index == 3 else teal,
            collections,
            spot,
        )
    roots.append(collections)

    brain = empty_root("TabBrain")
    uv_sphere("brain_core", 0.22, cream, brain, (0, 0, 0.48), segments=14)
    for index in range(3):
        angle = -math.pi / 2 + index * math.tau / 3
        point = (math.cos(angle) * 0.58, 0.12, 0.48 + math.sin(angle) * 0.42)
        uv_sphere(f"brain_node_{index}", 0.13, teal, brain, point, segments=12)
        cylinder_between(f"brain_link_{index}", (0, 0, 0.48), point, 0.025, teal, brain, sides=6)
    roots.append(brain)

    today = empty_root("TabToday")
    uv_sphere("sun", 0.34, cream, today, (0, 0, 0.55), segments=16)
    for index in range(8):
        angle = index * math.tau / 8
        center = (math.cos(angle) * 0.62, 0.0, 0.55 + math.sin(angle) * 0.62)
        rounded_box(
            f"ray_{index}",
            (0.16, 0.08, 0.28),
            0.04,
            cream,
            today,
            center,
            (0, angle - math.pi / 2, 0),
        )
    uv_sphere("sun_bloom", 0.14, teal, today, (0, -0.08, 0.55), segments=12)
    roots.append(today)

    recipe = empty_root("IconRecipe")
    lathe(
        "bowl",
        [(0.02, 0.02), (0.34, 0.08), (0.52, 0.28), (0.56, 0.42), (0.48, 0.48), (0.40, 0.40)],
        teal,
        recipe,
    )
    make_petal("herb", teal, recipe, 0.55, 0.18, 0.12, 0.03).location = (-0.05, -0.12, 0.42)
    uv_sphere("yolk", 0.12, cream, recipe, (0.08, 0.02, 0.36), segments=12)
    roots.append(recipe)

    receipt = empty_root("IconReceipt")
    rounded_box("slip", (0.72, 0.12, 1.15), 0.06, cream, receipt, (0, 0, 0.62))
    for index, z in enumerate((0.95, 0.74, 0.53)):
        rounded_box(f"line_{index}", (0.42, 0.08, 0.045), 0.015, teal, receipt, (0, -0.06, z))
    uv_sphere("paid", 0.07, teal, receipt, (0, -0.08, 0.28), segments=10)
    roots.append(receipt)

    shopping = empty_root("IconShopping")
    rounded_box("bag", (0.78, 0.28, 0.72), 0.1, teal, shopping, (0, 0, 0.42))
    make_torus("handle_l", 0.16, 0.035, cream, shopping, (-0.18, 0, 0.92), (math.pi / 2, 0, 0))
    make_torus("handle_r", 0.16, 0.035, cream, shopping, (0.18, 0, 0.92), (math.pi / 2, 0, 0))
    roots.append(shopping)

    lesson = empty_root("IconLesson")
    rounded_box("cover_l", (0.46, 0.08, 0.62), 0.05, teal, lesson, (-0.28, 0.04, 0.4), (0, -0.5, 0.15))
    rounded_box("cover_r", (0.46, 0.08, 0.62), 0.05, teal, lesson, (0.28, 0.04, 0.4), (0, 0.5, -0.15))
    rounded_box("pages", (0.62, 0.06, 0.5), 0.03, cream, lesson, (0, -0.02, 0.38))
    roots.append(lesson)

    quote = empty_root("IconQuote")
    for index, x in enumerate((-0.28, 0.28)):
        uv_sphere(f"comma_{index}", 0.2, teal, quote, (x, 0, 0.62), scale=(0.7, 0.55, 1.15), segments=14)
        uv_sphere(f"dot_{index}", 0.09, cream, quote, (x + 0.12, 0, 0.28), segments=10)
    roots.append(quote)

    link = empty_root("IconLink")
    make_torus("link_a", 0.28, 0.07, teal, link, (-0.18, 0, 0.48), (0, math.pi / 2, 0))
    make_torus("link_b", 0.28, 0.07, cream, link, (0.18, 0, 0.48), (math.pi / 2, 0, 0))
    roots.append(link)

    document = empty_root("IconDocument")
    rounded_box("page", (0.78, 0.1, 1.0), 0.06, cream, document, (0, 0, 0.55))
    rounded_box("fold", (0.28, 0.08, 0.28), 0.04, teal, document, (0.24, -0.06, 0.9), (0, 0, 0.7))
    roots.append(document)

    travel = empty_root("IconTravel")
    uv_sphere("body", 0.22, teal, travel, (0, 0, 0.48), scale=(0.7, 1.7, 0.55), segments=14)
    rounded_box("wing", (1.15, 0.28, 0.06), 0.03, teal, travel, (0, 0.05, 0.48))
    rounded_box("tail", (0.08, 0.22, 0.32), 0.02, cream, travel, (0, 0.32, 0.66))
    roots.append(travel)

    work = empty_root("IconWork")
    rounded_box("case", (0.95, 0.28, 0.62), 0.08, teal, work, (0, 0, 0.4))
    make_torus("briefcase_handle", 0.16, 0.035, cream, work, (0, 0, 0.78), (0, math.pi / 2, 0))
    rounded_box("clasp", (0.16, 0.08, 0.12), 0.02, cream, work, (0, -0.16, 0.42))
    roots.append(work)

    home = empty_root("IconHome")
    rounded_box("house", (0.78, 0.36, 0.58), 0.06, teal, home, (0, 0, 0.36))
    lathe(
        "roof",
        [(0.62, 0.0), (0.02, 0.48)],
        teal,
        home,
        (0, 0, 0.64),
        (0, 0, math.pi / 4),
        segments=4,
    )
    uv_sphere("window", 0.1, cream, home, (0, -0.2, 0.42), scale=(1.3, 0.4, 1.0), segments=10)
    roots.append(home)

    code = empty_root("IconCode")
    cylinder_between("chev_l_a", (-0.66, 0, 0.48), (-0.30, 0, 0.76), 0.07, teal, code)
    cylinder_between("chev_l_b", (-0.66, 0, 0.48), (-0.30, 0, 0.20), 0.07, teal, code)
    cylinder_between("chev_r_a", (0.66, 0, 0.48), (0.30, 0, 0.76), 0.07, teal, code)
    cylinder_between("chev_r_b", (0.66, 0, 0.48), (0.30, 0, 0.20), 0.07, teal, code)
    cylinder_between("slash", (0.14, 0, 0.78), (-0.14, 0, 0.18), 0.055, cream, code)
    roots.append(code)

    chat = empty_root("IconChat")
    rounded_box("bubble_a", (0.72, 0.22, 0.5), 0.12, teal, chat, (-0.12, 0.04, 0.62))
    rounded_box("bubble_b", (0.58, 0.2, 0.42), 0.1, cream, chat, (0.22, -0.06, 0.28))
    roots.append(chat)

    article = empty_root("IconArticle")
    rounded_box("sheet", (0.95, 0.1, 0.78), 0.06, teal, article, (0, 0, 0.48))
    rounded_box("headline", (0.62, 0.08, 0.12), 0.03, cream, article, (0, -0.06, 0.7))
    rounded_box("column", (0.28, 0.08, 0.28), 0.03, cream, article, (-0.22, -0.06, 0.38))
    roots.append(article)

    search = empty_root("IconSearch")
    make_torus("lens", 0.34, 0.075, teal, search, (-0.06, 0, 0.62), (math.pi / 2, 0, 0))
    cylinder_between("search_handle", (0.22, 0, 0.36), (0.5, 0, 0.08), 0.07, cream, search, sides=8)
    roots.append(search)

    favorite = empty_root("IconFavorite")
    make_star("star", teal, favorite)
    uv_sphere("star_heart", 0.1, cream, favorite, (0, -0.08, 0.58), segments=10)
    roots.append(favorite)

    add = empty_root("IconAdd")
    rounded_box("plus_v", (0.22, 0.12, 0.78), 0.06, teal, add, (0, 0, 0.5))
    rounded_box("plus_h", (0.78, 0.12, 0.22), 0.06, cream, add, (0, -0.02, 0.5))
    roots.append(add)

    settings = empty_root("IconSettings")
    for index, (z, knob) in enumerate(((0.78, -0.22), (0.5, 0.16), (0.22, -0.02))):
        rounded_box(f"track_{index}", (0.9, 0.1, 0.1), 0.04, teal, settings, (0, 0, z))
        uv_sphere(f"knob_{index}", 0.1, cream, settings, (knob, -0.06, z), segments=10)
    roots.append(settings)

    scan = empty_root("IconScan")
    for index, shift in enumerate((0.0, 0.12, 0.24)):
        rounded_box(
            f"photo_{index}",
            (0.78, 0.08, 0.56),
            0.05,
            cream if index == 2 else teal,
            scan,
            (shift * 0.3, -shift, 0.34 + shift),
        )
    roots.append(scan)

    send = empty_root("IconSend")
    make_torus("send_ring", 0.4, 0.075, teal, send, (0, 0, 0.5), (math.pi / 2, 0, 0))
    cylinder_between("arrow_shaft", (-0.12, -0.08, 0.36), (0.16, -0.08, 0.7), 0.06, cream, send, sides=8)
    uv_sphere("arrow_head", 0.12, cream, send, (0.22, -0.1, 0.78), scale=(0.7, 0.55, 1.15), segments=10)
    roots.append(send)

    share = empty_root("IconShare")
    rounded_box("share_box", (0.7, 0.14, 0.56), 0.08, teal, share, (0, 0, 0.36))
    cylinder_between("share_arrow", (0, 0, 0.55), (0, -0.1, 0.95), 0.06, cream, share, sides=8)
    uv_sphere("share_tip", 0.1, cream, share, (0, -0.12, 1.02), scale=(1.3, 0.6, 0.8), segments=10)
    roots.append(share)

    bell = empty_root("IconBell")
    lathe(
        "bell_body",
        [(0.08, 0.85), (0.16, 0.7), (0.34, 0.42), (0.42, 0.22), (0.16, 0.16)],
        teal,
        bell,
    )
    uv_sphere("clapper", 0.08, cream, bell, (0, 0, 0.24), segments=10)
    roots.append(bell)

    for root in roots:
        seat(root)
    return roots


def new_camera():
    data = bpy.data.cameras.new("camera")
    data.lens = 60
    data.clip_start = 0.01
    data.clip_end = 80
    obj = link_object(bpy.data.objects.new("camera", data))
    bpy.context.scene.camera = obj
    return obj


def aim(obj, target):
    direction = mathutils.Vector(target) - obj.location
    obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()


def frame_camera(camera, kind):
    camera.data.type = "PERSP"
    if kind == "front":
        camera.location = (2.55, -3.35, 1.65)
        aim(camera, (0.0, 0.0, 0.05))
        camera.data.lens = 58
    elif kind == "top":
        camera.location = (0.55, -2.15, 3.55)
        aim(camera, (0.0, 0.0, 0.0))
        camera.data.lens = 52
    elif kind == "app":
        camera.location = (1.62, -3.2, 1.28)
        aim(camera, (0.0, 0.0, 0.36))
        camera.data.lens = 70
    else:
        camera.location = (0.15, -5.4, 1.15)
        aim(camera, (0.0, 0.0, 0.48))
        camera.data.type = "ORTHO"
        camera.data.ortho_scale = 1.35


def new_area(name, location, energy, color, size=2.4):
    light = bpy.data.lights.new(name, "AREA")
    light.energy = energy
    light.color = color
    light.size = size
    obj = link_object(bpy.data.objects.new(name, light))
    obj.location = location
    aim(obj, (0, 0, 0.3))
    return obj


def build_world():
    world = bpy.data.worlds.new("studio")
    world.use_nodes = True
    bpy.context.scene.world = world
    background = world.node_tree.nodes.get("Background")
    background.inputs["Color"].default_value = CANVAS_DARK
    background.inputs["Strength"].default_value = 0.55


def build_floors():
    hero = rounded_box("hero_floor", (14, 14, 0.04), 0.01, None, location=(0, 0, -0.62))
    icon = rounded_box("icon_floor", (8, 8, 0.02), 0.01, None, location=(0, 0, -0.02))
    for floor in (hero, icon):
        floor.is_shadow_catcher = True
    return hero, icon


def descendants(root):
    return list(root.children_recursive)


def hide_tree(root, hidden):
    root.hide_render = hidden
    for child in descendants(root):
        child.hide_render = hidden


def show_shot(bloom_root, icon_roots, hero_floor, icon_floor, icon_name, strong):
    hide_tree(bloom_root, icon_name is not None)
    hero_floor.hide_render = True
    icon_floor.hide_render = True
    for root in icon_roots:
        hide_tree(root, root.name != icon_name)
    for obj in bpy.data.objects:
        if obj.name.startswith("halo_"):
            obj.hide_render = (not strong) or (icon_name is None) or (not obj.name.endswith(icon_name))


def setup_compositor(plate_color):
    scene = bpy.context.scene
    scene.use_nodes = True
    tree = scene.node_tree
    tree.nodes.clear()
    layers = tree.nodes.new("CompositorNodeRLayers")
    composite = tree.nodes.new("CompositorNodeComposite")
    if plate_color is None:
        tree.links.new(layers.outputs["Image"], composite.inputs["Image"])
        scene.render.image_settings.color_mode = "RGBA"
        return
    color = tree.nodes.new("CompositorNodeRGB")
    color.outputs[0].default_value = (plate_color[0], plate_color[1], plate_color[2], 1)
    over = tree.nodes.new("CompositorNodeAlphaOver")
    tree.links.new(color.outputs[0], over.inputs[1])
    tree.links.new(layers.outputs["Image"], over.inputs[2])
    glare = tree.nodes.new("CompositorNodeGlare")
    glare.glare_type = "FOG_GLOW"
    glare.quality = "MEDIUM"
    glare.threshold = 0.82
    glare.size = 6
    tree.links.new(over.outputs["Image"], glare.inputs["Image"])
    tree.links.new(glare.outputs["Image"], composite.inputs["Image"])
    scene.render.image_settings.color_mode = "RGB"


def render_still(path, width, samples):
    scene = bpy.context.scene
    scene.render.resolution_x = width
    scene.render.resolution_y = width
    scene.eevee.taa_render_samples = max(12, samples)
    scene.cycles.samples = samples
    scene.cycles.adaptive_threshold = 0.03
    os.makedirs(os.path.dirname(path), exist_ok=True)
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    print(f"rendered {path}", flush=True)


def render_animation(folder, samples):
    scene = bpy.context.scene
    os.makedirs(folder, exist_ok=True)
    scene.render.resolution_x = 640
    scene.render.resolution_y = 640
    scene.eevee.taa_render_samples = max(8, samples)
    scene.cycles.samples = samples
    scene.cycles.adaptive_threshold = 0.045
    scene.render.filepath = os.path.join(folder, "frame_")
    bpy.ops.render.render(animation=True)
    print(f"rendered animation {folder}", flush=True)


def encode_splash(folder, destination):
    os.makedirs(os.path.dirname(destination), exist_ok=True)
    subprocess.check_call(
        [
            "ffmpeg",
            "-y",
            "-framerate",
            str(FPS),
            "-start_number",
            "1",
            "-i",
            os.path.join(folder, "frame_%04d.png"),
            "-c:v",
            "libx265",
            "-tag:v",
            "hvc1",
            "-pix_fmt",
            "yuv420p",
            "-crf",
            "30",
            "-preset",
            "medium",
            "-movflags",
            "+faststart",
            "-an",
            destination,
        ]
    )
    marked = destination + ".marked.mp4"
    subprocess.check_call(
        [
            "ffmpeg",
            "-y",
            "-i",
            destination,
            "-vf",
            "drawtext=fontfile=/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf:text=Rembloom:fontsize=52:fontcolor=0xF0ABFC:x=(w-text_w)/2:y=h*0.78:alpha='if(lt(t,1.35),0,min(1,(t-1.35)/0.5))'",
            "-c:v",
            "libx265",
            "-tag:v",
            "hvc1",
            "-pix_fmt",
            "yuv420p",
            "-crf",
            "30",
            "-an",
            "-movflags",
            "+faststart",
            marked,
        ]
    )
    os.replace(marked, destination)
    print(f"encoded {destination}", flush=True)


def export_usdz(path, bloom_root):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if not hasattr(bpy.ops.wm, "usd_export"):
        print("usdz export is not available in this Blender build", flush=True)
        return
    bpy.ops.object.select_all(action="DESELECT")
    for obj in descendants(bloom_root):
        if obj.type == "MESH" and "shadow" not in obj.name:
            obj.select_set(True)
    bpy.ops.wm.usd_export(
        filepath=path,
        selected_objects_only=True,
        export_animation=False,
        export_materials=True,
        generate_preview_surface=True,
        convert_orientation=True,
        export_global_up_selection="Y",
        export_global_forward_selection="NEGATIVE_Z",
        evaluation_mode="RENDER",
    )
    print(f"exported {path}", flush=True)


def render_preview(out, materials, camera, bloom_root, icons, hero_floor, icon_floor):
    bpy.context.scene.frame_set(FRAME_END)
    materials.apply("light", "medium")
    show_shot(bloom_root, icons, hero_floor, icon_floor, None, False)
    frame_camera(camera, "front")
    setup_compositor(CANVAS_LIGHT)
    render_still(os.path.join(out, "preview-beauty.png"), 640, 12)
    frame_camera(camera, "app")
    render_still(os.path.join(out, "preview-app.png"), 512, 12)
    frame_camera(camera, "ui")
    setup_compositor(None)
    for name in ("TabMemory", "TabBrain", "TabCollections", "IconRecipe", "IconCode", "IconHome"):
        show_shot(bloom_root, icons, hero_floor, icon_floor, name, name.startswith("Tab"))
        materials.apply("light", "strong" if name.startswith("Tab") else "medium")
        render_still(os.path.join(out, f"preview-{name}.png"), 256, 8)
    materials.apply("dark", "medium")
    show_shot(bloom_root, icons, hero_floor, icon_floor, "IconChat", False)
    render_still(os.path.join(out, "preview-IconChat-dark.png"), 256, 8)


def render_beauty(out, materials, camera, bloom_root, icons, hero_floor, icon_floor):
    bpy.context.scene.frame_set(FRAME_END)
    show_shot(bloom_root, icons, hero_floor, icon_floor, None, False)
    shots = (
        ("light", "front", "beauty-light.png"),
        ("light", "top", "beauty-top.png"),
        ("dark", "front", "beauty-dark.png"),
    )
    for palette, camera_kind, filename in shots:
        materials.apply(palette, "medium")
        setup_compositor(PALETTES[palette]["world"])
        frame_camera(camera, camera_kind)
        render_still(os.path.join(out, filename), 1280, 40)


def render_app_icons(out, materials, camera, bloom_root, icons, hero_floor, icon_floor):
    bpy.context.scene.frame_set(FRAME_END)
    show_shot(bloom_root, icons, hero_floor, icon_floor, None, False)
    frame_camera(camera, "app")
    for palette, filename in (("dark", "app-icon-dark.png"), ("tinted", "app-icon-tinted.png")):
        materials.apply(palette, "strong")
        setup_compositor(PALETTES[palette]["world"])
        render_still(os.path.join(out, filename), 1024, 24)
    shutil.copy(os.path.join(out, "app-icon-dark.png"), os.path.join(out, "app-icon-light.png"))


def render_icons(out, materials, camera, bloom_root, icons, hero_floor, icon_floor, only=None):
    bpy.context.scene.frame_set(1)
    frame_camera(camera, "ui")
    setup_compositor(None)
    folder = os.path.join(out, "icons")
    tabs = {"TabMemory", "TabCollections", "TabBrain", "TabToday"}
    for palette in ("dark",):
        for root in icons:
            if only and root.name not in only:
                continue
            level = "medium"
            strong = False
            if root.name in tabs:
                level = "quiet"
                strong = False
            materials.apply(palette, level)
            show_shot(bloom_root, icons, hero_floor, icon_floor, root.name, strong)
            render_still(os.path.join(folder, f"{root.name}-{palette}.png"), 256, 16)
            shutil.copy(
                os.path.join(folder, f"{root.name}-{palette}.png"),
                os.path.join(folder, f"{root.name}-light.png"),
            )
            if root.name in tabs:
                materials.apply(palette, "strong")
                show_shot(bloom_root, icons, hero_floor, icon_floor, root.name, True)
                render_still(os.path.join(folder, f"{root.name}On-{palette}.png"), 256, 16)
                shutil.copy(
                    os.path.join(folder, f"{root.name}On-{palette}.png"),
                    os.path.join(folder, f"{root.name}On-light.png"),
                )
    if only:
        return
    materials.apply("light", "strong")
    show_shot(bloom_root, icons, hero_floor, icon_floor, None, False)
    frame_camera(camera, "front")
    setup_compositor(None)
    # A transparent settled bloom for empty states. Frame 58 is the open pose.
    bpy.context.scene.frame_set(FRAME_END)
    hero_floor.hide_render = True
    materials.apply("dark", "strong")
    render_still(os.path.join(folder, "BloomMark-dark.png"), 512, 16)
    shutil.copy(os.path.join(folder, "BloomMark-dark.png"), os.path.join(folder, "BloomMark-light.png"))


def add_memory_cards():
    """Screenshot cards fly into the bloom and disappear. Splash only."""
    starts = [(-2.6, -0.6, 1.7), (2.5, -0.3, 0.55), (0.3, -1.6, 2.15)]
    colors = (VIOLET, TEAL, PINK)
    for index, (start, color) in enumerate(zip(starts, colors)):
        material, node = principled(f"card_{index}")
        node.inputs["Base Color"].default_value = color
        node.inputs["Emission Color"].default_value = color
        node.inputs["Emission Strength"].default_value = 0.45
        node.inputs["Transmission Weight"].default_value = 0.35
        node.inputs["Roughness"].default_value = 0.06
        card = rounded_box(f"memory_card_{index}", (0.78, 0.045, 1.12), 0.08, material)
        card.location = start
        card.rotation_euler = (0.35, 0.25 * index, 0.4)
        card.keyframe_insert("location", frame=8)
        card.keyframe_insert("rotation_euler", frame=8)
        card.keyframe_insert("scale", frame=8)
        card.location = (0.04 * index, 0.05, 0.42)
        card.rotation_euler = (0.05, 0.0, 0.1)
        card.scale = (0.22, 0.22, 0.22)
        card.keyframe_insert("location", frame=34)
        card.keyframe_insert("rotation_euler", frame=34)
        card.keyframe_insert("scale", frame=34)
        card.scale = (0.001, 0.001, 0.001)
        card.keyframe_insert("scale", frame=44)


def render_splash(out, materials, camera, bloom_root, icons, hero_floor, icon_floor):
    show_shot(bloom_root, icons, hero_floor, icon_floor, None, False)
    frame_camera(camera, "front")
    add_memory_cards()
    materials.apply("dark", "strong")
    setup_compositor(PALETTES["dark"]["world"])
    folder = os.path.join(out, "splash-dark")
    render_animation(folder, 8)
    encode_splash(folder, os.path.join(out, "bloom-splash-dark.mp4"))
    shutil.copy(os.path.join(out, "bloom-splash-dark.mp4"), os.path.join(out, "bloom-splash-light.mp4"))
    still = os.path.join(folder, f"frame_{FRAME_END:04d}.png")
    subprocess.check_call(["ffmpeg", "-y", "-i", still, os.path.join(out, "splash-still-dark.png")])
    shutil.copy(os.path.join(out, "splash-still-dark.png"), os.path.join(out, "splash-still-light.png"))


def main():
    out, mode, repo, only = argv_after_split()
    os.makedirs(out, exist_ok=True)
    fresh_scene()
    build_world()
    materials = Materials()
    camera = new_camera()
    new_area("key", (2.4, -2.4, 3.6), 520, (0.55, 0.28, 1.0), 2.4)
    new_area("fill", (-3.0, -1.4, 1.5), 340, (0.05, 0.9, 0.82), 3.2)
    new_area("rim", (0.2, 3.2, 2.5), 460, (1.0, 0.22, 0.55), 1.8)
    bloom_root, _meshes = build_bloom(materials)
    icons = build_icons(materials)
    hero_floor, icon_floor = build_floors()
    materials.apply("light", "medium")
    if mode == "preview":
        render_preview(out, materials, camera, bloom_root, icons, hero_floor, icon_floor)
    if mode in ("beauty", "all"):
        render_beauty(out, materials, camera, bloom_root, icons, hero_floor, icon_floor)
    if mode == "app":
        render_app_icons(out, materials, camera, bloom_root, icons, hero_floor, icon_floor)
    if mode in ("icons", "all"):
        if not only:
            render_app_icons(out, materials, camera, bloom_root, icons, hero_floor, icon_floor)
        render_icons(out, materials, camera, bloom_root, icons, hero_floor, icon_floor, only or None)
    if mode in ("splash", "all"):
        render_splash(out, materials, camera, bloom_root, icons, hero_floor, icon_floor)
    if mode in ("usdz", "all"):
        bpy.context.scene.frame_set(FRAME_END)
        show_shot(bloom_root, icons, hero_floor, icon_floor, None, False)
        export_usdz(os.path.join(out, "Bloom.usdz"), bloom_root)
    if mode in ("pack", "all") and repo:
        pack_into_repo(out, repo)
    print(f"done {mode} -> {out}", flush=True)


PACK_SOURCE = r'''
import json, os, shutil, subprocess, sys
from PIL import Image, ImageDraw, ImageFont
out, repo = sys.argv[1], sys.argv[2]

def quantize(path):
    subprocess.call(["pngquant", "--quality=60-92", "--force", "--skip-if-larger", "--output", path, path])

def fit(src, size, dest, opaque=False):
    image = Image.open(src).convert("RGBA")
    image = image.resize((size, size), Image.Resampling.LANCZOS)
    if opaque:
        background = Image.new("RGB", (size, size), (6, 6, 12))
        background.paste(image, mask=image.split()[-1])
        background.save(dest, "PNG")
    else:
        image.save(dest, "PNG")
        quantize(dest)

icon_root = os.path.join(repo, "ScreenMind/Assets.xcassets")
app_dir = os.path.join(icon_root, "AppIcon.appiconset")
os.makedirs(app_dir, exist_ok=True)
for src, dest in (
    ("app-icon-light.png", "AppIcon.png"),
    ("app-icon-dark.png", "AppIcon-dark.png"),
    ("app-icon-tinted.png", "AppIcon-tinted.png"),
):
    fit(os.path.join(out, src), 1024, os.path.join(app_dir, dest), opaque=True)
app_json = {
  "images": [
    {"filename": "AppIcon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"},
    {"appearances": [{"appearance": "luminosity", "value": "dark"}], "filename": "AppIcon-dark.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"},
    {"appearances": [{"appearance": "luminosity", "value": "tinted"}], "filename": "AppIcon-tinted.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}
  ],
  "info": {"author": "xcode", "version": 1}
}
json.dump(app_json, open(os.path.join(app_dir, "Contents.json"), "w"), indent=2)
json.dump({"info": {"author": "xcode", "version": 1}}, open(os.path.join(icon_root, "Contents.json"), "w"), indent=2)

def imageset(name, light_src, dark_src, large=False):
    folder = os.path.join(icon_root, "BloomIcons", f"{name}.imageset")
    os.makedirs(folder, exist_ok=True)
    twos, threes = (400, 600) if large else (56, 84)
    fit(light_src, twos, os.path.join(folder, "icon@2x.png"))
    fit(light_src, threes, os.path.join(folder, "icon@3x.png"))
    fit(dark_src, twos, os.path.join(folder, "icon-dark@2x.png"))
    fit(dark_src, threes, os.path.join(folder, "icon-dark@3x.png"))
    payload = {
      "images": [
        {"filename": "icon@2x.png", "idiom": "universal", "scale": "2x"},
        {"filename": "icon@3x.png", "idiom": "universal", "scale": "3x"},
        {"appearances": [{"appearance": "luminosity", "value": "dark"}], "filename": "icon-dark@2x.png", "idiom": "universal", "scale": "2x"},
        {"appearances": [{"appearance": "luminosity", "value": "dark"}], "filename": "icon-dark@3x.png", "idiom": "universal", "scale": "3x"}
      ],
      "info": {"author": "xcode", "version": 1},
      "properties": {"template-rendering-intent": "original"}
    }
    json.dump(payload, open(os.path.join(folder, "Contents.json"), "w"), indent=2)

icons = os.path.join(out, "icons")
names = sorted({os.path.basename(path).rsplit("-", 1)[0] for path in os.listdir(icons) if path.endswith("-light.png")})
for name in names:
    imageset(name, os.path.join(icons, f"{name}-light.png"), os.path.join(icons, f"{name}-dark.png"), large=(name == "BloomMark"))
imageset("BloomSplashStill", os.path.join(out, "splash-still-light.png"), os.path.join(out, "splash-still-dark.png"), large=True)

bloom = os.path.join(repo, "ScreenMind/Bloom")
os.makedirs(bloom, exist_ok=True)
for filename in ("bloom-splash-light.mp4", "bloom-splash-dark.mp4", "Bloom.usdz"):
    shutil.copy(os.path.join(out, filename), os.path.join(bloom, filename))

font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 22)
labels = {
  "TabMemory": "memory", "TabMemoryOn": "memory on", "TabCollections": "collections", "TabCollectionsOn": "collections on",
  "TabBrain": "brain", "TabBrainOn": "brain on", "TabToday": "today", "TabTodayOn": "today on",
  "IconRecipe": "recipes", "IconReceipt": "receipts", "IconShopping": "shopping", "IconLesson": "learning",
  "IconQuote": "quotes", "IconLink": "links", "IconDocument": "documents", "IconTravel": "travel",
  "IconWork": "work", "IconHome": "apartments", "IconCode": "code", "IconChat": "chats",
  "IconArticle": "articles", "IconSearch": "search", "IconFavorite": "favorite", "IconAdd": "add",
  "IconSettings": "settings", "IconScan": "scan", "IconSend": "send", "IconShare": "share", "IconBell": "remind"
}
order = list(labels)
cell, cols = 180, 8
rows = (len(order) + cols - 1) // cols
sheet = Image.new("RGB", (cols * cell, rows * cell + 70), (6, 6, 12))
draw = ImageDraw.Draw(sheet)
draw.text((16, 16), "Rembloom icons  ·  aurora glass", fill=(240, 171, 252), font=font)
for index, name in enumerate(order):
    light = Image.open(os.path.join(icons, f"{name}-light.png")).convert("RGBA").resize((120, 120), Image.Resampling.LANCZOS)
    dark = Image.open(os.path.join(icons, f"{name}-dark.png")).convert("RGBA").resize((120, 120), Image.Resampling.LANCZOS)
    column, row = index % cols, index // cols
    x = column * cell + 30
    y = 60 + row * cell
    plate = Image.new("RGBA", (120, 120), (6, 6, 12, 255))
    glyph = dark.resize((96, 96), Image.Resampling.LANCZOS)
    plate.paste(glyph, (12, 8), glyph)
    sheet.paste(plate.convert("RGB"), (x, y))
    draw.text((x, y + 122), labels[name], fill=(196, 181, 253), font=font)
sheet_path = os.path.join(out, "icon-sheet.png")
sheet.save(sheet_path, "PNG")
shutil.copy(sheet_path, os.path.join(repo, "design/blender/icon-sheet.png"))
print("packed", names)
'''


def pack_into_repo(out, repo):
    helper = os.path.join(out, "_pack.py")
    with open(helper, "w", encoding="utf-8") as handle:
        handle.write(PACK_SOURCE)
    subprocess.check_call(["/usr/bin/python3", helper, out, repo])


if __name__ == "__main__":
    main()
