"""Studio Display + Mac Studio on a black desk, rendered with Cycles.

    blender -b -P render_scene.py -- --screen screen.png --out studio.png \
        [--width 2400] [--samples 600] [--preview] \
        [--geometry screen.json --final-width 2400] [--geometry-only]

All sizes are in metres and taken from the real products. X is right, Y is
away from the camera, Z is up; the desk is z = 0.
"""
import argparse
import json
import os
import math
import sys

import bmesh
import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
ap = argparse.ArgumentParser()
ap.add_argument("--screen", required=True)
ap.add_argument("--out", required=True)
ap.add_argument("--width", type=int, default=2400)
ap.add_argument("--samples", type=int, default=600)
ap.add_argument("--no-denoise", action="store_true")
ap.add_argument("--preview", action="store_true", help="half size, 96 samples")
ap.add_argument("--geometry", help="write the screen corners in output pixels to this JSON file")
ap.add_argument("--final-width", type=int, default=2400,
                help="width of the delivered picture the geometry is given for")
ap.add_argument("--geometry-only", action="store_true", help="write the geometry, do not render")
ap.add_argument("--ports-side", default="left", choices=["left", "right"],
                help="side of the Mac Studio front that carries the ports (real one: left)")
args = ap.parse_args(argv)

# ---------------------------------------------------------------- dimensions
HEAD_W, HEAD_H, HEAD_D = 0.623, 0.362, 0.018
HEAD_R = 0.0075           # corner radius seen from the front
TOTAL_H = 0.478           # desk to top of display on the tilt stand
PANEL_W, PANEL_H = 0.5967, 0.3357   # 27 in, 5120x2880 at 218 ppi
RIM = 0.0009              # aluminium lip around the glass
STAND_W, STAND_T = 0.180, 0.0085
FOOT_FRONT, FOOT_BACK = -0.112, 0.056
MS_W, MS_H, MS_R = 0.197, 0.095, 0.030
MS_X, MS_Y = -0.2130, -0.050     # centre of the Mac Studio on the desk
HEAD_Y = 0.0              # y of the back of the display head

scene = bpy.context.scene
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


# ------------------------------------------------------------------ helpers
def ring(a, b, r, n=14):
    """Rounded rectangle, half sizes a and b, corner radius r, in the XY plane."""
    r = max(r, 1e-5)
    pts = []
    for cx, cy, start in ((a - r, b - r, 0), (-a + r, b - r, 90),
                          (-a + r, -b + r, 180), (a - r, -b + r, 270)):
        for i in range(n + 1):
            t = math.radians(start + 90 * i / n)
            pts.append((cx + r * math.cos(t), cy + r * math.sin(t)))
    return pts


def slab(name, w, h, depth, r, f0, f1, n=14, fn=8):
    """Rounded-rectangle footprint w x h extruded along +Z by depth.

    f0 / f1 are the fillet radii of the edge at z = 0 and z = depth.
    """
    prof = []
    for i in range(fn + 1):
        t = math.radians(90 * i / fn)
        prof.append((f0 * (1 - math.cos(t)), f0 * (1 - math.sin(t))))
    for i in range(fn + 1):
        t = math.radians(90 * (1 - i / fn))
        prof.append((depth - f1 * (1 - math.cos(t)), f1 * (1 - math.sin(t))))
    bm = bmesh.new()
    rings = []
    for z, inset in prof:
        rings.append([bm.verts.new((x, y, z))
                      for x, y in ring(w / 2 - inset, h / 2 - inset, r - inset, n)])
    m = len(rings[0])
    for k in range(len(rings) - 1):
        for i in range(m):
            j = (i + 1) % m
            bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    bm.normal_update()
    return finish(name, bm)


def finish(name, bm, angle=35):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    me.set_sharp_from_angle(angle=math.radians(angle))
    ob = bpy.data.objects.new(name, me)
    scene.collection.objects.link(ob)
    return ob


