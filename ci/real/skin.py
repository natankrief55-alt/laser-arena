# Signature guns: the same real models with a rarer finish that glows from inside.
import bpy
SKINS = {  # base tint, its share, value, metal, rough, glow, strength, vein scale, width
    'phoenix': ((.045, .012, .008), .82, .9, .75, .34, (1, .16, .01), 14, 15, .013),
    'storm': ((.075, .105, .15), .90, 1.0, .7, .34, (.06, .45, 1), 16, 11, .010),
    'void': ((.016, .008, .030), .90, .8, .55, .40, (.42, .05, 1), 12, 24, .020),
    'venom': ((.020, .045, .012), .84, .9, .72, .30, (.22, 1, .03), 13, 13, .015),
}
def skin(mats, name):
    tint, share, val, metal, rough, glow, power, scale, width = SKINS[name]
    for m in mats:
        nt = m.node_tree; b = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'); N = nt.nodes.new; L = nt.links.new
        tc = N('ShaderNodeTexCoord'); old = next((l for l in nt.links if l.to_node == b and l.to_socket.name == 'Base Color'), None)
        # the finish, uneven like heat-treated steel
        no = N('ShaderNodeTexNoise'); no.inputs['Scale'].default_value = 9; no.inputs['Detail'].default_value = 8; L(tc.outputs['Object'], no.inputs['Vector'])
        r = N('ShaderNodeValToRGB'); r.color_ramp.elements[0].position, r.color_ramp.elements[1].position = .35, .68; r.color_ramp.elements[0].color = (*[c * .45 for c in tint], 1); r.color_ramp.elements[1].color = (*[min(1, c * 1.7) for c in tint], 1); L(no.outputs[0], r.inputs[0])
        mx = N('ShaderNodeMix'); mx.data_type = 'RGBA'; mx.inputs['Factor'].default_value = share
        if old: L(old.from_socket, mx.inputs[6])
        else: mx.inputs[6].default_value = b.inputs['Base Color'].default_value
        L(r.outputs[0], mx.inputs[7]); L(mx.outputs[2], b.inputs['Base Color'])
        for k, v in (('Metallic', metal), ('Roughness', rough)):
            for l in [l for l in nt.links if l.to_node == b and l.to_socket.name == k]: nt.links.remove(l)
            b.inputs[k].default_value = v
        b.inputs['Coat Weight'].default_value = .22; b.inputs['Coat Roughness'].default_value = .12
        # cracks of light: the ridges of a bent noise, here and there
        warp = N('ShaderNodeTexNoise'); warp.inputs['Scale'].default_value = scale; warp.inputs['Detail'].default_value = 3; warp.inputs['Distortion'].default_value = 1.4 if name != 'storm' else 3.2; L(tc.outputs['Object'], warp.inputs['Vector'])
        s = N('ShaderNodeMath'); s.operation = 'SUBTRACT'; s.inputs[1].default_value = .5; L(warp.outputs[0], s.inputs[0]); a = N('ShaderNodeMath'); a.operation = 'ABSOLUTE'; L(s.outputs[0], a.inputs[0])
        v = N('ShaderNodeMapRange'); v.interpolation_type = 'SMOOTHSTEP'; v.inputs[1].default_value = width; v.inputs[2].default_value = 0; L(a.outputs[0], v.inputs[0])
        pn = N('ShaderNodeTexNoise'); pn.inputs['Scale'].default_value = 7; L(tc.outputs['Object'], pn.inputs['Vector']); pm = N('ShaderNodeMapRange'); pm.inputs[1].default_value, pm.inputs[2].default_value = .50, .62; L(pn.outputs[0], pm.inputs[0])
        k = N('ShaderNodeMath'); k.operation = 'MULTIPLY'; L(v.outputs[0], k.inputs[0]); L(pm.outputs[0], k.inputs[1]); q = N('ShaderNodeMath'); q.operation = 'MULTIPLY'; q.inputs[1].default_value = power; L(k.outputs[0], q.inputs[0])
        b.inputs['Emission Color'].default_value = (*glow, 1); L(q.outputs[0], b.inputs['Emission Strength'])
