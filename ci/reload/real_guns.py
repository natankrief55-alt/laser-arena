# The first-person guns: real parts (kit.py, CC0) brought into the arms rig's
# space: +y forward, +z up, [S] units per metre, [OFF] = where the gun's origin sits.
import os, sys, bpy
from mathutils import Matrix, Vector
sys.path.insert(0, os.environ['REAL']); import kit
FIT = {'rifle': (8.5, (0, -1.32, -.20)), 'pistol': (7.6, (0, -.815, -.32)), 'shotgun': (8.5, (0, .415, -.60)), 'sniper': (7.8, (0, .64, -.47))}
def _join(obs, name):
    bpy.ops.object.select_all(action='DESELECT')
    for o in obs: o.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]
    for o in obs:
        bpy.context.view_layer.objects.active = o
        for m in list(o.modifiers): bpy.ops.object.modifier_apply(modifier=m.name)
    bpy.context.view_layer.objects.active = obs[0]
    if len(obs) > 1: bpy.ops.object.join()
    obs[0].name = name; return obs[0]
def _islands_in(o, lo, hi):  # split off the loose pieces that lie inside a box
    import bmesh
    bm = bmesh.new(); bm.from_mesh(o.data); seen, take = set(), []
    for v in bm.verts:
        if v in seen: continue
        st, isl = [v], []; seen.add(v)
        while st:
            a = st.pop(); isl.append(a)
            for e in a.link_edges:
                b = e.other_vert(a)
                if b not in seen: seen.add(b); st.append(b)
        if all(lo[i] <= q.co[i] <= hi[i] for q in isl for i in range(3)): take += isl
    print('ISLANDS', o.name, len(take), 'of', len(bm.verts)); t = set(take); n = bpy.data.objects.new('mag', o.data.copy()); n.matrix_world = o.matrix_world; bpy.context.scene.collection.objects.link(n)
    bmesh.ops.delete(bm, geom=take, context='VERTS'); bm.to_mesh(o.data); idx = None; bm.free()
    b2 = bmesh.new(); b2.from_mesh(n.data); b2.verts.ensure_lookup_table(); keep = lambda q: all(lo[i] <= q.co[i] <= hi[i] for i in range(3))
    bmesh.ops.delete(b2, geom=[q for q in b2.verts if not keep(q)], context='VERTS'); b2.to_mesh(n.data); b2.free(); return n if take else None
def load_real(w):
    r = {'rifle': kit.m4, 'pistol': kit.pistol, 'shotgun': kit.s870, 'sniper': kit.bolt}[w](); S, off = FIT[w]; mag = r.pop('Magazine', None) or r.pop('magazine', None)
    for k in ('Stock', 'wrap'):  # against the shoulder, out of view
        if k in r: bpy.data.objects.remove(r.pop(k))
    if w == 'sniper': mag = _islands_in(r['body'], (-.30, -.05, -.12), (-.15, .05, .02))
    T = Matrix.Translation(Vector(off)) @ Matrix.Scale(S, 4) @ Matrix.Rotation(1.5707963, 4, 'Z'); g = _join(list(r.values()), 'GUN'); g.data.transform(T)
    if mag: mag = _join([mag], 'MAG'); mag.data.transform(T)
    for m in {m for o in (g, mag) if o for m in o.data.materials if m}:
        for n in m.node_tree.nodes:
            if n.type == 'BEVEL': n.inputs['Radius'].default_value *= S
            if n.type == 'BUMP': n.inputs['Distance'].default_value *= S
    if os.environ.get('SKIN'):
        from skin import skin; skin({m for o in (g, mag) if o for m in o.data.materials if m}, os.environ['SKIN'])
    bpy.context.view_layer.update(); return g, mag, T
def metres(o, T, world):  # textures are laid out in metres: scale the object, not the mesh
    o.data.transform(T.inverted()); o.matrix_world = world @ T
