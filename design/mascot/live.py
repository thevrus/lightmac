"""The live mascot's pictures: a fur ball without a face, then the same ball with its face at every step of a blink
and of a smile. Same hairs every time, so a patch cut round an eye (design/mascot/atlas.py) sits in the fur unseen.

    blender -b --factory-startup --python-exit-code 1 -P design/mascot/live.py -- <out folder> [pixels] [samples] [steps]

Writes ball.png and face-0.png ... (step 0: eyes open, quiet smile; last: eyes shut, widest smile).
steps: which to render, "ball,0,7"; default all. "icon" writes the app icon's fur, icon.png: the same ball close up,
parted for the face, without it. icon.py draws the face and makes every icon from it.
"""
import math
import sys

import bpy
import numpy as np
from mathutils import Vector

args = sys.argv[sys.argv.index("--") + 1:]
out = args[0]
pixels = int(args[1]) if len(args) > 1 else 1536
samples = int(args[2]) if len(args) > 2 else 160
STEPS, ICON = 8, 8  # the icon's face is one more step: eyes open and a big smile, which still curves at 16 px
steps = args[3].split(",") if len(args) > 3 else ["ball", *map(str, range(STEPS))]

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene

# The app draws in a 100-part box where the body's radius is 38; the body spans 460 of the picture's 768 parts.
VIEW = 2.17 * 768 / 460
B = VIEW / 768 * 460 / 76  # one box part
HAIRS, LENGTH, WIDTH, SKIN = 250_000, 0.148, 0.0025, 0.961
ROOTS, EXPOSURE = 0.27, 0.27
if steps == ["icon"]:  # so close, the same hairs look like grey wire: more and finer ones, lighter at the root
    HAIRS, WIDTH, ROOTS, EXPOSURE = 900_000, 0.0014, 0.5, 0.62
elif steps == ["wink"]:  # wink.py imports this file and draws its own face
    HAIRS, WIDTH, ROOTS, EXPOSURE, LENGTH, SKIN = 420_000, 0.0021, 0.42, 0.3, 0.165, 0.95

EYE_X, EYE_Z, EYE_R, EYE_HALF = 9 * B, 9 * B, 3.6 * B, 7.4 * B
MOUTH_Z, MOUTH_R = -5.2 * B, 0.95 * B


def lid(step):
    """How open the eyes are: 1 open, down to a thin line."""
    return 1 if step == ICON else 1 - 0.9 * step / (STEPS - 1)


def smile(step):
    """MascotGeometry.smile: half the width and how far the control point hangs, in box parts."""
    if step == ICON:
        return 8.6, 9
    cheer = 0.3 + 0.32 * step / (STEPS - 1)
    return 6.4 + 1.4 * cheer, max(3, min(6.2, 10.2 * cheer))


def principled(name, **inputs):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    p = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    for key, value in inputs.items():
        p.inputs[key.replace("_", " ")].default_value = value
    return m


def on_ball(x, z, r=1.0):
    return Vector((x, -math.sqrt(max(r * r - x * x - z * z, 0)), z))


# ------------------------------------------------------------------ the ball under the fur
bpy.ops.mesh.primitive_uv_sphere_add(segments=192, ring_count=96, radius=SKIN)
bpy.ops.object.shade_smooth()
bpy.context.object.data.materials.append(principled("skin", Base_Color=(0.4, 0.4, 0.41, 1), Roughness=1))

rng = np.random.default_rng(3)
i = np.arange(HAIRS)
z = np.clip(1 - 2 * (i + 0.5) / HAIRS + rng.normal(0, 0.6 / HAIRS**0.5, HAIRS), -1, 1)
a = i * math.pi * (3 - 5**0.5) + rng.normal(0, 1.2 / HAIRS**0.5, HAIRS)
q = np.sqrt(1 - z * z)
ROOT = np.stack([q * np.cos(a), q * np.sin(a), z], 1)


def waves(p, frequency, seed):
    """Smooth random directions over the ball, of mixed sizes: even ones line up into rows of dimples."""
    r = np.random.default_rng(seed)
    total = np.zeros((len(p), 3))
    for _ in range(40):
        k = r.normal(size=3)
        k *= frequency * r.uniform(0.4, 1.7) / np.linalg.norm(k)
        total += np.outer(np.sin(p @ k + r.uniform(0, 6.28)), r.normal(size=3))
    return total / 40**0.5