def box(name, size, loc):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    ob = finish(name, bm)
    ob.location = loc
    return ob


def principled(name, **kw):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    b = mat.node_tree.nodes["Principled BSDF"]
    for k, v in kw.items():
        b.inputs[k].default_value = v
    return mat, b


def aluminium(name, tone=0.78, rough=0.44):
    """Bead-blasted anodised aluminium: metal with a very fine grain."""
    mat, b = principled(name, **{"Base Color": (tone, tone * 1.005, tone * 1.015, 1),
                                 "Metallic": 1.0, "Roughness": rough})
    nt = mat.node_tree
    tex = nt.nodes.new("ShaderNodeTexCoord")
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 9000
    noise.inputs["Detail"].default_value = 2
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.06
    bump.inputs["Distance"].default_value = 0.00002
    nt.links.new(tex.outputs["Object"], noise.inputs["Vector"])
    nt.links.new(noise.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], b.inputs["Normal"])
    # slow variation of roughness, as a real anodised sheet has
    n2 = nt.nodes.new("ShaderNodeTexNoise")
    n2.inputs["Scale"].default_value = 14
    n2.inputs["Detail"].default_value = 3
    mr = nt.nodes.new("ShaderNodeMapRange")
    mr.inputs["To Min"].default_value = rough - 0.03
    mr.inputs["To Max"].default_value = rough + 0.03
    nt.links.new(tex.outputs["Object"], n2.inputs["Vector"])
    nt.links.new(n2.outputs["Fac"], mr.inputs["Value"])
    nt.links.new(mr.outputs["Result"], b.inputs["Roughness"])
    return mat


def look_at(ob, target):
    d = Vector(target) - ob.location
    ob.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()


def area(name, loc, target, size, power, color=(1, 1, 1), spread=180):
    d = bpy.data.lights.new(name, "AREA")
    d.shape = "RECTANGLE"
    d.size, d.size_y = size
    d.energy = power
    d.color = color
    d.spread = math.radians(spread)
    ob = bpy.data.objects.new(name, d)
    ob.location = loc
    scene.collection.objects.link(ob)
    look_at(ob, target)
    ob.visible_camera = False
    return ob


# ---------------------------------------------------------------- materials
ALU = aluminium("Aluminium")
ALU_STAND = aluminium("AluminiumStand", tone=0.76, rough=0.45)
DARK, _ = principled("PortDark", **{"Base Color": (0.006, 0.006, 0.007, 1), "Roughness": 0.5})
TONGUE, _ = principled("Tongue", **{"Base Color": (0.03, 0.03, 0.032, 1), "Roughness": 0.4})
RUBBER, _ = principled("Rubber", **{"Base Color": (0.012, 0.012, 0.013, 1), "Roughness": 0.75})

# Screen: black glass, the picture as emission only inside the panel rectangle.
SCREEN, sb = principled("Screen", **{"Base Color": (0.0015, 0.0015, 0.0017, 1), "Roughness": 0.035,
                                     "IOR": 1.5, "Specular IOR Level": 0.32})
nt = SCREEN.node_tree
img = bpy.data.images.load(args.screen)
tex = nt.nodes.new("ShaderNodeTexImage")
tex.image = img
tex.extension = "CLIP"
tex.interpolation = "Cubic"
uv = nt.nodes.new("ShaderNodeUVMap")
nt.links.new(uv.outputs["UV"], tex.inputs["Vector"])
nt.links.new(tex.outputs["Color"], sb.inputs["Emission Color"])
sb.inputs["Emission Strength"].default_value = 1.5

