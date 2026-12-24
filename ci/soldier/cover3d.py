# Things to hide behind, seen from the player's eye height: scanned concrete and crates (Poly Haven, CC0). blender ... -- <outdir> <samples>
import bpy, math, sys, os, json, random
sys.path.insert(0, os.environ.get('REAL', os.path.dirname(os.path.abspath(__file__))))
from mathutils import Vector as V
OUT, SAMPLES = os.path.abspath(sys.argv[-2]), int(sys.argv[-1]); CW, CH, DIST, EYE, TALL = 720, 560, 6.5, 1.45, 2.16; rad = math.radians; random.seed(4)
os.makedirs(OUT, exist_ok=True)
def mat(name, col, rough, scale, dirt, metal=0., bump=.4, dist=.012):
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; b = nt.nodes['Principled BSDF']; b.inputs['Roughness'].default_value = rough; b.inputs['Metallic'].default_value = metal
    tc = nt.nodes.new('ShaderNodeTexCoord'); n = nt.nodes.new('ShaderNodeTexNoise'); n.inputs['Scale'].default_value = scale; n.inputs['Detail'].default_value = 12; n.inputs['Roughness'].default_value = .68; n2 = nt.nodes.new('ShaderNodeTexNoise'); n2.inputs['Scale'].default_value = 2.2; n2.inputs['Detail'].default_value = 7
    r = nt.nodes.new('ShaderNodeValToRGB'); r.color_ramp.elements[0].position = .33; r.color_ramp.elements[1].position = .68; r.color_ramp.elements[0].color = (*dirt, 1); r.color_ramp.elements[1].color = (*col, 1); mx = nt.nodes.new('ShaderNodeMix'); mx.data_type = 'RGBA'; mx.blend_type = 'OVERLAY'; mx.inputs['Factor'].default_value = .55
    for t in (n, n2): nt.links.new(tc.outputs['Object'], t.inputs['Vector'])
    nt.links.new(n2.outputs[0], r.inputs[0]); nt.links.new(r.outputs[0], mx.inputs[6]); nt.links.new(n.outputs[0], mx.inputs[7]); nt.links.new(mx.outputs[2], b.inputs['Base Color']); bp = nt.nodes.new('ShaderNodeBump'); bp.inputs['Strength'].default_value = bump; bp.inputs['Distance'].default_value = dist; nt.links.new(n.outputs[0], bp.inputs['Height']); nt.links.new(bp.outputs[0], b.inputs['Normal']); return m
def box(s, l, m, r=0, bev=.012): bpy.ops.mesh.primitive_cube_add(size=1, location=l, rotation=(0, 0, r)); o = bpy.context.object; o.scale = s; bpy.ops.object.transform_apply(location=False, rotation=False); o.data.materials.append(m); b = o.modifiers.new('b', 'BEVEL'); b.width = bev; b.segments = 3; return o
def scan(name, at, size, yaw=0):  # a scanned prop stretched to the wanted width, depth, height
    import kit; from mathutils import Matrix as M
    ob = kit.prop(name); pts = [V(c) for o in ob for c in o.bound_box]; lo, hi = (V([f(p[i] for p in pts) for i in range(3)]) for f in (min, max)); d = hi - lo; print('SCAN', name, [round(x, 2) for x in d])
    turn = d.y > d.x; w = V((d.y, d.x, d.z)) if turn else d
    T = M.Translation(V(at)) @ M.Rotation(rad(yaw), 4, 'Z') @ M.Diagonal((size[0] / w.x, size[1] / w.y, size[2] / w.z, 1)) @ M.Rotation(rad(90 if turn else 0), 4, 'Z') @ M.Translation(V((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, -lo.z)))
    for o in ob: o.data.transform(T)
def barrier(): scan('concrete_road_barrier', (0, 0, 0), (1.98, .56, 1.24))
def blocks():
    scan('concrete_road_barrier_02', (-.50, 0, 0), (.99, .62, 1.34), 2); scan('concrete_road_barrier_02', (.51, .02, 0), (.98, .62, 1.32), 178)
def crates():
    for n, x, y, z, w, h, r in (('wooden_military_crate', -.50, 0, 0, 1.02, .59, 2), ('wooden_military_crate', .52, .03, 0, 1.0, .59, -1), ("wooden_military_crate", -.46, .02, .59, 1.0, .57, -3), ('wooden_military_crate', .52, -.02, .59, .92, .57, 4)): scan(n, (x, y, z), (w, .58, h), r)
for name, build in (('barrier', barrier), ('blocks', blocks), ('crates', crates)):
    if os.environ.get("ONLY", name) != name: continue
    bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene; build()
    w = bpy.data.worlds.new('w'); w.use_nodes = True; sc.world = w; w.node_tree.nodes['Background'].inputs[0].default_value = (.55, .58, .62, 1); w.node_tree.nodes['Background'].inputs[1].default_value = .75
    def area(loc, en, size, col): d = bpy.data.lights.new('l', 'AREA'); d.energy, d.size, d.color = en, size, col; o = bpy.data.objects.new('l', d); o.location = loc; o.rotation_euler = (V((0, 0, .6)) - V(loc)).to_track_quat('-Z', 'Y').to_euler(); sc.collection.objects.link(o)
    area((-2.5, 3.5, 4.5), 330, 2, (1, .96, .9)); area((4, 2, 2.2), 80, 3, (.85, .92, 1)); area((1, -3, 4), 200, 2, (.9, .95, 1))
    bpy.ops.mesh.primitive_plane_add(size=14); bpy.context.object.is_shadow_catcher = True
    cd = bpy.data.cameras.new('c'); cam = bpy.data.objects.new('c', cd); sc.collection.objects.link(cam); sc.camera = cam; cam.location = (0, DIST, EYE); cam.rotation_euler = (rad(90), 0, rad(180)); cd.sensor_fit = 'VERTICAL'; cd.sensor_height = 24; cd.lens = 24 * DIST / TALL; cd.shift_y = (.98 - EYE) / TALL
    sc.render.engine = 'CYCLES'; sc.cycles.samples = SAMPLES; sc.cycles.use_denoising = True; sc.render.film_transparent = True; sc.render.resolution_x, sc.render.resolution_y = CW, CH; sc.view_settings.view_transform = 'AgX'; sc.view_settings.look = 'AgX - Medium High Contrast'; sc.render.image_settings.color_mode = 'RGBA'; sc.render.filepath = f'{OUT}/f_{name}.png'; bpy.ops.render.render(write_still=True); print('COVER', name)