# Broad sweeps; the small tufts come and go over the ball. Strong even ones read as a golf ball at the app's size.
LEAN = (np.array([0, 0, -0.5]) + 0.22 * waves(ROOT, 3, 10) + 0.24 * waves(ROOT, 11, 11)
        + 0.18 * np.clip(0.5 + 0.55 * waves(ROOT, 4.5, 21)[:, :1], 0, 1) * waves(ROOT, 30, 22)
        + rng.normal(0, 0.24, (HAIRS, 3)))
GROW = LENGTH * (0.6 + 0.55 * rng.random(HAIRS))

hair = bpy.data.materials.new("hair")
hair.use_nodes = True
tree = hair.node_tree
tree.nodes.clear()
bsdf = tree.nodes.new("ShaderNodeBsdfHairPrincipled")
bsdf.parametrization = "COLOR"
bsdf.inputs["Roughness"].default_value = 0.38
bsdf.inputs["Radial Roughness"].default_value = 0.5
bsdf.inputs["Random Roughness"].default_value = 0.3
ramp = tree.nodes.new("ShaderNodeValToRGB")
low, high = ramp.color_ramp.elements  # dark roots keep the strands apart
low.position, low.color = 0.12, (ROOTS, ROOTS, ROOTS + 0.01, 1)
high.position, high.color = 0.8, (0.94, 0.937, 0.935, 1)
tree.links.new(tree.nodes.new("ShaderNodeHairInfo").outputs["Intercept"], ramp.inputs[0])
tree.links.new(ramp.outputs[0], bsdf.inputs["Color"])
tree.links.new(bsdf.outputs[0], tree.nodes.new("ShaderNodeOutputMaterial").inputs[0])