# Desk: dark and a little glossy inside a soft pool, nothing at all outside it.
DESK = bpy.data.materials.new("Desk")
DESK.use_nodes = True
nt = DESK.node_tree
db = nt.nodes["Principled BSDF"]
db.inputs["Base Color"].default_value = (0.012, 0.012, 0.013, 1)
db.inputs["Roughness"].default_value = 0.16
db.inputs["Coat Weight"].default_value = 0.0
out = nt.nodes["Material Output"]
geo = nt.nodes.new("ShaderNodeNewGeometry")
mp = nt.nodes.new("ShaderNodeMapping")
mp.vector_type = "POINT"
mp.inputs["Location"].default_value = (0.0, 0.12 / 0.56, 0.0)
mp.inputs["Scale"].default_value = (1 / 0.47, 1 / 0.56, 1.0)   # radii of the pool
ln = nt.nodes.new("ShaderNodeVectorMath")
ln.operation = "LENGTH"
ramp = nt.nodes.new("ShaderNodeMapRange")
ramp.interpolation_type = "SMOOTHERSTEP"
ramp.inputs["From Min"].default_value = 0.42
ramp.inputs["From Max"].default_value = 1.0
ramp.inputs["To Min"].default_value = 1.0
ramp.inputs["To Max"].default_value = 0.0
black = nt.nodes.new("ShaderNodeEmission")
black.inputs["Color"].default_value = (0, 0, 0, 1)
black.inputs["Strength"].default_value = 0.0
mix = nt.nodes.new("ShaderNodeMixShader")
rn = nt.nodes.new("ShaderNodeTexNoise")       # faint smudges in the gloss
rn.inputs["Scale"].default_value = 6
rn.inputs["Detail"].default_value = 6
rr = nt.nodes.new("ShaderNodeMapRange")
rr.inputs["To Min"].default_value = 0.13
rr.inputs["To Max"].default_value = 0.21
nt.links.new(geo.outputs["Position"], rn.inputs["Vector"])
nt.links.new(rn.outputs["Fac"], rr.inputs["Value"])
nt.links.new(rr.outputs["Result"], db.inputs["Roughness"])
nt.links.new(geo.outputs["Position"], mp.inputs["Vector"])
nt.links.new(mp.outputs["Vector"], ln.inputs[0])
nt.links.new(ln.outputs["Value"], ramp.inputs["Value"])
nt.links.new(ramp.outputs["Result"], mix.inputs["Fac"])
nt.links.new(black.outputs[0], mix.inputs[1])
nt.links.new(db.outputs[0], mix.inputs[2])
nt.links.new(mix.outputs[0], out.inputs["Surface"])

# ------------------------------------------------------------------- desk
bm = bmesh.new()
bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=6)
desk = finish("Desk", bm)
desk.data.materials.append(DESK)

# ---------------------------------------------------------- Studio Display
head_z = TOTAL_H - HEAD_H / 2
head = slab("DisplayHead", HEAD_W, HEAD_H, HEAD_D, HEAD_R, 0.004, 0.0011)
head.rotation_euler = (math.radians(90), 0, 0)     # local +Z (front) -> world -Y
head.location = (0, HEAD_Y, head_z)
head.data.materials.append(ALU)

# cover glass, flush with the front, inset by the aluminium lip
gw, gh = HEAD_W - 2 * RIM, HEAD_H - 2 * RIM
bm = bmesh.new()
vs = [bm.verts.new((x, y, 0)) for x, y in ring(gw / 2, gh / 2, HEAD_R - RIM, 14)]
f = bm.faces.new(vs)
uvl = bm.loops.layers.uv.new("UVMap")
for loop in f.loops:
    x, y = loop.vert.co.x, loop.vert.co.y
    loop[uvl].uv = (x / PANEL_W + 0.5, y / PANEL_H + 0.5)
glass = finish("Glass", bm)
glass.rotation_euler = (math.radians(90), 0, 0)
glass.location = (0, HEAD_Y - HEAD_D - 0.00005, head_z)
glass.data.materials.append(SCREEN)

# tilt stand: one curved sheet, foot on the desk, neck up the back
path = [(FOOT_FRONT, STAND_T / 2)]
R = 0.034
cy, cz = FOOT_BACK - STAND_T / 2 - R, STAND_T / 2 + R
for i in range(25):
    t = math.radians(-90 + 90 * i / 24)
    path.append((cy + R * math.cos(t), cz + R * math.sin(t)))
