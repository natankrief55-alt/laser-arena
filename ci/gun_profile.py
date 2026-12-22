import bpy, sys, math
from mathutils import Vector
from PIL import Image, ImageDraw
def load_gun(glb, length):
    for o in list(bpy.data.objects):
        if o.name.startswith('GUN'): bpy.data.objects.remove(o)
    before=set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=glb)
    new=[o for o in bpy.data.objects if o not in before]
    meshes=[o for o in new if o.type=='MESH']
    bpy.ops.object.select_all(action='DESELECT')
    for o in meshes: o.select_set(True)
    bpy.context.view_layer.objects.active=meshes[0]
    bpy.ops.object.parent_clear(type='CLEAR_KEEP_TRANSFORM')
    bpy.ops.object.join(); g=bpy.context.view_layer.objects.active
    for o in list(bpy.data.objects):
        if o!=g and o.type!='MESH' and o not in before: bpy.data.objects.remove(o)
    bpy.ops.object.transform_apply(location=True,rotation=True,scale=True)
    vs=[v.co.copy() for v in g.data.vertices]
    mn=Vector([min(v[i] for v in vs) for i in range(3)]); mx=Vector([max(v[i] for v in vs) for i in range(3)])
    d=mx-mn; ax=max(range(3),key=lambda i:d[i]); up=2 if ax!=2 else 1; L=d[ax]
    def bh(lo,hi):
        zs=[v[up] for v in vs if lo<=v[ax]<=hi]; return (max(zs)-min(zs)) if zs else 1e9
    mpos = bh(mx[ax]-L*.08,mx[ax]) < bh(mn[ax],mn[ax]+L*.08)
    # build matrix: muzzle -> +Y (forward for arms rig), up -> +Z, centred, scaled
    import mathutils
    c=(mn+mx)/2
    g.location=-c; bpy.ops.object.transform_apply(location=True)
    rot=mathutils.Euler((0,0,0))
    if ax==0: rot.z=math.radians(90 if mpos else -90)
    elif ax==1: rot.z=math.radians(0 if mpos else 180)
    if up==1: rot.x=math.radians(90)
    print('DBGAX',ax,up,mpos,[round(x,3) for x in d]); g.rotation_mode='XYZ'; g.rotation_euler=rot; s=length/L; g.scale=(s,s,s); bpy.context.view_layer.update()
    bpy.ops.object.transform_apply(rotation=True,scale=True)
    g.name='GUN'
    return g
if __name__=='__main__':
    bpy.ops.wm.read_factory_settings(use_empty=True)
    glb,length,out=sys.argv[1],float(sys.argv[2]),sys.argv[3]
    g=load_gun(glb,length)
    vs=[v.co for v in g.data.vertices]
    S=80; W=int(length*S)+40; H=int((max(v.z for v in vs)-min(v.z for v in vs))*S)+60
    im=Image.new('RGB',(W,H),'white'); d=ImageDraw.Draw(im)
    zmax=max(v.z for v in vs)
    for p in g.data.polygons:
        pts=[(20+(g.data.vertices[i].co.y+length/2)*S, 20+(zmax-g.data.vertices[i].co.z)*S) for i in p.vertices]
        d.polygon(pts,fill=(60,60,60))
    for y in range(int(-length/2)-1,int(length/2)+2):
        X=20+(y+length/2)*S; d.line([(X,0),(X,H)],fill=(255,0,0)); d.text((X+2,2),str(y),fill='red')
    for z10 in range(int(min(v.z for v in vs)*10)-1,int(zmax*10)+2,2):
        Y=20+(zmax-z10/10)*S; d.line([(0,Y),(8,Y)],fill='blue'); d.text((10,Y-5),f'{z10/10:.1f}',fill='blue')
    im.save(out); print('zmax',zmax)
