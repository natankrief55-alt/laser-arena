import bpy,sys,glob,os,numpy as np
out,pat,cols,cw,ch=sys.argv[sys.argv.index('--')+1:]; cols,cw,ch=int(cols),int(cw),int(ch)
fs=sorted(glob.glob(pat)); rows=-(-len(fs)//cols); S=np.zeros((rows*ch,cols*cw,4),np.float32); S[...,3]=1
for i,f in enumerate(fs):
    im=bpy.data.images.load(os.path.abspath(f)); w,h=im.size; a=np.array(im.pixels[:],np.float32).reshape(h,w,-1)
    if a.shape[2]==3: a=np.dstack([a,np.ones((h,w))])
    k=min(cw/w,ch/h); nw,nh=int(w*k),int(h*k); ys=(np.arange(nh)/k).astype(int); xs=(np.arange(nw)/k).astype(int); b=a[ys][:,xs]
    r,c=divmod(i,cols); y=(rows-1-r)*ch; S[y:y+nh,c*cw:c*cw+nw,:3]=b[...,:3]*b[...,3:]+.35*(1-b[...,3:]); print(i,os.path.basename(f))
o=bpy.data.images.new('o',cols*cw,rows*ch); o.pixels=S.ravel(); o.filepath_raw=os.path.abspath(out); o.file_format='PNG'; o.save()
