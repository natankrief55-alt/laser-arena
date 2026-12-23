import bpy, math, sys
from mathutils import Vector, Euler
out = sys.argv[sys.argv.index('--')+1] if '--' in sys.argv else sys.argv[1]
frame = int(sys.argv[-1]) if len(sys.argv) > 2 else 0
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
def mat(name, col, metal=0.0, rough=0.4, emit=None, estr=0.0, alpha=1.0):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = col
    b.inputs['Metallic'].default_value = metal
    b.inputs['Roughness'].default_value = rough
    if emit:
        b.inputs['Emission Color'].default_value = emit
        b.inputs['Emission Strength'].default_value = estr
    if alpha < 1:
        b.inputs['Alpha'].default_value = alpha
        try: m.surface_render_method = 'BLENDED'
        except Exception: pass
    return m
body_m = mat('body', (0.55, 0.58, 0.62, 1), 0.6, 0.3)
dark_m = mat('dark', (0.03, 0.035, 0.04, 1), 0.3, 0.45)
glow_m = mat('glow', (0.1, 1, 0.8, 1), 0, 0.3, (0.2, 1, 0.85, 1), 2.5)
eye_m = mat('eye', (1, 0.05, 0.05, 1), 0, 0.2, (1, 0.05, 0.03, 1), 12)
rotor_m = mat('rotor', (0.05, 0.05, 0.06, 1), 0.2, 0.4, alpha=0.35)
def add(o, m):
    o.data.materials.append(m); return o
# body
bpy.ops.mesh.primitive_uv_sphere_add(radius=1, segments=32, ring_count=16); b = bpy.context.object
b.scale = (1.0, 0.75, 0.42); add(b, body_m)
bpy.ops.object.shade_smooth()
bpy.ops.mesh.primitive_cylinder_add(radius=0.95, depth=0.12, vertices=48); r = bpy.context.object; r.location=(0,0,-0.05); add(r, dark_m)
# glowing belt
bpy.ops.mesh.primitive_torus_add(major_radius=0.98, minor_radius=0.035, major_segments=64); t = bpy.context.object; t.location=(0,0,0.02); add(t, glow_m)
# eye (camera) at front (-Y faces camera)
bpy.ops.mesh.primitive_cylinder_add(radius=0.32, depth=0.25, vertices=32); e = bpy.context.object
e.rotation_euler=(math.radians(90),0,0); e.location=(0,-0.7,-0.05); add(e, dark_m)
bpy.ops.mesh.primitive_uv_sphere_add(radius=0.2); ey = bpy.context.object; ey.location=(0,-0.82,-0.05); add(ey, eye_m)
bpy.ops.mesh.primitive_torus_add(major_radius=0.28, minor_radius=0.03); er = bpy.context.object
er.rotation_euler=(math.radians(90),0,0); er.location=(0,-0.84,-0.05); add(er, glow_m)
# arms + rotors
for i, ang in enumerate([45, 135, 225, 315]):
    a = math.radians(ang); d = 1.75
    x, y = math.cos(a)*d, math.sin(a)*d
    bpy.ops.mesh.primitive_cube_add(size=1); arm = bpy.context.object
    arm.scale=(d, 0.16, 0.1); arm.location=(x/2, y/2, 0.05); arm.rotation_euler=(0,0,a); add(arm, dark_m)
    bpy.ops.mesh.primitive_cylinder_add(radius=0.2, depth=0.3, vertices=24); mo = bpy.context.object; mo.location=(x,y,0.12); add(mo, body_m)
    # rotor ring guard
    bpy.ops.mesh.primitive_torus_add(major_radius=0.95, minor_radius=0.06, major_segments=48); g = bpy.context.object; g.location=(x,y,0.12); add(g, dark_m)
    bpy.ops.mesh.primitive_torus_add(major_radius=0.95, minor_radius=0.018, major_segments=48); g2 = bpy.context.object; g2.location=(x,y,0.2); add(g2, glow_m)
    # blurred rotor disc
    bpy.ops.mesh.primitive_cylinder_add(radius=0.88, depth=0.01, vertices=48); rd = bpy.context.object; rd.location=(x,y,0.28); add(rd, rotor_m)
    # two blades (rotation per frame)
    for k in range(2):
        bpy.ops.mesh.primitive_cube_add(size=1); bl = bpy.context.object
        bl.scale=(1.7, 0.1, 0.02); bl.location=(x,y,0.3); bl.rotation_euler=(0,0,math.radians(k*90 + frame*37 + i*20)); add(bl, dark_m)
# legs
for sx in (-0.5, 0.5):
    bpy.ops.mesh.primitive_cylinder_add(radius=0.05, depth=0.5); l = bpy.context.object; l.location=(sx,0,-0.55); add(l, dark_m)
    bpy.ops.mesh.primitive_cylinder_add(radius=0.05, depth=1.0); f = bpy.context.object; f.rotation_euler=(math.radians(90),0,0); f.location=(sx,0,-0.8); add(f, dark_m)
# camera slightly below, looking at the drone front
cd = bpy.data.cameras.new('c'); cd.lens = 70
cam = bpy.data.objects.new('c', cd); sc.collection.objects.link(cam); sc.camera = cam
cam.location = (0, -14, -1.6)
cam.rotation_euler = ((Vector((0,0,0)) - cam.location).to_track_quat('-Z','Y')).to_euler()
w = bpy.data.worlds.new('w'); w.use_nodes=True; w.node_tree.nodes['Background'].inputs['Strength'].default_value=0.6; sc.world=w
def light(loc, e, s):
    d = bpy.data.lights.new('l','AREA'); d.energy=e; d.size=s
    o = bpy.data.objects.new('l', d); o.location=loc; sc.collection.objects.link(o)
    o.rotation_euler = ((Vector((0,0,0))-Vector(loc)).to_track_quat('-Z','Y')).to_euler()
light((4,-6,8), 1500, 5); light((-6,-4,2), 500, 6); light((0,8,4), 800, 4)
sc.render.engine='CYCLES'; sc.cycles.device='CPU'; sc.cycles.samples=24; sc.cycles.use_denoising=True
sc.render.film_transparent=True; sc.render.resolution_x=760; sc.render.resolution_y=460
sc.view_settings.view_transform='AgX'
sc.render.filepath=out; bpy.ops.render.render(write_still=True)
