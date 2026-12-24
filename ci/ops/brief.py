# Briefing pictures: one real scene for every kind of mission. blender ... -- <name> <out.png> <width> <samples>   (REAL = the kit's folder)
import sys, os; HERE = os.path.dirname(os.path.abspath(__file__)); RK = os.path.join(HERE, '..', 'real')
W_ = sys.argv[sys.argv.index('--') + 1]
CAST = dict(clear=['03', 'ELITE'], defend=['03'], rescue=['Business_Male_01', 'Business_Female_01', 'ELITE'], sniper=['03'], timed=['03', '04'], stealth=['03'], escort=['Medical_Female_01', '03'], boss=['ELITE', '03'])[W_]
os.environ['CAST'] = ','.join(CAST)
src = open(RK + '/scene.py', encoding='utf8').read().split("if WHAT == 'solo':")[0]
src = src.replace("MEN['03'][k] for k in", "next(iter(MEN.values()))[k] for k in").replace("CUR = MEN['03']", "CUR = next(iter(MEN.values()))").replace("for who in ('03', '01', '04') if WHAT not in ('home', 'drones') else ('03',):\n    os.environ['WHO'] = who;", "for who in os.environ['CAST'].split(','):\n    os.environ['WHO'] = '01' if who == 'ELITE' else who; os.environ['ELITE'] = '1' if who == 'ELITE' else '';").replace("os.path.dirname(os.path.abspath(__file__))", repr(os.path.abspath(RK)))
exec(src)
def men(n): global CUR; CUR = MEN[n]
def civ(n, p, up=0, t=0): men(n); CUR['civ'](CUR[p], up, t)
def runner(n, t, yaw): men(n); CUR['run'](t, yaw, None)
def nogun(at, yaw=0):  # civilians have no rifle
    keep = list(CUR['GUN'].children); new = stamp(at, yaw)
    for o in new[len(CUR['skin']):]: bpy.data.objects.remove(o)
if WHAT == 'clear':
    pose(AIM, 'ELITE'); stamp((-.55, 0, 0), 12); pose(AIM, '03'); stamp((.95, -1.7, 0), -10); done(); floor(); props('concrete_road_barrier', (-.4, .8, 0), 6); hdri(KR + '/h/burnt.hdr', 1, 200); area((-2.5, -2.5, 3), (0, 0, 1.2), 300, 1, (1, .55, .25)); area((2.6, 2.4, 2.6), (0, 0, 1.3), 110, 1.4, (.8, .9, 1)); camera((.5, 3.9, 1.35), (.05, 0, 1.12), 38, 2.8, 3.8, 900, 600)
elif WHAT == 'defend':
    pose(READY, '03'); stamp((-1.0, .3, 0), 22); done(); floor(); props('wooden_military_crate', (.75, 0, 0), 184, .75); props('wooden_military_crate', (.72, 0, .35), 176, .7); props('vintage_radio_transceiver', (.72, .05, .67), 180, .95); props('portable_generator', (1.55, .25, 0), 200); hdri(KR + '/h/depot.hdr', .6, 20); area((2.6, -2.6, 3), (.6, 0, .9), 420, 1, (1, .62, .3)); area((-2.4, 2.6, 2.8), (.2, 0, 1), 120, 1.5, (.85, .92, 1)); camera((.35, 3.9, 1.35), (.3, 0, .95), 36, 2.8, 3.8, 900, 600)
elif WHAT == 'rescue':
    civ('Business_Male_01', 'KNEEL'); nogun((-.62, .5, 0), 8); civ('Business_Female_01', 'KNEEL', 0, .4); nogun((.42, .62, 0), -10); pose(AIM, 'ELITE'); stamp((.05, -1.0, 0), 4); done(); floor(); hdri(KR + '/h/garage.hdr', .5, 90); area((1.8, -2.6, 2.8), (0, 0, 1.2), 380, .8, (1, .5, .3)); area((-2.2, 2.6, 2.4), (0, .4, .8), 110, 1.3, (.88, .94, 1)); camera((-.15, 4.0, 1.3), (-.08, 0, .98), 40, 2.8, 3.5, 900, 600)
