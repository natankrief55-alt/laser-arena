import json,sys
W=sys.argv[-1]; c=json.load(open(W+'/r3d/src/hands.json'))
G=c['_global']; G["pad"]=0.3; G['sleeve']=[.050,.056,.036]; G['glove']=[.016,.016,.017]
def mag_swap(far, ms, action, hits, right=None, low=-0.42, off=(0,0,0)):
    lo=[0,-0.05,low]
    hand=[[0,far],[.07,far],[.20,[0,0,0]],[.25,[0,0,0]],[.29,[0,0,low]],[.40,far],[.48,far],[.605,lo],[.635,[0,0,low*.9]],[.67,[0,0,0]],[.70,[0,0,0]]]+action
    rot=[[0,[0,-25,20]],[.07,[0,-25,20]],[.20,[0,0,0]],[.29,[0,0,0]],[.40,[10,-30,25]],[.48,[10,-30,25]],[.605,[-6,-4,3]],[.66,[0,0,0]],[1,[0,0,0]]]
    return dict(ms=ms,hand=hand,hand_rot=rot,carry=[[.25,.67]],env=[[0,0.0],[.15,1.0],[.84,1.0],[1,0.0]],
        hits=[[.262,-.03,.02],[.665,.075,-.05]]+hits,right=right)
def upd(w,d): c[w]['anim'].update(d)
f=[-1.2,-1.6,-2.6]
upd('rifle',mag_swap(f,2600,[[.755,[-.55,.05,.45]],[.785,[-.60,.05,.55]],[.81,[-.10,.05,.62]],[.83,[-.16,.05,.6]],[.92,f],[1,f]],[[.81,-.05,-.05]]))
f=[-1.2,-1.2,-2.2]
upd('pistol',mag_swap(f,1900,[[.77,[-.42,.25,.62]],[.80,[-.06,.25,.68]],[.835,[-.06,-.15,.68]],[.86,[-.5,-.2,.5]],[.94,f],[1,f]],[[.80,.0,.03],[.845,-.03,-.07]],low=-.6))
f=[-1.2,-1.6,-2.5]
upd('sniper',mag_swap(f,3200,[[.80,f],[1,f]],[[.775,.03,.03],[.815,-.03,-.05]],right=[[0,[0,0,0]],[.69,[0,0,0]],[.74,[.22,.55,.62]],[.765,[.24,.55,.78]],[.79,[.26,.05,.78]],[.815,[.24,.55,.78]],[.835,[.22,.55,.62]],[.90,[0,0,0]],[1,[0,0,0]]]))
# shotgun: three shells, then the pump
f=[-1.0,-1.2,-1.8]; hand=[[0,f],[.05,f]]; carry=[]; hits=[]; t0=.06; cyc=.215
for i in range(3):
    s=t0+i*cyc
    hand+=[[s+.085,[0,-.28,-.10]],[s+.105,[0,-.24,-.03]],[s+.145,[0,.12,.02]],[s+.155,[0,.12,-.02]],[s+cyc,f if i==2 else [-.7,-.9,-1.5]]]
    carry.append([s,s+.143]); hits.append([s+.135,.03,-.02])
hand+=[[.77,[-.25,1.75,.10]],[.79,[-.2,1.75,.16]],[.825,[-.2,1.2,.16]],[.86,[-.2,1.75,.16]],[.88,[-.3,1.7,.0]],[.96,f],[1,f]]
upd('shotgun',dict(ms=3300,shell=True,hand=hand,hand_rot=[[0,[0,-20,15]],[.10,[0,0,0]],[1,[0,0,0]]],carry=carry,env=[[0,0.0],[.11,1.0],[.72,1.0],[.78,.55],[.87,.55],[1,0.0]],hits=hits+[[.822,-.05,-.03],[.858,.05,.05]],right=None))
# centred, straight ahead and smaller; the reload brings the gun closer
def straight(w,loc,pitch,lift,roll,tilt,fore=(.42,-1,-.95)):
    c[w]["gun_loc"]=list(loc); c[w]["gun_rot"]=[pitch,0,0]; c[w]["camera"]={"pitch":0}
    c[w]["hand_r"]["forearm_dir"]=list(fore); c[w]["anim"].update(lift=list(lift),roll=roll,tilt=tilt)
straight("rifle",(0,4.7,-1.25),2,(.03,-.9,.30),24,12)
straight("pistol",(0,4.1,-1.14),2,(.03,-.75,.28),26,14)
straight("shotgun",(0,5.7,-1.30),2,(.03,-.9,.30),26,10)
straight("sniper",(0,5.7,-1.50),2,(.03,-.9,.32),22,12)
# long guns: tilt up so the whole length shows, and the left hand holds the front
def two_handed(w,pitch,loc,grip,rot,back):
    c[w]["gun_loc"]=list(loc); c[w]["gun_rot"]=[pitch,0,0]; a=c[w]["anim"]
    h=[k for k in a["hand"] if back[0]<k[0]<back[1]]; a["hand"]=[[0,grip],[.02,grip]]+h+[[.95,grip],[1,grip]]
    r=[k for k in a["hand_rot"] if back[0]<k[0]<.9]; a["hand_rot"]=[[0,rot],[.02,rot]]+r+[[.86,[0,0,0]],[.95,rot],[1,rot]]
    a["tilt"]=max(2,a["tilt"]-5)
two_handed("rifle",9,(0,4.9,-1.68),[-.10,1.75,.30],[0,35,0],(.10,.90))
two_handed("shotgun",9,(0,5.9,-1.55),[-.15,1.75,.10],[0,30,0],(.08,.87))
two_handed("sniper",8,(0,5.9,-1.75),[-.10,2.0,.12],[0,35,0],(.10,.79))
json.dump(c,open(W+'/r3d/src/hands_anim.json','w'),indent=1)
