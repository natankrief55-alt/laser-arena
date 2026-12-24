# Real-looking models, one convention: +x is forward, z up, metres. All CC0.
import bpy, math, os
from mathutils import Vector as V, Matrix as M
R = os.environ.get('REAL', os.path.dirname(os.path.abspath(__file__)))
rad = math.radians
def _imp(path):
    old = set(bpy.data.objects); e = path.lower().rsplit('.', 1)[-1]
    if e == 'fbx': bpy.ops.import_scene.fbx(filepath=path)
    elif e == 'gltf': bpy.ops.import_scene.gltf(filepath=path)
    else:
        with bpy.data.libraries.load(path) as (a, b): b.objects = a.objects
        for o in b.objects:
            if o and o.type == 'MESH': bpy.context.scene.collection.objects.link(o)
    bpy.context.view_layer.update(); return [o for o in bpy.data.objects if o not in old]
def _bake(objs, T):  # freeze transforms, then bring into the common frame
    keep = [o for o in objs if o.type == 'MESH']
    for o in keep:
        mw = o.matrix_world.copy(); o.parent = None
        if o.data.users > 1: o.data = o.data.copy()
        o.data.transform(T @ mw); o.matrix_world = M.Identity(4)
        if (T @ mw).determinant() < 0: o.data.flip_normals()
    for o in objs:
        if o not in keep: bpy.data.objects.remove(o)
    return keep