elif WHAT == 'sniper':
    done(); floor(); g = group(bolt()); g.location = (.05, .0, 1.0); g.rotation_euler = (0, rad(-3), rad(152)); props("wooden_military_crate", (0, .02, 0), 184, 1.05); props("wooden_military_crate", (.02, -.02, .48), 178, 1.0); props("ammo_box", (-.42, -.2, .945), 24, .8)
    hdri(KR + "/h/roof.hdr", .75, 120); area((-1.8, -1.4, 2.4), (0, 0, 1), 150, .7, (1, .70, .42)); area((1.4, 2.0, 2.2), (0, 0, 1), 60, 1.1, (.8, .9, 1)); camera((.12, 1.6, 1.4), (.02, 0, 1.03), 46, 2.4, 1.75, 900, 600)
elif WHAT == 'timed':
    runner('03', .1, -52); stamp((.35, .3, 0)); runner('04', .6, -52); stamp((-1.0, -1.3, 0)); done(); floor(); hdri(KR + '/h/tunnel.hdr', .7, 60); area((2.6, -2.2, 2.6), (0, 0, 1.2), 420, 1, (.55, .78, 1)); area((-2.4, 2.6, 2.4), (0, 0, 1.2), 140, 1.4, (1, .9, .78)); camera((-.2, 4.0, 1.15), (-.2, 0, 1.05), 38, 2.8, 3.8, 900, 600)
elif WHAT == 'stealth':
    pose(CUR['PEEK'], '03'); stamp((0, 0, 0), 6); done(); floor(); props('wooden_military_crate', (-.45, .52, 0), 4); props('wooden_military_crate', (.72, .56, 0), -3); props('wooden_military_crate', (.95, .5, .46), 8); hdri(KR + '/h/garage.hdr', .28, 90); area((-2.4, -1.8, 2.6), (0, 0, 1), 330, .7, (.35, .6, 1)); area((2, 2.8, 2.2), (0, 0, .9), 70, 1.1, (1, .86, .7)); camera((.2, 3.3, 1.15), (.12, 0, .92), 44, 2.4, 3.2, 900, 600)
elif WHAT == 'escort':
    runner('Medical_Female_01', .1, -58); nogun((-.15, .4, 0)); runner('03', .6, -58); stamp((1.05, -.7, 0)); done(); floor(); props('concrete_road_barrier', (-1.7, -.7, 0), 18); hdri(KR + '/h/burnt.hdr', 1, 200); area((2.6, -2.4, 3), (0, 0, 1.2), 330, 1, (1, .6, .3)); area((-2.4, 2.8, 2.6), (0, 0, 1.2), 130, 1.4, (.9, .95, 1)); camera((.15, 4.0, 1.25), (.1, 0, 1.03), 38, 2.8, 3.6, 900, 600)
elif WHAT == 'boss':
    pose(READY, 'ELITE'); stamp((0, .1, 0), 4); pose(AIM, '03'); stamp((-1.35, -1.5, 0), 12); pose(AIM, '03'); stamp((1.4, -1.6, 0), -12); done(); floor(); hdri(KR + '/h/depot.hdr', .3, 20); area((1.8, -2.4, 3), (0, 0, 1.4), 520, .9, (1, .2, .12)); area((-2.2, -2.2, 3), (0, 0, 1.4), 300, .9, (.4, .6, 1)); area((-1, 3.4, 2.4), (0, 0, 1.4), 85, 1.4, (1, .95, .9)); camera((0, 3.1, 1.2), (0, 0, 1.28), 38, 2.2, 2.9, 900, 600)
sc.render.filepath = OUTF; sc.render.image_settings.file_format = 'PNG'; bpy.ops.render.render(write_still=True); print('BRIEF', WHAT)
