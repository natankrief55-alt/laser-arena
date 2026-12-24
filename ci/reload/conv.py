import bpy
W='C:/Users/user/AppData/Local/Temp/claude/s/017362293570/scratchpad'
for w,f in (('pistol','Pistol_1'),('rifle','AssaultRifle2_2'),('shotgun','Shotgun_3'),('sniper','SniperRifle_2')):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=f'{W}/oga/x-guns/Ultimate Gun Pack - July 2019/FBX/{f}.fbx')
    bpy.ops.export_scene.gltf(filepath=f'{W}/r3d/src/glb/{w}.glb')
    print('CONV',w,[ (o.name,[round(d,2) for d in o.dimensions],len(o.data.vertices),[m.name for m in o.data.materials]) for o in bpy.data.objects if o.type=='MESH'])
