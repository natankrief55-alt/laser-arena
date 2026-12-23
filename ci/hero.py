import bpy, math, sys
from mathutils import Vector, Euler
exec(open('/home/claude/assets-src/gun_profile.py').read().split('if __name__')[0])
bpy.ops.wm.read_factory_settings(use_empty=True)
g=load_gun(sys.argv[3] if len(sys.argv)>3 else 'lib/assets/weapons/q-guns50-assaultrifle2-2.glb', float(sys.argv[4]) if len(sys.argv)>4 else 7.0)
g.location=(0.6,0,0); g.rotation_mode='XYZ'; g.rotation_euler=Euler((math.radians(-6),math.radians(8),math.radians(-100)))
for m in g.data.materials:
    b=next((n for n in m.node_tree.nodes if n.type=='BSDF_PRINCIPLED'),None)
    if not b: continue
    c=list(b.inputs['Base Color'].default_value); bright=max(c[:3])
    b.inputs['Base Color'].default_value=(0.1,0.1,0.105,1) if bright>0.04 else (0.02,0.021,0.024,1)
    b.inputs['Metallic'].default_value=0.85; b.inputs['Roughness'].default_value=0.33
    nt=m.node_tree; bev=nt.nodes.new('ShaderNodeBevel'); bev.inputs['Radius'].default_value=0.02; nt.links.new(bev.outputs['Normal'],b.inputs['Normal'])
sc=bpy.context.scene
def area(name,loc,e,col,size):
    d=bpy.data.lights.new(name,'AREA'); d.energy=e; d.color=col; d.size=size
    o=bpy.data.objects.new(name,d); o.location=loc; sc.collection.objects.link(o)
    o.rotation_euler=(Vector((0,0,0))-Vector(loc)).to_track_quat('-Z','Y').to_euler()
area('key',(-3,-5,5),3200,(1,0.92,0.82),3)
area('rim',(4,6,2),2500,(1,0.45,0.1),2)
area('rim2',(-5,5,-1),1500,(0.3,0.6,1),2)
w=bpy.data.worlds.new('w'); w.use_nodes=True; w.node_tree.nodes['Background'].inputs['Strength'].default_value=0.02; sc.world=w
cd=bpy.data.cameras.new('c'); cd.lens=50; cam=bpy.data.objects.new('c',cd); cam.location=(0,-14,1.2)
cam.rotation_euler=(Vector((0,0,0.1))-Vector(cam.location)).to_track_quat('-Z','Y').to_euler(); sc.collection.objects.link(cam); sc.camera=cam
sc.render.engine='CYCLES'; sc.cycles.samples=int(sys.argv[2]); sc.cycles.use_denoising=True
sc.render.film_transparent=True; sc.render.resolution_x=int(sys.argv[5]) if len(sys.argv)>5 else 1600; sc.render.resolution_y=int(int(sys.argv[5])*9/16) if len(sys.argv)>5 else 900
sc.view_settings.view_transform='AgX'; sc.view_settings.look='AgX - High Contrast'
sc.render.filepath=sys.argv[1]; bpy.ops.render.render(write_still=True)