def glass(name):
    """Black glass, painted by the way it faces: a mirror would show the studio lamps as square windows. Black in
    the middle, a soft sheen from the upper left, a grey rim where the dome turns away."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    rim = t.nodes.new("ShaderNodeLayerWeight")
    rim.inputs["Blend"].default_value = 0.5
    edge = t.nodes.new("ShaderNodeValToRGB")
    edge.color_ramp.elements[0].position, edge.color_ramp.elements[0].color = 0.45, (0.002, 0.002, 0.0025, 1)
    edge.color_ramp.elements[1].position, edge.color_ramp.elements[1].color = 0.93, (0.075, 0.075, 0.08, 1)
    facing = t.nodes.new("ShaderNodeVectorMath")
    facing.operation = "DOT_PRODUCT"
    facing.inputs[1].default_value = Vector((-0.62, -0.62, 0.48)).normalized()
    sheen = t.nodes.new("ShaderNodeValToRGB")
    sheen.color_ramp.elements[0].position, sheen.color_ramp.elements[0].color = 0.45, (0, 0, 0, 1)
    sheen.color_ramp.elements[1].position, sheen.color_ramp.elements[1].color = 1.0, (0.022, 0.022, 0.024, 1)
    both = t.nodes.new("ShaderNodeMixRGB")
    both.blend_type, both.inputs[0].default_value = "ADD", 1
    light = t.nodes.new("ShaderNodeEmission")
    t.links.new(rim.outputs["Facing"], edge.inputs[0])
    t.links.new(t.nodes.new("ShaderNodeNewGeometry").outputs["Normal"], facing.inputs[0])
    t.links.new(facing.outputs["Value"], sheen.inputs[0])
    t.links.new(edge.outputs[0], both.inputs[1])
    t.links.new(sheen.outputs[0], both.inputs[2])
    t.links.new(both.outputs[0], light.inputs[0])
    t.links.new(light.outputs[0], t.nodes.new("ShaderNodeOutputMaterial").inputs[0])
    return m


eye = glass("eye")
thread = principled("mouth", Base_Color=(0.012, 0.011, 0.012, 1), Roughness=0.42, Specular_IOR_Level=0.4)
shine = principled("shine", Base_Color=(0, 0, 0, 1), Emission_Color=(1, 1, 1, 1), Emission_Strength=1.3)
drawn = []


def ball(at, r, material, scale=(1, 1, 1)):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=48, radius=r, location=at)
    bpy.ops.object.shade_smooth()
    o = bpy.context.object
    o.scale = scale
    o.data.materials.append(material)
    drawn.append(o)


def tube(path, r, material):
    curve = bpy.data.curves.new("tube", "CURVE")
    curve.dimensions, curve.bevel_depth, curve.bevel_resolution = "3D", r, 24
    spline = curve.splines.new("POLY")
    spline.points.add(len(path) - 1)
    for point, at in zip(spline.points, path):
        point.co = (*at, 1)
    curve.materials.append(material)
    o = bpy.data.objects.new("tube", curve)
    scene.collection.objects.link(o)
    drawn.append(o)
    ball(path[0], r, material)
    ball(path[-1], r, material)


def comb(keep, lean, clear):
    """The hairs in `keep`, as points from root to tip: each leans its way, and is shorter near what is drawn."""
    root, lean, clear = ROOT[keep], lean[keep], clear[keep]
    lean = lean - root * (lean * root).sum(1)[:, None]
    s = np.linspace(0, 1, 7)
    length = GROW[keep] * (0.42 + 0.58 * np.clip(clear / 0.09, 0, 1))
    return root[:, None] * (SKIN - 0.005) + length[:, None, None] * (
        root[:, None] * (s - 0.3 * s * s)[None, :, None] + lean[:, None] * (s**1.6)[None, :, None])


def plant(strand):
    n, points = strand.shape[:2]
    fur = bpy.data.hair_curves.new("fur")
    fur.add_curves([points] * n)
    fur.attributes["position"].data.foreach_set("vector", strand.astype("f").ravel())
    radius = fur.attributes.get("radius") or fur.attributes.new("radius", "FLOAT", "POINT")
    radius.data.foreach_set("value", np.tile(WIDTH * (1 - 0.8 * np.linspace(0, 1, points)**1.5), n).astype("f"))
    fur.materials.append(hair)
    o = bpy.data.objects.new("fur", fur)
    scene.collection.objects.link(o)
    drawn.append(o)


def grow(step):
    """The fur, parted round the face of this step; with no step, whole."""
    keep = np.ones(HAIRS, bool)
    lean, clear = LEAN.copy(), np.full(HAIRS, 9.0)
    if step is not None:
        x, z, front = ROOT[:, 0], ROOT[:, 2], ROOT[:, 1] < 0
        half, r, cz = eye_shape(step)
        ex, ez = np.sign(x) * EYE_X, cz + np.clip(z - cz, -(half - r), half - r)
        to_eye = np.stack([x - ex, z - ez], 1)
        mouth = mouth_line(step, 41)
        apart = ROOT[:, None, [0, 2]] - mouth[None]
        nearest = np.linalg.norm(apart, axis=2).argmin(1)
        to_mouth = apart[np.arange(HAIRS), nearest]
        d_eye = np.linalg.norm(to_eye, axis=1) - r
        # Hair hangs down: it is parted further above the smile, or it would cover it.
        d_mouth = np.linalg.norm(to_mouth, axis=1) - MOUTH_R - 0.02 * (to_mouth[:, 1] > 0)
        clear = np.where(front, np.minimum(d_eye, d_mouth), 9.0)
        away = np.where((d_eye < d_mouth)[:, None], to_eye, to_mouth)
        away /= np.linalg.norm(away, axis=1)[:, None] + 1e-9
        # Brushed a little aside, not shaved: some strands still fall over the edge.
        push = np.where(front, np.exp(-np.maximum(clear, 0) / 0.075), 0)[:, None]
        lean = lean * (1 - push) + push * 0.36 * np.stack([away[:, 0], 0 * x, away[:, 1]], 1)
        keep = clear > -0.004
    strand = comb(keep, lean, clear)
    if step is not None:  # no strand passes in front of an eye: a few did, like a comb over its edge
        half, r, cz = eye_shape(step)
        shut = step == STEPS - 1
        dz = strand[..., 2] - cz
        dz -= np.clip(dz, -(half - r), half - r)
        off = abs(strand[..., 0]) - EYE_X
        off -= np.clip(off, -(EYE_R - r), EYE_R - r)
        edge = r * r - off * off - dz * dz  # above 0 inside the eye's outline
        middle = np.sqrt((1.045 if shut else 0.985) ** 2 - EYE_X**2 - strand[..., 2] ** 2 * (abs(strand[..., 2]) < 0.9))
        across = ((edge > 0) & (-strand[..., 1] > middle + np.sqrt(np.maximum(edge, 0)))).any(1)
        strand[across] *= 0.5  # into the ball, not out of the list: each hair's own shade goes by its number
    plant(strand)


def eye_shape(step):
    """Half height, radius and middle. The lid falls from the top: the eye's foot stays near where it was."""
    half = EYE_HALF * lid(step)
    return half, min(EYE_R, half), EYE_Z - 0.84 * (EYE_HALF - half)