path.append((FOOT_BACK - STAND_T / 2, 0.300))
bm = bmesh.new()
prev = None
for y, z in path:
    a = bm.verts.new((-STAND_W / 2, y, z))
    b = bm.verts.new((STAND_W / 2, y, z))
    if prev:
        bm.faces.new((prev[0], prev[1], b, a))
    prev = (a, b)
stand = finish("Stand", bm, angle=60)
stand.data.materials.append(ALU_STAND)
sol = stand.modifiers.new("Solidify", "SOLIDIFY")
sol.thickness = STAND_T
sol.offset = 0
bev = stand.modifiers.new("Bevel", "BEVEL")
bev.width = 0.0016
bev.segments = 4
bev.limit_method = "ANGLE"
bev.angle_limit = math.radians(50)
stand.modifiers.new("Normals", "WEIGHTED_NORMAL")

hinge = box("Hinge", (0.150, FOOT_BACK - STAND_T - HEAD_Y, 0.050),
            (0, (HEAD_Y + FOOT_BACK - STAND_T) / 2, 0.262))
hinge.data.materials.append(ALU_STAND)

# -------------------------------------------------------------- Mac Studio
FOOT_GAP = 0.0030
body = slab("MacStudio", MS_W, MS_W, MS_H, MS_R, 0.0045, 0.0045, n=24, fn=8)
body.location = (MS_X, MS_Y, FOOT_GAP)
body.data.materials.append(ALU)
body.data.materials.append(DARK)

bm = bmesh.new()
bmesh.ops.create_cone(bm, cap_ends=True, segments=96, radius1=0.089, radius2=0.089, depth=FOOT_GAP + 0.002)
foot = finish("FootRing", bm)
foot.location = (MS_X, MS_Y, (FOOT_GAP + 0.002) / 2)
foot.data.materials.append(RUBBER)

side = -1 if args.ports_side == "left" else 1
front_y = MS_Y - MS_W / 2
PORT_Z = FOOT_GAP + 0.0335
# Ports are dark insets lying on the face: at this scale a 2.6 mm slot reads
# the same as a cut, and the face keeps its clean shading.
for cx, w, h in ((side * 0.0600, 0.0086, 0.0027), (side * 0.0385, 0.0086, 0.0027),
                 (side * 0.0020, 0.0245, 0.0022)):
    bm = bmesh.new()
    bm.faces.new([bm.verts.new((x, y, 0)) for x, y in ring(w / 2, h / 2, h / 2 - 0.00002, 10)])
    c = finish("Port", bm)
    c.rotation_euler = (math.radians(90), 0, 0)
    c.location = (MS_X + cx, front_y - 0.00003, PORT_Z)
    c.data.materials.append(DARK)
    if w < 0.01:   # the connector tongue inside a USB-C port
        t = box("Tongue", (w - 0.0026, 0.0001, 0.0007), (MS_X + cx, front_y - 0.00008, PORT_Z))
        t.data.materials.append(TONGUE)

LED, lb = principled("LED", **{"Base Color": (0, 0, 0, 1), "Emission Color": (1.0, 0.98, 0.95, 1),
                              "Emission Strength": 9.0})
bm = bmesh.new()
bmesh.ops.create_circle(bm, cap_ends=True, segments=24, radius=0.0006)
led = finish("PowerLED", bm)
led.rotation_euler = (math.radians(90), 0, 0)
led.location = (MS_X - side * 0.0760, front_y - 0.00004, PORT_Z)
led.data.materials.append(LED)

