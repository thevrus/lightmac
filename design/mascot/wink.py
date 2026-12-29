"""The mascot winking, close up, for the icons a person can pick in Settings (design/mascot/alternates.sh).

    blender -b --factory-startup --python-exit-code 1 -P design/mascot/wink.py -- <out folder> <pixels> <samples>

Writes wink.png on a clear background. The ball, hair, glass, lamps and camera are live.py's own, set up by importing it
with the "wink" numbers it holds. Only the face and the parting are new.
"""
import os
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.argv.append("wink")
from live import *

t = np.linspace(-1, 1, 33)
SIZE, EYES, LOW = 1.16, 0.3, 0.22  # how big the face is, how far apart its eyes, how high they sit
EYE, WINK, MOUTH = EYE_R * 1.22 * SIZE, 0.036 * SIZE, 0.034 * SIZE
eye_line = np.stack([np.full(33, -EYES), LOW + t * (EYE_HALF * 0.88 * SIZE - EYE)], 1)
wink_line = np.stack([EYES + 0.165 * SIZE * t, LOW - 0.05 + 0.125 * SIZE * (1 - t * t)], 1)
smile_line = np.stack([0.18 * SIZE * t, -0.15 - 0.085 * SIZE * (1 - t * t) + 0.028 * t], 1)
FACE = [(eye_line, EYE), (wink_line, WINK), (smile_line, MOUTH)]

bpy.context.object.data.materials[0].node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.72, 0.72, 0.73, 1)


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


def nearest(p):
    """How far each point (x, z) is from the drawn face, and the way there."""
    best, way = np.full(len(p), 9.0), np.zeros((len(p), 2))
    for line, r in FACE:
        for q in line:
            apart = p - q
            d = np.linalg.norm(apart, axis=1) - r
            closer = d < best
            best[closer], way[closer] = d[closer], apart[closer]
    return best, way


clear, away = nearest(ROOT[:, [0, 2]])
clear[ROOT[:, 1] >= 0] = 9
away /= np.linalg.norm(away, axis=1)[:, None] + 1e-9
push = np.exp(-np.maximum(clear, 0) / 0.07)[:, None]  # brushed aside round the face
lean = LEAN * (1 - push) + push * 0.36 * np.stack([away[:, 0], 0 * away[:, 0], away[:, 1]], 1)
keep = clear > -0.004
strand = comb(keep, lean, clear)
# No strand passes in front of the face.
by = np.where(clear[keep] < 0.2)[0]
inside = (nearest(strand[by].reshape(-1, 3)[:, [0, 2]])[0] < -0.003).reshape(len(by), -1).any(1)
strand[by[inside]] *= 0.5

plant(strand)

ink = principled("ink", Base_Color=(0.003, 0.003, 0.0035, 1), Roughness=0.6, Specular_IOR_Level=0.12)
# So close, the lamps' reflections smear over the eye: it is painted, with one round point of light laid on it.
shine = principled("shine", Base_Color=(0, 0, 0, 1), Emission_Color=(1, 1, 1, 1), Emission_Strength=1)
tube([on_ball(x, z, 0.965) for x, z in eye_line], EYE, glass("glass"))
ball(on_ball(*eye_line[-1], 0.965) + Vector((-0.3 * EYE, -0.93 * EYE, 0.02 * EYE)), 0.25 * EYE, shine, (1, 0.3, 1.15))
tube([on_ball(x, z, 1.015) for x, z in wink_line], WINK, ink)
tube([on_ball(x, z, 1.015) for x, z in smile_line], MOUTH, ink)

lamp((-1.2, -4.5, -0.4), 2.5, 30, reflected=False)
camera.ortho_scale, eye_point.location.z = 1.98, 0.27
scene.render.filepath = f"{out}/wink.png"
bpy.ops.render.render(write_still=True)