def mouth_line(step, n):
    half, hang = smile(step)
    t = np.linspace(-1, 1, n)
    return np.stack([half * B * t, MOUTH_Z - hang / 2 * B * (1 - t * t)], 1)


def face(step):
    half, r, cz = eye_shape(step)
    for side in (-1, 1):
        cx = side * EYE_X
        run = half - r
        if step == STEPS - 1 or run < 1e-4:  # shut: a dark line, not a bead
            tube([on_ball(cx + v, cz, 1.045) for v in np.linspace(-EYE_R + r, EYE_R - r, 24)], r, eye)
            continue
        tube([on_ball(cx, cz + v, 0.985) for v in np.linspace(-run, run, 24)], r, eye)
        if lid(step) > 0.5:  # one point of light, the same in both eyes
            left, up = 0.3 * r, run + 0.12 * r
            depth = math.sqrt(r * r - left * left)
            ball(on_ball(cx, cz + up, 0.985) + Vector((-left, -depth * 0.985, 0)), 0.235 * r, shine, (1, 0.4, 1.3))
    tube([on_ball(x, z, 1.055) for x, z in mouth_line(step, 48)], MOUTH_R, thread)


# ------------------------------------------------------------------ light: one strong key from the upper left
def lamp(at, size, energy, color=(1, 1, 1)):
    light = bpy.data.lights.new("lamp", "AREA")
    light.shape, light.size, light.energy, light.color = "DISK", size, energy, color
    o = bpy.data.objects.new("lamp", light)
    o.location = at
    o.rotation_euler = (-Vector(at)).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(o)


lamp((-3.4, -2.7, 3.4), 1.8, 305, (1, 0.99, 0.975))
lamp((3.2, -4.2, -0.6), 4.5, 185, (0.96, 0.975, 1))
lamp((3.4, 1.6, 1.6), 1.6, 22)
lamp((-3.4, 1.8, 0.2), 1.6, 22)
world = bpy.data.worlds.new("world")
scene.world = world
world.use_nodes = True
sky = next(node for node in world.node_tree.nodes if node.type == "BACKGROUND")
sky.inputs[0].default_value = (0.95, 0.97, 1, 1)
sky.inputs[1].default_value = 0.36

camera = bpy.data.cameras.new("camera")
camera.type, camera.ortho_scale = "ORTHO", VIEW
eye_point = bpy.data.objects.new("camera", camera)
eye_point.location, eye_point.rotation_euler = (0, -6, 0), (math.pi / 2, 0, 0)
scene.collection.objects.link(eye_point)
scene.camera = eye_point

scene.render.engine = "CYCLES"
c = scene.cycles
c.samples, c.use_denoising, c.denoising_input_passes = samples, True, "RGB_ALBEDO_NORMAL"
c.use_adaptive_sampling, c.adaptive_threshold = True, 0.02
c.max_bounces, c.transmission_bounces, c.glossy_bounces, c.diffuse_bounces = 14, 12, 10, 4
scene.cycles_curves.shape = "RIBBONS"
prefs = bpy.context.preferences.addons["cycles"].preferences
prefs.compute_device_type = "METAL"
prefs.refresh_devices()
for device in prefs.devices:
    device.use = device.type == "METAL"
c.device = "GPU"
scene.render.film_transparent = True
scene.render.image_settings.color_mode = "RGBA"
scene.view_settings.view_transform = "Standard"
scene.view_settings.exposure = EXPOSURE
scene.render.resolution_x = scene.render.resolution_y = pixels

if __name__ == "__main__":
    for name in steps:
        for o in drawn:
            bpy.data.objects.remove(o, do_unlink=True)
        drawn.clear()
        step = {"ball": None, "icon": ICON}[name] if name in ("ball", "icon") else int(name)
        grow(step)
        if step is not None and step != ICON:
            face(step)
        # The icon's square lies inside the ball, so fur reaches every corner. icon.py uses the same numbers.
        camera.ortho_scale, eye_point.location.z = (1.36, 0.04) if step == ICON else (VIEW, 0)
        scene.render.filepath = f"{out}/{name if step in (None, ICON) else f'face-{step}'}.png"
        bpy.ops.render.render(write_still=True)