# ----------------------------------------------------------------- lights
# Key: big soft source above, front-left.
area("Key", (-1.15, -1.75, 1.75), (-0.05, 0, 0.12), (1.5, 1.0), 62)
# Fill: low, front-right, weak, keeps the right side of the metal from dying.
area("Fill", (1.5, -1.6, 0.55), (0, 0, 0.10), (1.0, 0.7), 5, color=(0.92, 0.96, 1.0))
# Rims: tall strips each side of the set, catch the rounded edges.
area("RimL", (-1.25, -0.35, 0.36), (0, -0.02, 0.26), (0.22, 1.1), 6.5)
area("RimR", (1.25, -0.35, 0.36), (0, -0.02, 0.26), (0.22, 1.1), 6.5)
# Top strip: the upper edge of the display and the top of the Mac Studio.
area("Top", (0.0, -0.42, 1.25), (0, -0.02, 0.40), (1.5, 0.16), 7.5)
# Back strip: low and behind, seen only in grazing reflections on top faces.
area("Back", (-0.2, 1.1, 0.42), (-0.2, 0, 0.08), (1.4, 0.25), 0.7)

# A soft glow far behind the camera, up and to the left: it is what the cover
# glass mirrors in its top-left corner, so the screen reads as glass.
SHEEN = bpy.data.materials.new("Sheen")
SHEEN.use_nodes = True
nt = SHEEN.node_tree
nt.nodes.remove(nt.nodes["Principled BSDF"])
em = nt.nodes.new("ShaderNodeEmission")
tc = nt.nodes.new("ShaderNodeTexCoord")
gr = nt.nodes.new("ShaderNodeTexGradient")
gr.gradient_type = "SPHERICAL"
mp2 = nt.nodes.new("ShaderNodeMapping")
mp2.inputs["Location"].default_value = (-1.0, -1.0, 0)
mp2.inputs["Scale"].default_value = (2.0, 2.0, 1.0)
pw = nt.nodes.new("ShaderNodeMath")
pw.operation = "POWER"
pw.inputs[1].default_value = 2.0
nt.links.new(tc.outputs["Generated"], mp2.inputs["Vector"])
nt.links.new(mp2.outputs["Vector"], gr.inputs["Vector"])
nt.links.new(gr.outputs["Fac"], pw.inputs[0])
nt.links.new(pw.outputs[0], em.inputs["Strength"])
nt.links.new(em.outputs[0], nt.nodes["Material Output"].inputs["Surface"])
bm = bmesh.new()
bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=0.5)
sheen = finish("SheenCard", bm)
sheen.scale = (2.6, 2.6, 1)
sheen.location = (-1.0, -3.6, 0.95)
sheen.rotation_euler = (math.radians(90), 0, 0)
sheen.data.materials.append(SHEEN)
sheen.visible_camera = False
SHEEN_GAIN = 1.1
pw2 = nt.nodes.new("ShaderNodeMath")
pw2.operation = "MULTIPLY"
pw2.inputs[1].default_value = SHEEN_GAIN
nt.links.new(pw.outputs[0], pw2.inputs[0])
nt.links.new(pw2.outputs[0], em.inputs["Strength"])

world = bpy.data.worlds.new("Black")
world.use_nodes = True
world.node_tree.nodes["Background"].inputs["Color"].default_value = (0, 0, 0, 1)
world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0
scene.world = world

# ----------------------------------------------------------------- camera
cam_d = bpy.data.cameras.new("Camera")
cam = bpy.data.objects.new("Camera", cam_d)
scene.collection.objects.link(cam)
scene.camera = cam
cam_d.sensor_width = 36
cam_d.lens = 90
ASPECT = 1.5
FRAME_W = 1.10                       # metres across the frame at the display
dist = FRAME_W * cam_d.lens / cam_d.sensor_width
CAM_Z = 0.285
cam.location = (0, HEAD_Y - HEAD_D - dist, CAM_Z)
cam.rotation_euler = (math.radians(90), 0, 0)      # level: verticals stay vertical
frame_centre_z = 0.222                # what sits in the middle of the picture
cam_d.shift_y = (frame_centre_z - CAM_Z) / FRAME_W
cam_d.dof.use_dof = True
cam_d.dof.focus_distance = dist
cam_d.dof.aperture_fstop = 11
cam_d.clip_start = 0.1
cam_d.clip_end = 50

