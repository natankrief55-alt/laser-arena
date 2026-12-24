# Loads a Rocketbox soldier (MIT, Microsoft) with the bone names the poses use; faces +y, feet on z = 0.
import bpy, os, glob, math
from mathutils import Matrix as M
R = os.environ.get('REAL', os.path.dirname(os.path.abspath(__file__))); WHO = ('01', '03', '04')
def load(who, height=1.04, shade=(.62, .70), mul=(.86, .83, .70), mask=0):
    name = who if '_' in who else f'Military_Male_{who}'; d = f'{R}/rb/{name}'; old = set(bpy.data.objects); mats = set(bpy.data.materials)
    bpy.ops.import_scene.fbx(filepath=f'{d}/Export/{name}.fbx'); new = [o for o in bpy.data.objects if o not in old]
    arm = next(o for o in new if o.type == 'ARMATURE'); skin = [o for o in new if o.type == 'MESH']
    arm.animation_data_clear(); arm.matrix_world = M.Scale(height, 4) @ M.Rotation(math.pi, 4, 'Z') @ arm.matrix_world
    bpy.context.view_layer.update(); bpy.ops.object.select_all(action='DESELECT')
    for o in [arm] + skin: o.select_set(True)
    bpy.context.view_layer.objects.active = arm; bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bpy.ops.object.select_all(action='DESELECT'); arm.select_set(True); bpy.ops.object.mode_set(mode='EDIT')  # legs hang from the hips, not the spine
    for s in 'LR': b = arm.data.edit_bones[f'Bip01 {s} Thigh']; b.use_connect = False; b.parent = arm.data.edit_bones['Bip01 Pelvis']
    bpy.ops.object.mode_set(mode='OBJECT')
    names = {'Pelvis': 'Hips', 'Spine': 'Spine', 'Spine1': 'Spine1', 'Spine2': 'Spine2', 'Neck': 'Neck', 'Head': 'Head'}
    for s, S in (('L', 'Left'), ('R', 'Right')):
        for a, b in (('Clavicle', 'Shoulder'), ('UpperArm', 'Arm'), ('Forearm', 'ForeArm'), ('Hand', 'Hand'), ('Thigh', 'UpLeg'), ('Calf', 'Leg'), ('Foot', 'Foot'), ('Toe0', 'ToeBase')): names[f'{s} {a}'] = S + b
        for i, f in enumerate(('Thumb', 'Index', 'Middle', 'Ring', 'Pinky')):
            for j in range(3): names[f'{s} Finger{i}{j if j else ""}'] = f'{S}Hand{f}{j + 1}'
    PB = {names[b.name[6:]]: b for b in arm.pose.bones if b.name[6:] in names}
    for m in [m for m in bpy.data.materials if m not in mats]:
        nt = m.node_tree; nt.nodes.clear(); out = nt.nodes.new('ShaderNodeOutputMaterial'); b = nt.nodes.new('ShaderNodeBsdfPrincipled'); nt.links.new(b.outputs[0], out.inputs[0]); part = m.name.split('.')[0]
        f = lambda k: f'{R}/rb/{part}_plain.png' if k == 'color' and os.path.exists(f'{R}/rb/{part}_plain.png') else next(iter(glob.glob(f'{d}/Textures/{part}_{k}*.tga')), None)
        def tex(k, cs): n = nt.nodes.new('ShaderNodeTexImage'); n.image = bpy.data.images.load(f(k), check_existing=True); n.image.colorspace_settings.name = cs; n.image.alpha_mode = 'CHANNEL_PACKED'; return n
        if not f('color'): b.inputs['Base Color'].default_value = (.02, .02, .02, 1); b.inputs['Roughness'].default_value = .5; print('ROCKET plain', part); continue
        c = tex('color', 'sRGB')
        if part.endswith('opacity'): nt.links.new(c.outputs[0], b.inputs['Base Color']); nt.links.new(c.outputs[1], b.inputs['Alpha']); b.inputs['Roughness'].default_value = .5; continue
        if part.endswith('head') and mask: h = nt.nodes.new('ShaderNodeHueSaturation'); h.inputs['Saturation'].default_value, h.inputs['Value'].default_value = .2, mask; nt.links.new(c.outputs[0], h.inputs['Color']); nt.links.new(h.outputs[0], b.inputs['Base Color'])  # a dark balaclava
        elif part.endswith('head'): nt.links.new(c.outputs[0], b.inputs['Base Color']); b.inputs['Subsurface Weight'].default_value = .12; b.inputs['Subsurface Radius'].default_value = (.01, .004, .002)
        else:  # muted, dusty field cloth without bright badges
            h = nt.nodes.new('ShaderNodeHueSaturation'); h.inputs['Saturation'].default_value, h.inputs['Value'].default_value = shade; x = nt.nodes.new('ShaderNodeMix'); x.data_type = 'RGBA'; x.blend_type = 'MULTIPLY'; x.inputs['Factor'].default_value = 1; x.inputs[7].default_value = (*mul, 1)
            nt.links.new(c.outputs[0], h.inputs['Color']); nt.links.new(h.outputs[0], x.inputs[6]); nt.links.new(x.outputs[2], b.inputs['Base Color'])
        s = tex('specular', 'Non-Color'); r = nt.nodes.new('ShaderNodeMapRange'); r.inputs[1].default_value = 0; r.inputs[2].default_value = .6; r.inputs[3].default_value = .85; r.inputs[4].default_value = .42; nt.links.new(s.outputs[0], r.inputs[0]); nt.links.new(r.outputs[0], b.inputs['Roughness'])
        n = nt.nodes.new('ShaderNodeNormalMap'); n.inputs['Strength'].default_value = 1.1; nt.links.new(tex('normal', 'Non-Color').outputs[0], n.inputs['Color']); nt.links.new(n.outputs[0], b.inputs['Normal'])
    return arm, PB, skin
