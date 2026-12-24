import bpy,sys,glob,numpy as np
a=sys.argv[sys.argv.index('--')+1:]; out,cols=a[0],int(a[1]); fs=[]
for d in a[2:]: fs+=sorted(glob.glob(d+'/f_*.png')) if not d.endswith('.png') else [d]
ims=[]
for f in fs:
    im=bpy.data.images.load(f); w,h=im.size; p=np.empty(w*h*4,dtype=np.float32); im.pixels.foreach_get(p); p=p.reshape(h,w,4)[::-1]
    p=p.copy(); p[...,:3]=p[...,:3]*p[...,3:]+np.array([.55,.62,.55])*(1-p[...,3:]); p[:2]=0; p[:,:2]=0; ims.append(p[...,:3])
h,w,_=ims[0].shape; rows=-(-len(ims)//cols); S=np.ones((rows*h,cols*w,4),dtype=np.float32)
for i,p in enumerate(ims): r,c=divmod(i,cols); S[r*h:(r+1)*h,c*w:(c+1)*w,:3]=p
im=bpy.data.images.new('s',cols*w,rows*h); im.pixels.foreach_set(S[::-1].reshape(-1)); im.filepath_raw=out; im.file_format='PNG'; im.save(); print('SHEET',cols*w,rows*h)