# ----------------------------------------------------------------- render
scene.render.engine = "CYCLES"
prefs = bpy.context.preferences.addons["cycles"].preferences
device = "CPU"
try:
    prefs.compute_device_type = "METAL"
    prefs.get_devices()
    for d in prefs.devices:
        d.use = d.type == "METAL"
    if any(d.use for d in prefs.devices):
        device = "GPU"
except Exception as e:  # no Metal: CPU
    print("Metal not available:", e)
scene.cycles.device = device
print("RENDER DEVICE:", device, [d.name for d in prefs.devices if d.use])

scale = 0.5 if args.preview else 1.0
scene.render.resolution_x = int(args.width * scale)
scene.render.resolution_y = int(args.width / ASPECT * scale)
scene.render.resolution_percentage = 100
scene.cycles.samples = 96 if args.preview else args.samples
scene.cycles.use_adaptive_sampling = True
scene.cycles.adaptive_threshold = 0.005
scene.cycles.use_denoising = not args.no_denoise
scene.cycles.denoiser = "OPENIMAGEDENOISE"
scene.cycles.denoising_input_passes = "RGB_ALBEDO_NORMAL"
scene.cycles.max_bounces = 8
scene.cycles.glossy_bounces = 6
scene.cycles.sample_clamp_indirect = 6.0
scene.cycles.caustics_reflective = False
scene.cycles.caustics_refractive = False
scene.cycles.filter_width = 1.2
scene.cycles.pixel_filter_type = "BLACKMAN_HARRIS"
scene.view_settings.view_transform = "AgX"
scene.view_settings.look = "AgX - Medium High Contrast"
scene.view_settings.exposure = 0.0
scene.render.dither_intensity = 0.0
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGB"
scene.render.image_settings.color_depth = "16"
scene.render.image_settings.compression = 60
scene.render.filepath = args.out

if args.geometry:
    from bpy_extras.object_utils import world_to_camera_view
    bpy.context.view_layer.update()
    fw, fh = args.final_width, round(args.final_width / ASPECT)
    gy = glass.location.y

    def px(x, z):
        v = world_to_camera_view(scene, cam, Vector((x, gy, z)))
        return [round(v.x * fw, 2), round((1 - v.y) * fh, 2)]

    l, r_, t, b = -PANEL_W / 2, PANEL_W / 2, head_z + PANEL_H / 2, head_z - PANEL_H / 2
    corners = [px(l, t), px(r_, t), px(r_, b), px(l, b)]      # TL, TR, BR, BL
    xs, ys = [c[0] for c in corners], [c[1] for c in corners]
    skew = max(abs(corners[0][0] - corners[3][0]), abs(corners[1][0] - corners[2][0]),
               abs(corners[0][1] - corners[1][1]), abs(corners[3][1] - corners[2][1]))
    sx, sy = min(xs), min(ys)
    sw, sh = max(xs) - sx, max(ys) - sy
    geo = {"image": [fw, fh],
           "screen": {"x": round(sx, 2), "y": round(sy, 2), "w": round(sw, 2), "h": round(sh, 2)},
           "corners": corners}
    side_car = args.screen + ".json"
    if os.path.exists(side_car):
        m = json.load(open(side_car))
        (W5, H5), (wx, wy, ww, wh) = m["screen"], m["window"]
        geo["window"] = {"x": round(sx + wx / W5 * sw, 2), "y": round(sy + wy / H5 * sh, 2),
                         "w": round(ww / W5 * sw, 2), "h": round(wh / H5 * sh, 2)}
    with open(args.geometry, "w") as f:
        json.dump(geo, f, indent=2)
        f.write("\n")
    print("GEOMETRY", json.dumps(geo), "max skew px:", round(skew, 3))
    if args.geometry_only:
        sys.exit(0)
bpy.ops.render.render(write_still=True)
print("WROTE", args.out)
