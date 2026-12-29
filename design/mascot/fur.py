"""The website's white fur ball, rendered with real hair strands in Blender Cycles.

    blender -b --factory-startup -P design/mascot/fur.py -- <out.png> [pixels] [samples]

The whole ball with no face on a clear background. Its body spans 460 of 768 parts of the picture, the layout
website/src/components/Mascot.astro draws its live face on. The app's mascot and icon come from live.py.
"""
import math
import sys

import bpy
import numpy as np
from mathutils import Vector

args = sys.argv[sys.argv.index("--") + 1:]
out = args[0]
pixels = int(args[1]) if len(args) > 1 else 768
samples = int(args[2]) if len(args) > 2 else 128

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
rng = np.random.default_rng(3)

VIEW = 2.17 * 768 / 460
# The ball is seen small, so its hairs are few, long and thick: fine ones blur into felt.
HAIRS, LENGTH, WIDTH = 120_000, 0.2, 0.0038
SKIN = 0.93  # long hair needs a smaller body to keep the same outline


def principled(name, **inputs):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    p = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    for key, value in inputs.items():
        p.inputs[key.replace("_", " ")].default_value = value
    return m


# ------------------------------------------------------------------ the ball under the fur
bpy.ops.mesh.primitive_uv_sphere_add(segments=192, ring_count=96, radius=SKIN + 0.005)
bpy.ops.object.shade_smooth()
bpy.context.object.data.materials.append(principled("skin", Base_Color=(0.45, 0.44, 0.45, 1), Roughness=1))

# ------------------------------------------------------------------ hair roots
i = np.arange(HAIRS)
z = np.clip(1 - 2 * (i + 0.5) / HAIRS + rng.normal(0, 0.6 / HAIRS**0.5, HAIRS), -1, 1)
a = i * math.pi * (3 - 5**0.5) + rng.normal(0, 1.2 / HAIRS**0.5, HAIRS)
q = np.sqrt(1 - z * z)
root = np.stack([q * np.cos(a), q * np.sin(a), z], 1)


def waves(p, frequency, seed):
    """Smooth random directions over the ball: tufts and partings."""
    r = np.random.default_rng(seed)
    total = np.zeros((len(p), 3))
    for _ in range(40):
        k = r.normal(size=3)
        k *= frequency * r.uniform(0.6, 1.4) / np.linalg.norm(k)
        total += np.outer(np.sin(p @ k + r.uniform(0, 6.28)), r.normal(size=3))
    return total / 40**0.5


lean = (
    np.array([0, 0, -0.62]) + 0.10 * waves(root, 5, 1) + 0.05 * waves(root, 20, 2)
    + 0.26 * waves(root, 26, 4) + rng.normal(0, 0.2, (len(root), 3))
)
lean -= root * (lean * root).sum(1)[:, None]

# ------------------------------------------------------------------ hair strands
n, points = len(root), 6
s = np.linspace(0, 1, points)
length = LENGTH * np.where(rng.random(n) < 0.16, 0.95 + 0.35 * rng.random(n), 0.55 + 0.4 * rng.random(n))  # stray hairs over an undercoat
strand = root[:, None] * SKIN + length[:, None, None] * (
    root[:, None] * (s - 0.25 * s * s)[None, :, None] + lean[:, None] * (s**1.6)[None, :, None])
fur = bpy.data.hair_curves.new("fur")
fur.add_curves([points] * n)
fur.attributes["position"].data.foreach_set("vector", strand.astype("f").ravel())
radius = fur.attributes.get("radius") or fur.attributes.new("radius", "FLOAT", "POINT")
radius.data.foreach_set("value", np.tile(WIDTH * (1 - 0.8 * s**1.5), n).astype("f"))
scene.collection.objects.link(bpy.data.objects.new("fur", fur))

# White hair scatters light until every strand melts into one glow; darker roots keep the strands apart.
hair = bpy.data.materials.new("hair")
hair.use_nodes = True
tree = hair.node_tree
tree.nodes.clear()
bsdf = tree.nodes.new("ShaderNodeBsdfHairPrincipled")
bsdf.parametrization = "COLOR"
bsdf.inputs["Roughness"].default_value = 0.4
bsdf.inputs["Radial Roughness"].default_value = 0.5
bsdf.inputs["Random Roughness"].default_value = 0.3
ramp = tree.nodes.new("ShaderNodeValToRGB")
low, high = ramp.color_ramp.elements
low.position, low.color = 0.1, (0.5, 0.48, 0.453, 1)
high.position, high.color = 0.8, (0.96, 0.95, 0.932, 1)
tree.links.new(tree.nodes.new("ShaderNodeHairInfo").outputs["Intercept"], ramp.inputs[0])
tree.links.new(ramp.outputs[0], bsdf.inputs["Color"])
tree.links.new(bsdf.outputs[0], tree.nodes.new("ShaderNodeOutputMaterial").inputs[0])
fur.materials.append(hair)


# ------------------------------------------------------------------ light: a soft key and a fill; no rims, as on a light page the ball needs its darker edge
def lamp(at, size, energy, color=(1, 1, 1)):
    light = bpy.data.lights.new("lamp", "AREA")
    light.shape, light.size, light.energy, light.color = "DISK", size, energy, color
    o = bpy.data.objects.new("lamp", light)
    o.location = at
    o.rotation_euler = (-Vector(at)).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(o)


lamp((-1.7, -3.6, 3.4), 2.0, 205, (1, 0.985, 0.96))
lamp((3.0, -4.0, 0.2), 3.5, 120, (0.95, 0.97, 1))
world = bpy.data.worlds.new("world")
scene.world = world
world.use_nodes = True
sky = next(node for node in world.node_tree.nodes if node.type == "BACKGROUND")
sky.inputs[0].default_value = (0.93, 0.96, 1, 1)
sky.inputs[1].default_value = 0.55

camera = bpy.data.cameras.new("camera")
camera.type, camera.ortho_scale = "ORTHO", VIEW
eye_point = bpy.data.objects.new("camera", camera)
eye_point.location, eye_point.rotation_euler = (0, -6, 0), (math.pi / 2, 0, 0)
scene.collection.objects.link(eye_point)
scene.camera = eye_point

# ------------------------------------------------------------------ render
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
scene.view_settings.exposure = 0.32
scene.render.resolution_x = scene.render.resolution_y = pixels
scene.render.filepath = out
bpy.ops.render.render(write_still=True)
