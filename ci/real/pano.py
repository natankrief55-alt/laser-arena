import bpy,sys,numpy as np
src,out=sys.argv[sys.argv.index('--')+1:][:2]
im=bpy.data.images.load(src); w,h=im.size; a=np.empty(w*h*4,np.float32); im.pixels.foreach_get(a); a=a.reshape(h,w,4)
print('SIZE',w,h)
a=a[h//4:h*3//4+0]          # 45 deg below to 45 above
W=min(w,4096); 
if w>W: k=w//W; a=a[:a.shape[0]//k*k].reshape(a.shape[0]//k,k,W,k,4).mean((1,3))
rgb=a[...,:3]; l=rgb.mean(2); rgb=rgb*(.11/np.median(l))
rgb=(rgb*(2.51*rgb+.03))/(rgb*(2.43*rgb+.59)+.14); rgb=np.clip(rgb,0,1)**(1/2.2)
o=bpy.data.images.new('o',a.shape[1],a.shape[0]); b=np.ones(a.shape,np.float32); b[...,:3]=rgb; o.colorspace_settings.name='Non-Color'; o.pixels.foreach_set(b.ravel())
o.file_format='WEBP'; o.filepath_raw=out; o.save(quality=82)
