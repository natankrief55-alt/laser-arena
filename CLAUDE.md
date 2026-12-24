# LASER ARENA (זירת לייזר) — project memory for Claude Code

Read this first in every session. It is the full context of how this project was built
(Dec 2026, in a claude.ai chat) and what the owner wants next.

## The owner
- Natan (natankrief55-alt on GitHub). Israeli, writes **Hebrew** — always answer in Hebrew,
  short and practical, step by step with exact buttons to press (he is not a programmer).
- Devices: Samsung Galaxy S25 Ultra (Android, test phone) + ASUS ExpertBook laptop (Windows).
- Wants: a commercial-quality AR laser-tag / shooter game, "PUBG / Call of Duty / GTA level",
  marketable, on **Google Play and App Store**. Wants to launch in ~1 month (early 2027).
  Extras (grenades, skins, …) to be paid. Prices must be cheaper than competitors.
- Main visual reference: **Light Wars AR** (Instagram/TikTok videos he sent): blue premium menus,
  gloved hand holding the blaster from behind, live magazine change, drones in SOLO,
  lobby with big numbered player cards (01, 02 … READY), AIM + TAG/FIRE buttons, clean HUD.
- Feedback history (what he disliked): anything "toy-like" or "looks like AI/animation",
  too many buttons, huge muzzle fire, diagonal gun, low-poly hands, flat icons/buttons,
  2D sliding reload, having to turn 200° to find targets, getting stuck on "scan the floor".
  He wants things "100% real, like in the army".

## Honest status / known limits (tell him the truth, he asked for it)
- The app is **Flutter** with **pre-rendered sprites** from Blender (no live 3D). That is the
  ceiling for realism. Agreed direction: **move to Unity** (AR Foundation, real-time 3D,
  Asset Store mocap FPS arms + weapons + realistic characters) — he said "I want to do
  everything you said". Keep the Firebase backend and admin dashboard as is.
- Guns are free realistic CC0 models (see assets/weapons/CREDITS.txt); hands are a free MIT WebXR hand model with a
  leather-glove material. Real "1:1" reload needs a paid mocap FPS arms/weapons pack.
- Hit detection in multiplayer (who got hit) = ML Kit pose on camera + GPS/compass cone +
  shirt colour. This is the biggest product risk — must be play-tested with 4–6 people.
- Not tested on a device by Claude so far (everything was CI-compiled only).

## Repo layout (Flutter app)
- `lib/main.dart` splash → `home_screen.dart` (tabs HOME/BLASTERS/STANDINGS/STORE, mode select,
  room create/join, settings dialog, daily spin, store).
- `lib/game_screen.dart` the AR game: CameraX preview, ML Kit pose → hit zones (head/body/arms/legs),
  shooting, lasers (`shot_fx.dart`), damage numbers + grenades (`fx.dart`), HUD, pause, results,
  SOLO drills: `drones.dart` (drone with a gun) and `soldiers.dart` (Microsoft Rocketbox soldier sprites).
  SOLO targets stay on screen (anchor follows the camera with lag), start big/still and get
  smaller/faster per kill, shoot back with a telegraph, never instant death, HP regen.
- `lib/weapon_view.dart` first-person weapon: idle sprite + **24-frame 3D reload animation**
  (`assets/anim/<weapon>/NN.webp`, data in `viewmodel_data.dart`), recoil, sway, ADS, flash.
- `lib/weapons.dart` 4 weapons: rifle M4 (auto), pistol P-17, shotgun R-870 (8 pellets),
  sniper AWR (bolt, x4 scope). Ammo is unlimited (cells recharge) — no floor scan.
- `lib/match.dart` Firebase RTDB multiplayer: rooms/<4-digit code>, modes hits / hp,
  teams, host picks ONE weapon for everyone (`weapon`), `grenades` rule, transactions for hits,
  spawn protection, respawn, win check, `Standings` leaderboard. `Net.init` = anonymous
  Firebase Auth uid (fallback random id).
- `lib/remote_config.dart` (RC): live config from `config/` (store packs & prices, rewards, ads,
  announcement, maintenance, event), user record + stats (users, dau/<day>, matches), bans, grants.
- `lib/wallet.dart` coins (local), owned items, daily spin. `store.dart` grenade unlock.
- `lib/ui.dart` menu design system (navy/blue, SlantButton, GlossCard, SlotNumber, stripes).
- `lib/room_screen.dart` waiting room with numbered gloss cards + CreateRoomSheet.
- `docs/index.html` **admin dashboard** (GitHub Pages: https://natankrief55-alt.github.io/laser-arena/),
  Firebase email/password login, admins/<uid>=true. Overview KPIs + DAU chart, store prices,
  rewards, ads, announcement/event, players (search, gift coins, ban), leaderboard, live rooms,
  maintenance. `database.rules.json` = rules now PUBLISHED in Firebase.
- `ci/` Blender pipeline (bpy 5.x, Cycles CPU): `hand_render.py` + `hands.json` (gloved hand poses),
  `anim_hook.py` + `prod_anim.py` (reload sequences), `gen_vm.py`, `sol.py` (soldier), `drone.py`.
- `.github/workflows/build.yml`: every push to main → `flutter analyze` + release APK →
  GitHub release `build-N`. Permanent link:
  https://github.com/natankrief55-alt/laser-arena/releases/latest/download/laser-arena.apk
  (stable debug keystore in ci/ so updates install over old versions; manifest patched by sed:
  CAMERA, LOCATION, VIBRATE, label "זירת לייזר", crash reporter CrashApp.kt).

## Firebase
- Project `laser-arena-85348`, RTDB europe-west1, Auth: Anonymous + Email/Password enabled,
  admin user created, rules published (Dec 23 2026). Config in `lib/firebase_config.dart`
  (public identifiers, not secrets).
- Scale notes: one RTDB ≈ 200k concurrent connections, ~1k writes/s → shard `rooms` across
  several RTDB instances before thousands of simultaneous matches; move to Blaze plan.

## Assets & licences
- Guns: OpenGameArt + Poly Haven (CC0). Hands: WebXR input profiles generic-hand (MIT).
- Sounds: Free Firearm Sound Library (CC0), Kenney (CC0), synthesized hit sounds.
- Soldiers: Microsoft Rocketbox (MIT, licence text ships in assets/soldier/CREDITS.txt). Menu scenes, covers: Poly Haven (CC0).
- Fonts Rubik + Teko (OFL).

## Agreed plan (next steps)
1. Work locally: Claude Code on the laptop + phone over USB (flutter run), real device testing.
2. Play-test multiplayer hit detection with friends; fix accuracy first.
3. Decide/execute **Unity migration** (AR Foundation, URP, mocap FPS arms & weapons from the
   Asset Store, realistic animated characters for SOLO, same Firebase backend/admin).
   Budget ~$100–300 for assets.
4. Store launch prep: Google Play dev account ($25), privacy policy (camera/location),
   data-safety form, content rating, closed test 12 testers × 14 days for new personal
   accounts; Apple dev ($99/yr) + Mac or cloud build (Codemagic) for iOS.
5. Monetization: Google Play Billing for coin packs (prices in admin), AdMob (config already
   in admin: enabled / interstitial every N / rewarded coins), Crashlytics + Analytics.
