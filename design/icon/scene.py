import os, sys, math, bpy
sys.dont_write_bytecode = True
SKILL = os.environ["MAQUETTE_SKILL"]  # the folder of the icon tool
sys.path.insert(0, os.path.join(SKILL, "scripts"))
from iconlib import *
from mathutils import Vector, Matrix

OUT, RES, SAMPLES = args()
O = opts(ex=0.05, ey=0.14, hw=0.24, hl=0.32, hdri_rot=90, eye=1.5, sink=2.2, R=3.15, fill=300, world=0.9, slant=38, rim=0, exposure=0.7)
setup()

TILT, _ = VIEW["object"]
THICK = 2.4
body = slab("body", superellipse(8.24, 8.24, 2.0), TOP - THICK, TOP, 0.25, 16)   # round dish
R = O["R"]; zc = TOP + R - O["sink"]
bpy.ops.mesh.primitive_uv_sphere_add(segments=96, ring_count=48, radius=R + 0.1, location=(0, 0, zc))
cut(body, bpy.context.active_object); soften(body, 0.08)
body.data.materials.append(metal("anod", (0.05, 0.05, 0.055, 1), rough=0.42, wear=0.05))

# polished lip: the ring
bpy.ops.mesh.primitive_torus_add(major_radius=3.62, minor_radius=0.09, major_segments=128, minor_segments=16,
                                 location=(0, 0, TOP + 0.0))
smooth(bpy.context.active_object).data.materials.append(metal("chrome", (0.92, 0.92, 0.93, 1), rough=0.08))

# porcelain ball
bpy.ops.mesh.primitive_uv_sphere_add(segments=128, ring_count=64, radius=R, location=(0, 0, zc))
ball = smooth(bpy.context.active_object)
ball.data.materials.append(plastic("glaze", (0.97, 0.965, 0.95, 1), finish="gloss", sss=0.25))

# eyes: slanted capsules, inlaid flush in the glaze
ENAMEL = plastic("enamel", (0.004, 0.004, 0.005, 1), rough=(0.7, 0.8), coat=0.0, sss=0.0)
ENAMEL.node_tree.nodes["Principled BSDF"].inputs["Specular IOR Level"].default_value = 0.02
e = O["eye"]; ang = math.radians(O["slant"])
for dx, dy in ((O["ex"], O["ey"]), (O["ex"] + 0.44, O["ey"] + 0.16)):
    n = Vector((dx, dy, math.sqrt(1 - dx * dx - dy * dy)))
    d = Vector((-math.sin(ang), math.cos(ang), 0)); t = (d - n * d.dot(n)).normalized(); x = t.cross(n)
    M = Matrix.Translation(Vector((0, 0, zc)) + n * R) @ Matrix((x, t, n)).transposed().to_4x4()
    def prism(name, z0, z1):
        bpy.ops.mesh.primitive_cylinder_add(vertices=64, radius=1, depth=z1 - z0, location=(0, 0, (z0 + z1) / 2))
        o = bpy.context.active_object; o.name = name
        for v in o.data.vertices:   # stretch the circle into a stadium: straight middle, round ends
            hw = O["hw"] * e; hl = O["hl"] * e
            c, sn = math.cos(math.pi / 64), math.sin(math.pi / 64)   # half-step turn: no vertex on y=0
            v.co.x, v.co.y = v.co.x * c - v.co.y * sn, v.co.x * sn + v.co.y * c
            v.co.x *= hw; v.co.y = v.co.y * hw + (hl if v.co.y > 0 else -hl)
            if v.co.z < 0: v.co.z = (z1 - z0) / 2 * -1 + math.sqrt(R * R - v.co.x ** 2 - v.co.y ** 2) - R   # floor follows the sphere
        o.data.update(); o.matrix_world = M @ o.matrix_world; return o
    cut(ball, prism("eyecut", -0.05, 0.6))
    bpy.ops.mesh.primitive_uv_sphere_add(segments=128, ring_count=64, radius=R - 0.012, location=(0, 0, zc))
    en = smooth(bpy.context.active_object)
    m = en.modifiers.new("i", "BOOLEAN"); m.operation = "INTERSECT"; m.solver = "EXACT"
    pr = prism("eyefill", -0.3, 0.6); m.object = pr; pr.hide_render = True; pr.display_type = "WIRE"
    en.data.materials.append(ENAMEL)
soften(ball, 0.025, 4)

cam = camera(tilt=TILT)
studio(cam, fill=O["fill"], world=O["world"], rim=O["rim"])
w = bpy.context.scene.world.node_tree; N = w.nodes   # turn the HDRI so its bright horizon leaves the ball's lower face
mp = N.new("ShaderNodeMapping"); tc = N.new("ShaderNodeTexCoord"); env = [n for n in N if n.type == "TEX_ENVIRONMENT"][0]
mp.inputs["Rotation"].default_value = (0, 0, math.radians(O["hdri_rot"]))
w.links.new(tc.outputs["Generated"], mp.inputs["Vector"]); w.links.new(mp.outputs["Vector"], env.inputs["Vector"])
fit(cam, body, stretch=False)
render(OUT, RES, SAMPLES, exposure=O["exposure"])