def _pbsdf(m): return next(n for n in m.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
def edge_wear(m, radius=.0016, amount=.5, bright=(.42, .42, .43)):
    """Rounded edges, rubbed to bare metal where hands and slings touch."""
    nt = m.node_tree; b = _pbsdf(m); bev = nt.nodes.new('ShaderNodeBevel'); bev.samples = 6; bev.inputs['Radius'].default_value = radius
    geo = nt.nodes.new('ShaderNodeNewGeometry'); dot = nt.nodes.new('ShaderNodeVectorMath'); dot.operation = 'DOT_PRODUCT'; nt.links.new(bev.outputs[0], dot.inputs[0]); nt.links.new(geo.outputs['Normal'], dot.inputs[1])
    mr = nt.nodes.new('ShaderNodeMapRange'); mr.inputs[1].default_value = .985; mr.inputs[2].default_value = .87; nt.links.new(dot.outputs['Value'], mr.inputs[0])
    tc = nt.nodes.new('ShaderNodeTexCoord'); no = nt.nodes.new('ShaderNodeTexNoise'); no.inputs['Scale'].default_value = 60; no.inputs['Detail'].default_value = 9; nt.links.new(tc.outputs['Object'], no.inputs['Vector'])
    mr2 = nt.nodes.new('ShaderNodeMapRange'); mr2.inputs[1].default_value = .45; mr2.inputs[2].default_value = .68; nt.links.new(no.outputs[0], mr2.inputs[0]); mu = nt.nodes.new('ShaderNodeMath'); mu.operation = 'MULTIPLY'; nt.links.new(mr.outputs[0], mu.inputs[0]); nt.links.new(mr2.outputs[0], mu.inputs[1]); mu2 = nt.nodes.new('ShaderNodeMath'); mu2.operation = 'MULTIPLY'; mu2.inputs[1].default_value = amount; nt.links.new(mu.outputs[0], mu2.inputs[0])
    mx = nt.nodes.new('ShaderNodeMix'); mx.data_type = 'RGBA'; l = next((l for l in nt.links if l.to_node == b and l.to_socket.name == 'Base Color'), None)
    if l: nt.links.new(l.from_socket, mx.inputs[6])
    else: mx.inputs[6].default_value = b.inputs['Base Color'].default_value
    mx.inputs[7].default_value = (*bright, 1); nt.links.new(mu2.outputs[0], mx.inputs['Factor']); nt.links.new(mx.outputs[2], b.inputs['Base Color'])
    if not any(l.to_node == b and l.to_socket.name == 'Normal' for l in nt.links): nt.links.new(bev.outputs[0], b.inputs['Normal'])
    return bev
def procedural(name, col, metal, rough, grain=900, bump=.25, blotch=.35, spec=.5):
    """Machined or moulded surface with uneven sheen, fine grain and grime."""
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; b = _pbsdf(m); tc = nt.nodes.new('ShaderNodeTexCoord')
    def noise(s, d=6): n = nt.nodes.new('ShaderNodeTexNoise'); n.inputs['Scale'].default_value = s; n.inputs['Detail'].default_value = d; n.inputs['Roughness'].default_value = .62; nt.links.new(tc.outputs['Object'], n.inputs['Vector']); return n.outputs[0]
    big, fine = noise(14, 10), noise(grain, 2); c = nt.nodes.new('ShaderNodeMix'); c.data_type = 'RGBA'; c.inputs[6].default_value = (*[x * (1 - blotch) for x in col], 1); c.inputs[7].default_value = (*[x * (1 + blotch) for x in col], 1); nt.links.new(big, c.inputs['Factor']); nt.links.new(c.outputs[2], b.inputs['Base Color'])
    r = nt.nodes.new('ShaderNodeMapRange'); r.inputs[1].default_value = .3; r.inputs[2].default_value = .7; r.inputs[3].default_value = rough - .1; r.inputs[4].default_value = rough + .13; nt.links.new(big, r.inputs[0]); nt.links.new(r.outputs[0], b.inputs['Roughness']); b.inputs['Metallic'].default_value = metal; b.inputs['Specular IOR Level'].default_value = spec
    bp = nt.nodes.new('ShaderNodeBump'); bp.inputs['Strength'].default_value = bump; bp.inputs['Distance'].default_value = .0004; nt.links.new(fine, bp.inputs['Height']); nt.links.new(bp.outputs[0], b.inputs['Normal']); bev = edge_wear(m, amount=.55 if metal > .5 else .12, bright=(.4, .4, .41) if metal > .5 else tuple(min(1, x * 3 + .04) for x in col)); nt.links.new(bev.outputs[0], bp.inputs['Normal']); return m
def wood(name, dark=(.045, .018, .008), light=(.17, .075, .03)):
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; b = _pbsdf(m); tc = nt.nodes.new('ShaderNodeTexCoord'); mp = nt.nodes.new('ShaderNodeMapping'); mp.inputs['Scale'].default_value = (1.2, 16, 16); nt.links.new(tc.outputs['Object'], mp.inputs[0]); n = nt.nodes.new('ShaderNodeTexNoise'); n.inputs['Scale'].default_value = 5; n.inputs['Detail'].default_value = 14; n.inputs['Roughness'].default_value = .7; n.inputs['Distortion'].default_value = 1.2; nt.links.new(mp.outputs[0], n.inputs['Vector']); r = nt.nodes.new('ShaderNodeValToRGB'); r.color_ramp.elements[0].position = .34; r.color_ramp.elements[1].position = .7; r.color_ramp.elements[0].color = (*dark, 1); r.color_ramp.elements[1].color = (*light, 1); nt.links.new(n.outputs[0], r.inputs[0]); nt.links.new(r.outputs[0], b.inputs['Base Color']); b.inputs['Roughness'].default_value = .42
    b.inputs['Coat Weight'].default_value = .25; b.inputs['Coat Roughness'].default_value = .25; bp = nt.nodes.new('ShaderNodeBump'); bp.inputs['Strength'].default_value = .25; bp.inputs['Distance'].default_value = .0006; nt.links.new(n.outputs[0], bp.inputs['Height']); nt.links.new(bp.outputs[0], b.inputs['Normal']); return m
def smooth(objs, ang=32):
    for o in objs:
        o.data.polygons.foreach_set('use_smooth', [True] * len(o.data.polygons)); bpy.ops.object.select_all(action='DESELECT'); o.select_set(True); bpy.context.view_layer.objects.active = o; bpy.ops.object.shade_smooth_by_angle(angle=rad(ang))
def m4():
    d = R + '/x/m4/M4A1/'; T = M.Translation((.1, 0, .05)) @ M.Rotation(rad(-90), 4, 'Z'); ob = _bake(_imp(d + 'M4A1.fbx'), T)
    m = bpy.data.materials.new('m4'); m.use_nodes = True; nt = m.node_tree; b = _pbsdf(m)
    def tex(f, cs): n = nt.nodes.new('ShaderNodeTexImage'); n.image = bpy.data.images.load(d + f, check_existing=True); n.image.colorspace_settings.name = cs; return n.outputs[0]
    nt.links.new(tex('M4A1_Base_Color.png', 'sRGB'), b.inputs['Base Color']); nt.links.new(tex('M4A1_Metallic.png', 'Non-Color'), b.inputs['Metallic']); nt.links.new(tex('M4A1_Roughness.png', 'Non-Color'), b.inputs['Roughness']); nm = nt.nodes.new('ShaderNodeNormalMap'); nt.links.new(tex('M4A1_Normal.png', 'Non-Color'), nm.inputs['Color']); nt.links.new(nm.outputs[0], b.inputs['Normal'])
    bev = edge_wear(m, .0012, .45)
    for o in ob: o.data.materials.clear(); o.data.materials.append(m)
    return {o.name.split('.')[0]: o for o in ob}
def s870():
    ob = _bake(_imp(R + '/x/s870/Shotgun.blend'), M.Rotation(rad(-90), 4, 'Z')); o = ob[0]
    st, wd = procedural('steel870', (.020, .021, .023), 0, .55, spec=.22), procedural('poly870', (.022, .023, .024), 0, .55, 1400, .5, .2, .4)
    for i, m in enumerate(list(o.data.materials)): o.data.materials[i] = wd if m.name.startswith('Wood') else st
    b = o.modifiers.new('b', 'BEVEL'); b.width = .0016; b.segments = 3; b.limit_method = 'ANGLE'; b.angle_limit = rad(34); smooth(ob, 40); return {'gun': o}
def _dim(m, sat, val):
    nt = m.node_tree; b = _pbsdf(m); l = next(l for l in nt.links if l.to_node == b and l.to_socket.name == 'Base Color'); h = nt.nodes.new('ShaderNodeHueSaturation'); h.inputs['Saturation'].default_value, h.inputs['Value'].default_value = sat, val; s = l.from_socket; nt.links.new(s, h.inputs['Color']); nt.links.new(h.outputs[0], b.inputs['Base Color'])
def bolt():
    ob = _bake(_imp(R + '/m/bolt_action_rifle_7_62/bolt_action_rifle_7_62.gltf'), M.Identity(4)); r = {}
    for o in ob:
        k = o.name.replace('bolt_action_rifle_7_62', '').strip('_') or 'body'; r[k] = o
    bpy.data.objects.remove(r.pop('bullet_54mm')); _dim(bpy.data.materials['bolt_action_rifle_7_62'], .8, .62); return r
def pistol():
    ob = _bake(_imp(R + '/m/service_pistol/service_pistol.gltf'), M.Identity(4)); r = {}
    for o in ob:
        k = o.name.replace('service_pistol_', '')
        if k.endswith('_a'): r[k[:-2]] = o
        elif k == 'magazine_loaded': r['magazine'] = o; o.data.transform(M.Translation((.1115, 0, 0)))
        else: bpy.data.objects.remove(o)
    return r
def akm():
    ob = _bake(_imp(R + '/x/akm/a.blend'), M.Rotation(rad(-90), 4, 'Z')); return {'gun': ob[0]}
def prop(name): ob = _bake(_imp(f'{R}/m/{name}/{name}.gltf'), M.Identity(4)); return ob
def group(parts, name='g'):
    e = bpy.data.objects.new(name, None); bpy.context.scene.collection.objects.link(e)
    for o in (parts.values() if isinstance(parts, dict) else parts): o.parent = e
    return e
def area(loc, at, en, size, col=(1, 1, 1), sy=None):
    d = bpy.data.lights.new('l', 'AREA'); d.energy, d.size, d.color = en, size, col
    if sy: d.shape = 'RECTANGLE'; d.size_y = sy
    o = bpy.data.objects.new('l', d); o.location = loc; o.rotation_euler = (V(at) - V(loc)).to_track_quat('-Z', 'Y').to_euler(); bpy.context.scene.collection.objects.link(o); return o
def cycles(sc, n, w, h, transparent):
    sc.render.engine = 'CYCLES'; sc.cycles.samples = n; sc.cycles.use_denoising = True; sc.cycles.max_bounces = 6; sc.render.film_transparent = transparent; sc.render.resolution_x, sc.render.resolution_y = w, h; sc.view_settings.view_transform = 'AgX'; sc.view_settings.look = 'AgX - Medium High Contrast'; sc.render.image_settings.color_mode = 'RGBA' if transparent else 'RGB'
def hdri(path, strength=1, turn=0, blur=0):
    sc = bpy.context.scene; w = bpy.data.worlds.new('w'); w.use_nodes = True; sc.world = w; nt = w.node_tree; e = nt.nodes.new('ShaderNodeTexEnvironment'); e.image = bpy.data.images.load(path); tc = nt.nodes.new('ShaderNodeTexCoord'); mp = nt.nodes.new('ShaderNodeMapping'); mp.inputs['Rotation'].default_value = (0, 0, rad(turn)); nt.links.new(tc.outputs['Generated'], mp.inputs[0]); nt.links.new(mp.outputs[0], e.inputs[0]); nt.links.new(e.outputs[0], nt.nodes['Background'].inputs[0]); nt.nodes['Background'].inputs[1].default_value = strength; return w
