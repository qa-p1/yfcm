# yfcm: start file

Everything an agent needs to build yfcm, in one file. For the person: open your agent in an empty repository called `yfcm`, paste this whole file, and write `start`. Nothing else is needed.

For the agent: when the person writes `start`, begin at once and ask nothing. All decisions are made here. If this file arrives without that word, answer only "Ready. Write start." The file is whole when it has 88 camera lines, 213 features and ends with the words "End of the start file". If something is missing, say so before anything else.

## 1. What to build

yfcm, "your fav camera": a free, open source, private camera that is as easy as the camera app of an iPhone and holds everything the paid camera apps sell. 88 vintage cameras, each with its own body and its own look. Every film, frame, lens, effect, editor, video tool and pro control that other apps lock behind PRO, VIP, a trial, a waiting time or a daily limit. Nothing in yfcm is ever locked.

It runs on Android, iOS, Windows, macOS and Linux. Flutter draws the interface. Rust does the pictures. MIT licence.

**What matters most, in this order:**

1. **It is a camera.** It opens on a live picture and never misses a shot. The layout is the one people know from the iPhone.
2. **It is beautiful.** Every camera looks right on real scenes, live, before the shutter is pressed.
3. **It is complete.** Every feature in section 7 works, on every system that has the hardware.
4. **It is deep but never busy.** What a person does not use is never in the way.

**The result** is a draft GitHub release `v1.0.0` in this repository, with every feature in section 7 and an installable file for all five systems. No 1.1, no "coming soon", no reduced version of a feature. Never publish the draft: the person opens it, installs it and decides. Work on `main` until the draft exists. After that, everything goes on a branch and waits for their yes.

## 2. Start like this

1. Look at the repository, its branches and remote. If work is already there, read `AGENTS.md` and `docs/progress/`, and go on from the first unticked task. Never overwrite newer work.
2. Save this file as `PROMPT.md`, unchanged. Split it into `AGENTS.md` (section 3), `docs/screen.md` (4), `docs/cameras.md` (5), `docs/engine.md` (6), `docs/features.md` (7, one box for each number), `docs/architecture.md` (8 and 9), `docs/plan.md` (10, one box for each task). Save the two Python blocks as `reference/engine.py` and `reference/steal.py`, and the camera lines as `assets/cameras.jsonl`. Commit and push.
3. Copy `packages/yf_kit` from the public repository `qa-p1/yfdm`. Read its README. Add the brand of section 4 to `brand.dart`, run its tests, then `dart run tool/kit.dart stamp`. Change nothing else in the kit, and push nothing to yfdm.
4. Read `AGENTS.md`, the build workflow and `linux/`, `windows/` packaging of `qa-p1/yfdm`, and `.github/workflows/build.yml` of `qa-p1/yfgo`. yfcm is built, packed and released the same way.
5. Work through section 10 in order.

**If you can run helpers:** do group F yourself. Then give each helper one group, on its own branch, with only the folders of that group. You own architecture, shared files, merging, documents and the last check. A helper hands back tests that pass, not promises.

**Learn from yfgo.** It was asked for 272 features at once and stopped at 86 finished ones, and no build had ever been opened on a phone. So here: the order in section 10 is strict, a phone build comes out of every checkpoint, and a box is ticked only for something that was seen working.

## 3. Rules that never bend

1. **Never miss a shot.** Nothing stands between opening the app and the shutter: no welcome pages, no tips over the picture, no wait. A picture is safe on the disk before anything is done to it. Killing the app in the middle of a save loses nothing.
2. **What you see is what you get.** The live picture and the saved one come out of the same engine with the same numbers.
3. **Nothing locked.** No PRO, badge, trial, limit, waiting, watermark, ad, donation screen or rating request. No feature flag that hides something for money. A roll with 24 shots or a photo that develops tomorrow exists only as a game the person turns on. The word "premium" does not exist in the code.
4. **The original is never touched.** A shot is the original file plus a small recipe. Every look, frame and edit can be changed or removed years later.
5. **Private.** No account, server, analytics, crash upload or tracking. yfcm works in flight mode, all of it. It never connects to anything by itself. Checking for an update is a button, and talking to another own device happens only on the local network, after the person starts it. Place data is written only when the person turns it on.
6. **Our own cameras.** Bodies, names, icons and sample pictures are original. No brand names, model names, logos, film brand names or copied designs of real cameras or other apps, not in the app, the code or the store text. "In the manner of a 2005 compact" is fine. A copy of one is not.
7. **No dead buttons.** Every control works. What this device cannot do is hidden, or says why in one short sentence.
8. **Never pretend.** Do not write that something was tried when it was not. Do not tick a box because the code exists. A photo is never changed by invented detail: no generated faces, skies or objects.
9. **Free parts only.** No paid service, no key, no paid developer account. Every library must be free to use in an MIT app. No GPL code copied or linked. Write each licence into `THIRD_PARTY_NOTICES.md`.
10. **Leave the machine alone.** Never edit shell profiles, PATH, system or global settings. Everything the build needs stays inside the project folder.

**How to work**

- Tasks in plan order. Test first: write it, see it fail, make it pass.
- One commit for each task, in Conventional Commits form, pushed at once. Never sit on work that is good.
- After each task tick its box and its features, and add to `docs/progress/<group>.md`: task, commit, test output, measured numbers, what the next person must know.
- Something here does not work? Write what you saw in `docs/findings.md`, take the closest way that works inside these rules, and go on. Do not stop to ask.
- No device at hand: finish the code, test the rest with the fake camera (section 8), and write the exact steps into `docs/device-tests.md`.
- See a way to make a feature nicer inside these rules? Do it and note it.

**Code**

- Dart: `flutter_lints`, `dart format` at width 120, Riverpod 3 without code generation, `go_router`. Widgets read state and send intents. No logic in widgets.
- Rust: `cargo fmt`, `cargo clippy -- -D warnings`, no `unwrap` or `expect` outside tests, a one-line `SAFETY:` comment on each `unsafe` block.
- Swift and Kotlin only for what the system gives only there: camera, photos, buttons, lock screen, widgets.
- Colours, type, sizes, icons and components come from `yf_kit`. The camera page and the bodies have their own colours, kept in one file each.
- Errors reach the screen as a short plain sentence with a way out. Never the text of an exception.
- Words on screen: sentence case, short, plain. App names in lowercase.

**Documents:** no tables, no emojis, no em dashes, calm words, one `#` title, then a line that says what the document is for. README order: icon 96 px, `# yfcm`, one bold sentence, what it does, get it, how it works, privacy, build it, where things are, the yf series, licence. `CHANGELOG.md` newest first.

**Before every commit**

```sh
dart format --set-exit-if-changed lib test tool
flutter analyze --no-fatal-infos
flutter test
dart run packages/yf_kit/tool/kit.dart check
cargo fmt --manifest-path rust/Cargo.toml --all --check
cargo clippy --manifest-path rust/Cargo.toml --all-targets -- -D warnings
cargo test --manifest-path rust/Cargo.toml
```

## 4. The screen

**The layout is the one of the camera app on a current iPhone.** Somebody who has only used that one takes a picture, changes the lens, films, and finds the last photo without looking for anything. Do not invent a new layout. If you can see the camera app of iOS 26 or 27 on a device or in pictures, compare side by side and match distances, sizes and movement. Use our own icons (Phosphor, from the kit), not Apple's artwork.

**The camera page, phone upright, from top to bottom.** The ground is always black, in light and dark.

- **Top bar.** Up to five small controls of the person's choice, set apart for photo and video. At first: flash on the left, the state of the shot in the middle (size, light, timer, only what differs from normal), live photo on the right. Holding the bar lets people change it.
- **The picture.** Full width, 4:3 upright at first. Tap sets focus and light, sliding up and down beside the box changes the light, holding locks both.
- **Lens buttons.** A glass capsule at the lower edge of the picture: `.5`, `1`, `2`, `5`, only lenses the phone has. Holding one opens the round zoom dial. Pinching zooms.
- **The shutter row.** Five things: last photo at the far left, the camera button, the shutter in the middle, the controls button, turn around at the far right. The middle one is 76 px, the others 48.
- **The mode strip.** A glass capsule under the shutter: `video` and `photo` first. Pulling it shows the rest: slow, time lapse, portrait, long, booth, wide. Swiping over the picture changes the mode too.

**The camera button** is the only new thing on the page. It shows a small drawing of the camera in use. Tap opens the camera shelf. Hold and slide goes through the favourites, with the live picture changing under the finger. The controls button, or a pull upwards on the picture, opens the controls as a glass panel over the lower part: flash, live, timer, light, frame, size, style, night, stamp, grid, and every pro control. Each is one tap, and the picture stays visible.

**The camera shelf** is a sheet that follows the finger, with the picture still live behind it. Three pages in one switch: cameras, frames, yours. On top a row of favourites, each a drawing with its name under it. Then one large card for each camera: its drawing, a sample picture, name, kind and year, one sentence, and one button, "Use". Search and groups on top. A tap on a card grows it into a page: the body large, five samples to swipe, a heart, everything it can do, its own settings. There is never a price and never a lock.

**Body view** is a switch in the controls, off at first. Then the whole page becomes the back of the camera in use: its screen or finder with the live picture, its shutter, dials, flash switch and lever, all working. This is what other apps sell as skins. The normal layout stays the normal one.

**The roll** opens from the last photo, by growing out of it. One photo, black ground, swipe sideways. Below: share, heart, edit, details, delete. Edit opens the same shelf and controls on the photo, with the negative behind it. The grid of all photos is one pinch away.

**On a computer and in landscape** the shutter row stands on the right, the shelf is a panel on the left, and keys do everything: space shoots, arrows change the camera, 1 to 9 the favourites, E edits.

**The look around the camera page** comes from `yf_kit`: glass surfaces, 16 px corners, calm cards, one strong button. Movement: what a finger moves follows it exactly, then goes on with the same speed on a spring (`mass 1, stiffness 195, damping 20.9`). Things grow out of what was tapped. Buttons shrink to 0.94 when pressed. Numbers roll. A new look runs over the live picture in 300 ms. No tilting on movement. No sounds for taps. With reduced motion everything fades in 120 ms.

**Every screen** works at 320 px wide and at 1.6 times text size, has names for screen readers, nothing to tap under 44 px, a button or key for each gesture, and states for empty, no permission, camera in use by another app, and disk full.

**The brand,** called safelight after the lamp in a darkroom. Add it to `YfBrand` as `yfcm`:

- **Light:** bg `#F3ECEA`, surface `#FFFFFF`, raised `#F9F4F2`, ink `#21110E`, inkSoft `#665049`, inkFaint `#A38D86`, line `#E6D8D3`, accent `#CF3417`, onAccent `#FFFFFF`, accentSoft `#FFE0D8`, accentText `#A3260E`, warn `#7A5200`, warnSoft `#FBEBC8`.
- **Dark:** bg `#120C0A`, surface `#1D1512`, raised `#2A1F1B`, ink `#F8EEEA`, inkSoft `#C4AEA6`, inkFaint `#80695F`, line `#40302A`, accent `#FF7A5C`, onAccent `#360C02`, accentSoft `#542216`, accentText `#FFB5A2`, warn `#F5C451`, warnSoft `#40310F`.
- **Icon:** a lens seen from the front as three rings, with one small red lamp glowing in the glass. Flat, readable at 16 px. Make it as SVG, and all sizes from it.

## 5. The cameras

One line for each camera, 88 in all. This is the content of `assets/cameras.jsonl`, and the app reads it. A new camera is a new line and nothing else. The numbers were rendered on real scenes and compared with each other, so begin with them exactly as they are.

**The keys**

- `body`: shape, material, main colour, second colour, and what makes it special.
- `p`: the look. What is missing is 0, or 100 for `sat` and `hi`, or 1 for `gam`. Section 6 says what each number does.
- `flash`: what its flash is like. `hard` is a small lamp close to the lens: bright middle, dark ground, sharp shadow. `soft` is wide. `colour` has red, yellow, blue and green glass in front. `screen` lights the display. `lamp` stays on while filming.
- `stamp`: the colour of its date. `tape` is the white text of a video recorder, with REC, counter and battery.
- `frame`, `aspect`, `lens`, `mode`, `fps`: its paper or film edge, shape, front glass, way of shooting and speed.

```jsonl
{"id":"ruby","name":"ruby","group":"compact","year":2010,"note":"Rich colour and hard contrast, loves flash. Parties and night.","body":["compact","gloss","#A81C20","#D9DADC","ribbed back, big round shutter, chrome edge"],"p":{"con":95,"sat":128,"temp":8,"hl":[8,18],"sh":[4,-14],"sharp":45,"cn":22,"grain":18,"vig":30,"px":2600,"dust":22,"glow":20},"flash":"hard","stamp":"orange"}
{"id":"frost","name":"frost","group":"compact","year":2007,"note":"Clean, crisp and a little cool. Every day and streets.","body":["slider","brushed","#D5D8DC","#8E949B","cover that slides open, hidden lens corner"],"p":{"con":60,"sat":106,"temp":-14,"hl":[-6,-6],"blue":[-4,14],"sharp":62,"cn":14,"grain":8,"vig":12,"px":2600},"flash":"soft","stamp":"white"}
{"id":"peach","name":"peach","group":"compact","year":2008,"note":"Creamy warm skin and peach highlights. People.","body":["compact","steel","#CFCBC5","#3A3A3C","rounded steel shell, ring round the lens"],"p":{"con":45,"sat":112,"temp":20,"red":[8,10],"hl":[20,30],"sh":[4,0],"sharp":38,"cn":16,"grain":10,"glow":28,"vig":14,"px":2600},"flash":"hard","stamp":"orange"}
{"id":"lagoon","name":"lagoon","group":"compact","year":2011,"note":"Smooth, light and clean. Beach and sky.","body":["zoom","gloss","#1F9A9A","#E7E9EA","long zoom barrel, teal shell"],"p":{"con":22,"sat":112,"gam":0.88,"temp":-6,"blue":[-14,18],"green":[12,6],"hl":[-8,2],"sharp":20,"cn":8,"grain":5,"glow":22,"px":3000},"flash":"soft","stamp":"white"}
{"id":"pebble","name":"pebble","group":"compact","year":2000,"note":"Two megapixels, fine lines and soft greens. The first digital years.","body":["upright","satin","#D9DADA","#6F8F7F","tall body, round side dial, small green screen"],"p":{"con":30,"sat":88,"temp":-4,"green":[6,-8],"mid":[-8,6],"sharp":70,"cn":30,"grain":14,"scan":26,"px":900},"flash":"hard","stamp":"green"}
{"id":"orchid","name":"orchid","group":"compact","year":2010,"note":"Grey pink and faded, with a little dust. Soft light.","body":["slider","brushed","#C9BFC3","#E3A9BC","slides up like a phone, pink key pad"],"p":{"con":5,"sat":62,"lo":8,"hi":96,"tint":16,"sh":[26,-10],"mid":[20,-4],"hl":[10,2],"sharp":22,"cn":18,"grain":20,"glow":34,"dust":26,"px":1800},"flash":"soft","stamp":"pink"}
{"id":"lilac","name":"lilac","group":"compact","year":2006,"note":"Pink and violet haze, best with flash. Dreamy portraits.","body":["compact","pearl","#BFA9D6","#F2E9F7","pearl shell, heart shaped menu key"],"p":{"con":28,"sat":104,"tint":22,"sh":[24,-34],"mid":[16,-16],"hl":[18,-2],"glow":62,"mist":26,"sharp":18,"cn":16,"grain":10,"px":2200},"flash":"soft","stamp":"pink"}
{"id":"skyline","name":"skyline","group":"compact","year":2005,"note":"Cold blue with colour edges and a slight blur. City at night.","body":["card","brushed","#8FA3B8","#1D2A38","thin as a card, square lens window"],"p":{"con":48,"sat":88,"temp":-34,"sh":[-10,-30],"hl":[-10,-8],"split":42,"soft":20,"sharp":30,"cn":24,"grain":12,"vig":18,"px":2000},"flash":"hard","stamp":"white"}
{"id":"fern","name":"fern","group":"compact","year":2003,"note":"Deep greens and signal reds. Gardens and food.","body":["compact","satin","#B9BEC1","#2D6B4A","sliding front, vertical grip"],"p":{"con":55,"sat":122,"green":[16,26],"red":[-6,24],"blue":[8,-8],"hl":[2,10],"sharp":50,"cn":16,"grain":10,"vig":12,"px":2300},"flash":"hard","stamp":"orange"}
{"id":"brick","name":"brick","group":"compact","year":2006,"note":"Golden sun colours from a chunky camera with two batteries.","body":["chunky","plastic","#C7C3BB","#55514C","thick grip, mode dial, optical finder"],"p":{"con":50,"sat":110,"temp":30,"hl":[10,38],"sh":[-4,-12],"green":[-14,0],"sharp":48,"cn":26,"grain":16,"vig":18,"px":2400},"flash":"hard","stamp":"orange"}
{"id":"mint","name":"mint","group":"compact","year":2002,"note":"Neutral with a touch of green. Quiet days.","body":["swivel","satin","#C9D6CF","#3F5A50","lens that turns to face you"],"p":{"con":18,"sat":82,"tint":-24,"mid":[-14,6],"sh":[-12,-6],"hl":[-4,10],"sharp":34,"cn":22,"grain":12,"px":1600},"flash":"soft","stamp":"green"}
{"id":"tide","name":"tide","group":"compact","year":2012,"note":"Waterproof blue and cyan with punch. Sea and pool.","body":["tough","rubber","#1766A6","#F0B429","screws on the corners, thick glass"],"p":{"con":62,"sat":126,"temp":-18,"blue":[-20,22],"sh":[-26,-20],"hl":[-10,0],"sharp":46,"cn":12,"grain":6,"vig":16,"px":2600},"flash":"hard","stamp":"white"}
{"id":"barrel","name":"barrel","group":"compact","year":2002,"note":"Big glass, dark blacks, precise colour. Architecture.","body":["bridge","metal","#A9ADB3","#17181A","huge lens tube, body hangs beside it"],"p":{"con":85,"sat":98,"temp":-6,"lo":0,"sh":[-4,-10],"sharp":70,"cn":10,"grain":8,"vig":10,"px":2300},"flash":"hard","stamp":"white"}
{"id":"honey","name":"honey","group":"compact","year":2009,"note":"Warm pink haze and glow. Cafés and evenings.","body":["compact","gloss","#E8B796","#FFFFFF","round corners, honey coloured shell"],"p":{"con":8,"sat":96,"lo":5,"temp":26,"tint":10,"mid":[14,12],"hl":[16,20],"glow":70,"mist":40,"sharp":14,"cn":12,"grain":10,"px":2000},"flash":"soft","stamp":"orange"}
{"id":"alley","name":"alley","group":"compact","year":2013,"note":"Dense positive colour with heavy shadows. Street.","body":["flat","matte","#1B1C1E","#77797D","small black body, no zoom, finger grip"],"p":{"con":110,"sat":92,"gam":1.12,"temp":4,"sh":[-8,-8],"hl":[4,14],"blue":[10,-18],"red":[0,12],"sharp":42,"grain":34,"gs":11,"vig":34},"flash":"hard"}
{"id":"sherbet","name":"sherbet","group":"compact","year":2004,"note":"Light pastel colours that never get dark. Summer clothes.","body":["card","pearl","#F2C9B8","#9DD6C8","thin pastel shell in two colours"],"p":{"con":-10,"sat":84,"lo":11,"gam":0.86,"mid":[8,2],"hl":[4,12],"sh":[-6,-14],"glow":30,"sharp":22,"cn":10,"grain":6,"px":2200},"flash":"soft","stamp":"pink"}
{"id":"slide","name":"slide 05","group":"phone","year":2005,"note":"Very low resolution, cool pink and glowing. Mirror selfies.","body":["phone slider","gloss","#2A2A30","#F28DB2","slides up, round key pad"],"p":{"con":36,"sat":86,"tint":24,"temp":-14,"mid":[14,-14],"glow":56,"sharp":80,"cn":40,"px":640},"flash":"none","stamp":"white"}
{"id":"flip","name":"flip 04","group":"phone","year":2004,"note":"A phone that folds. Washed colours, hard edges.","body":["phone flip","satin","#B7BAC2","#2F4BA0","folds open, tiny outside screen"],"p":{"con":20,"sat":64,"lo":7,"temp":-10,"mid":[-6,-8],"sharp":95,"cn":46,"px":480},"flash":"none"}
{"id":"first","name":"first touch","group":"phone","year":2008,"note":"The first big touch screens: soft, brown and honest.","body":["phone bar","gloss","#101114","#C6C8CC","one round button"],"p":{"con":34,"sat":78,"temp":16,"mid":[4,14],"sh":[6,6],"soft":26,"cn":26,"grain":8,"vig":26,"px":1200},"flash":"none"}
{"id":"keys","name":"keys","group":"phone","year":2009,"note":"Yellow light and mushy shadows from a phone with keys.","body":["phone keys","matte","#17181B","#8D9198","full keyboard, track ball"],"p":{"con":26,"sat":74,"temp":34,"lo":5,"mid":[-4,22],"soft":22,"sharp":40,"cn":44,"px":900},"flash":"hard"}
{"id":"selfie","name":"selfie 14","group":"phone","year":2014,"note":"Bright, blurred and flattering front camera.","body":["phone bar","pearl","#F3E7DF","#D9A78B","rose metal edge"],"p":{"con":-8,"sat":98,"gam":0.82,"temp":8,"hl":[10,4],"mist":52,"glow":46,"soft":16,"px":1400},"flash":"screen"}
{"id":"webcam","name":"webcam 03","group":"phone","year":2003,"note":"Thirty shades of grey green, blocky and late.","body":["ball","plastic","#D8D9DB","#4A7BD0","a ball on a clip with a cable"],"p":{"con":18,"sat":56,"lo":9,"tint":-22,"mid":[-14,8],"sharp":60,"cn":62,"px":320,"scan":14},"flash":"none"}
{"id":"pocket4","name":"pocket 4","group":"phone","year":1998,"note":"Four greens and nothing else.","body":["handheld","plastic","#4E8C94","#F2C230","round pad, two long keys, camera on top"],"p":{"con":70,"mono":1,"sharp":90,"px":176,"pal":4,"hard":1,"hl":[-60,120],"mid":[-55,75],"sh":[-30,30]},"flash":"none"}
{"id":"pix","name":"pix 64","group":"phone","year":1994,"note":"Big pixels and few colours, like an old game.","body":["handheld","gloss","#D9573F","#F4EFE6","wide body, round pad, four small keys"],"p":{"con":60,"sat":150,"sharp":60,"px":170,"pal":5,"hard":1},"flash":"none"}
{"id":"sunday","name":"sunday","group":"disposable","year":1998,"note":"The classic holiday camera. Warm, grainy, always good.","body":["box","card","#F3B61F","#D2342B","cardboard wrap, thumb wheel"],"p":{"con":46,"sat":112,"temp":20,"lo":6,"hl":[8,34],"sh":[-12,-10],"green":[-10,-4],"soft":12,"grain":46,"gs":14,"vig":40,"halo":30,"ca":30},"flash":"hard","stamp":"orange"}
{"id":"party","name":"after party","group":"disposable","year":2001,"note":"Flash in the face, green shadows, black corners.","body":["box","card","#1E7F5C","#F4F1E8","flash switch, paper wrap"],"p":{"con":92,"sat":104,"sh":[-34,10],"mid":[-8,4],"hl":[10,14],"grain":56,"gs":14,"vig":62,"halo":34,"soft":10,"ca":26},"flash":"hard","stamp":"orange"}
{"id":"splash","name":"splash","group":"disposable","year":1999,"note":"Under water: cyan, soft and full of light.","body":["case","clear","#35B6D6","#F7D23E","clear case, big lever, wrist band"],"p":{"con":24,"sat":94,"temp":-46,"tint":-12,"lo":7,"sh":[-30,-26],"mid":[-20,-14],"glow":50,"mist":28,"soft":22,"grain":38,"vig":32},"flash":"none"}
{"id":"expired","name":"expired","group":"disposable","year":1996,"note":"Film from the back of a drawer. Purple shadows, strange skies.","body":["box","card","#8A5A83","#E9D9B8","faded print, torn corner"],"p":{"con":-6,"sat":74,"lo":15,"hi":94,"sh":[44,-26],"mid":[18,2],"hl":[-4,26],"green":[-24,-28],"grain":70,"gs":18,"vig":30,"leak":24,"dust":22},"flash":"hard","stamp":"orange"}
{"id":"plum","name":"plum","group":"toy","year":1982,"note":"Plastic lens, loud colours, dark tunnel edges.","body":["toy","plastic","#1D1E22","#D94F70","light plastic box, simple dial"],"p":{"con":88,"sat":142,"temp":6,"sh":[8,-34],"hl":[-6,40],"soft":26,"vig":88,"ca":70,"grain":30,"gs":14,"leak":14},"flash":"colour","aspect":"1:1"}
{"id":"biscuit","name":"biscuit","group":"toy","year":1995,"note":"Baked warm brown, made for food and tables.","body":["toy","plastic","#C98B4C","#F6EAD7","round biscuit shape, one button"],"p":{"con":22,"sat":88,"temp":38,"lo":9,"mid":[8,28],"sh":[12,12],"hl":[4,26],"green":[-22,-18],"soft":14,"grain":48,"gs":16,"vig":34},"flash":"soft","stamp":"orange"}
{"id":"leaky","name":"leaky","group":"toy","year":1979,"note":"The back never closes right. Light runs in every time.","body":["toy","plastic","#D7472F","#111214","tape on the hinge"],"p":{"con":36,"sat":108,"temp":14,"lo":6,"hl":[10,24],"soft":16,"grain":40,"gs":14,"vig":30,"leak":95},"flash":"hard"}
{"id":"holes","name":"holes","group":"toy","year":1988,"note":"The picture runs over the holes of the film.","body":["toy","metal","#C4C6C9","#2B2C2F","wind lever, open back"],"p":{"con":30,"sat":122,"temp":24,"lo":4,"hl":[2,20],"sh":[14,-24],"grain":42,"gs":14,"vig":26,"leak":16},"flash":"none","frame":"film holes","aspect":"16:9"}
{"id":"ember","name":"ember","group":"toy","year":1990,"note":"Film put in backwards: red, orange and gold.","body":["toy","plastic","#B23A12","#F2A33A","warm orange shell"],"p":{"con":62,"sat":46,"temp":95,"tint":20,"sh":[66,20],"mid":[54,64],"hl":[20,96],"blue":[0,-90],"green":[-50,-50],"grain":44,"gs":14,"vig":36},"flash":"none"}
{"id":"cross","name":"cross","group":"toy","year":1994,"note":"Slide film in the wrong bath. Yellow light, blue green dark.","body":["compact35","plastic","#24262B","#7BC043","small black body, clam cover"],"p":{"con":112,"sat":126,"sh":[-34,-46],"mid":[-14,10],"hl":[-14,62],"grain":34,"gs":12,"vig":48},"flash":"hard"}
{"id":"marigold","name":"marigold","group":"film","year":1986,"note":"The yellow box look: golden, friendly, a little grain.","body":["slr","leather","#1C1C1D","#C9CBCE","silver top, black leather"],"p":{"con":36,"sat":108,"temp":14,"hl":[4,34],"sh":[-8,-8],"green":[-12,-6],"red":[4,8],"grain":34,"gs":12,"halo":26,"vig":14},"flash":"soft"}
{"id":"linen","name":"linen","group":"film","year":1998,"note":"Soft, pale and kind to skin. Weddings.","body":["slr","leather","#D8CBB8","#EDEDED","cream leather, silver top"],"p":{"con":-6,"sat":80,"gam":0.86,"lo":6,"temp":8,"mid":[6,8],"hl":[6,14],"green":[8,-24],"blue":[-10,-20],"grain":22,"gs":11,"glow":18,"halo":14},"flash":"soft"}
{"id":"poppy","name":"poppy","group":"film","year":2008,"note":"The most colour a negative can give. Travel.","body":["slr","leather","#7D1518","#E3E4E6","red leather, silver top"],"p":{"con":66,"sat":136,"red":[-4,18],"blue":[4,14],"hl":[6,12],"sh":[-2,-12],"grain":16,"gs":9,"halo":16,"vig":10},"flash":"none"}
{"id":"meadow","name":"meadow","group":"film","year":1998,"note":"Cool greens and clean whites. Outside.","body":["compact35","plastic","#2E5E4E","#EDEFF0","pocket size, green shell"],"p":{"con":42,"sat":100,"tint":-14,"green":[18,16],"mid":[-10,0],"sh":[-18,-10],"hl":[-2,10],"grain":34,"gs":12,"vig":14},"flash":"hard"}
{"id":"neon","name":"neon night","group":"film","year":2012,"note":"Cinema film for lamps: teal night, red rings round every light.","body":["cine35","metal","#23252A","#E2432E","black metal, red dot over the lens"],"p":{"con":52,"sat":106,"temp":-30,"sh":[-30,-30],"mid":[-8,-10],"hl":[16,22],"halo":120,"glow":26,"grain":44,"gs":13,"vig":16},"flash":"none"}
{"id":"matinee","name":"matinee","group":"film","year":2004,"note":"Daylight cinema film. Wide range, teal and warm skin.","body":["cine35","metal","#3A3C40","#C9A25B","brass ring, dark body"],"p":{"con":14,"sat":88,"lo":4,"sh":[-22,-18],"mid":[0,4],"hl":[10,22],"blue":[-12,-12],"halo":44,"grain":26,"gs":11},"flash":"none","aspect":"2.39"}
{"id":"postcard","name":"postcard","group":"film","year":1964,"note":"Old slide film: deep reds, blue skies, dark edges.","body":["rangefinder","metal","#B9A987","#5C2E1E","brown leather, brass worn at the corners"],"p":{"con":72,"sat":112,"temp":8,"red":[-6,34],"blue":[6,10],"green":[10,-22],"sh":[12,-4],"hl":[6,26],"grain":18,"gs":9,"vig":20,"dust":8},"flash":"none"}
{"id":"velour","name":"velour","group":"film","year":1990,"note":"Slide film for mountains. Greens and sunsets at full power.","body":["slr","leather","#101113","#4A4C50","all black, big prism"],"p":{"con":98,"sat":146,"green":[8,22],"blue":[6,18],"red":[0,10],"sh":[8,-22],"grain":8,"gs":8,"vig":14},"flash":"none"}
{"id":"harbour","name":"harbour","group":"film","year":1955,"note":"Muted, heavy and calm, like a magazine page.","body":["rangefinder","leather","#1E2A35","#CFD1D3","blue black leather"],"p":{"con":62,"sat":68,"temp":-4,"blue":[-10,-20],"red":[4,-6],"green":[-8,-26],"sh":[-8,-8],"hl":[2,14],"grain":22,"gs":10,"vig":12},"flash":"none"}
{"id":"atelier","name":"atelier","group":"film","year":1999,"note":"Amber light and green grey shadows with hard steps.","body":["compact35","metal","#8E8A80","#1E1E1F","titanium, lens cover"],"p":{"con":74,"sat":84,"temp":10,"sh":[-20,6],"mid":[0,14],"hl":[14,34],"blue":[-22,-30],"grain":30,"gs":12,"vig":14},"flash":"hard"}
{"id":"oak","name":"oak","group":"film","year":1984,"note":"Quiet, timeless tones from a camera made by hand.","body":["rangefinder","leather","#151515","#D2D3D5","small finder windows, red wax seal"],"p":{"con":30,"sat":86,"temp":6,"lo":3,"sh":[4,-6],"hl":[6,18],"blue":[-6,-14],"grain":26,"gs":11,"halo":20,"vig":18},"flash":"none"}
{"id":"titan","name":"titan","group":"film","year":1993,"note":"A tiny sharp lens and a cruel little flash. Fashion.","body":["compact35","metal","#A8A294","#161617","titanium shell, tiny lens"],"p":{"con":94,"sat":88,"gam":1.06,"temp":4,"sh":[-12,2],"hl":[8,10],"grain":30,"gs":11,"vig":30,"sharp":26,"halo":14},"flash":"hard","stamp":"orange"}
{"id":"drain","name":"drain","group":"film","year":1996,"note":"The silver stays in. Grey, hard and serious.","body":["cine35","metal","#6A6D72","#111111","steel body, matte box"],"p":{"con":118,"sat":34,"temp":-8,"sh":[-8,-10],"hl":[-2,8],"grain":48,"gs":12,"vig":18},"flash":"none"}
{"id":"mono35","name":"chalk","group":"film","year":2001,"note":"Overexposed on purpose. White skin, pale mint shade.","body":["compact35","plastic","#F1F1EF","#9FC7BD","white shell"],"p":{"con":-14,"sat":70,"ev":0.9,"lo":8,"gam":0.9,"sh":[-24,-4],"mid":[-6,2],"hl":[6,10],"grain":26,"gs":11,"glow":30},"flash":"soft"}
{"id":"square","name":"square six","group":"medium","year":1962,"note":"Six by six: calm colour, deep shape.","body":["tlr","leather","#1A1A1B","#C8CACD","two lenses, look down into it"],"p":{"con":14,"sat":88,"gam":0.93,"lo":4,"temp":2,"mid":[4,7],"sh":[2,-8],"hl":[4,10],"grain":12,"gs":8,"vig":22,"glow":12},"flash":"none","aspect":"1:1"}
{"id":"north","name":"north","group":"medium","year":1978,"note":"Natural colour and rich dark parts. Cloudy days.","body":["cube","leather","#202226","#BFC2C6","cube body, film back, waist finder"],"p":{"con":48,"sat":90,"temp":-10,"sh":[-6,-16],"hl":[0,4],"blue":[-4,8],"grain":8,"gs":7,"vig":10,"sharp":18},"flash":"none","aspect":"1:1"}
{"id":"wide","name":"wide 65","group":"medium","year":1998,"note":"Two pictures wide. Land and long streets.","body":["panorama","metal","#2A2B2E","#9D7C4C","very wide body, finder on top"],"p":{"con":44,"sat":124,"temp":10,"blue":[-12,20],"green":[6,8],"hl":[4,16],"sh":[-8,-10],"grain":18,"gs":9,"vig":34,"halo":18},"flash":"none","aspect":"65:24"}
{"id":"plate","name":"plate 1860","group":"medium","year":1860,"note":"Silver on tin: pale eyes, dark skin, broken edges.","body":["view","wood","#6B3F22","#B08B4F","bellows, brass lens, tripod"],"p":{"con":66,"mono":1,"mw":[2,28,70],"lo":7,"hi":88,"sh":[6,8],"mid":[4,16],"hl":[2,18],"soft":20,"vig":74,"dust":44,"scr":26,"grain":20,"gs":22},"flash":"none","frame":"plate","aspect":"4:5"}
{"id":"petal","name":"petal 1907","group":"medium","year":1907,"note":"The first colour: dots of starch, soft as a painting.","body":["view","wood","#8A5B34","#D9C28E","folding, red bellows"],"p":{"con":10,"sat":70,"lo":10,"hi":90,"temp":16,"mid":[10,16],"sh":[6,-10],"hl":[4,20],"cn":95,"grain":40,"gs":20,"soft":30,"vig":44},"flash":"none","aspect":"4:5"}
{"id":"snap","name":"snap square","group":"instant","year":2017,"note":"Fresh instant film: soft contrast, blue shade.","body":["instant","plastic","#F4F4F2","#F2A7B5","round, big flash, film slot"],"p":{"con":24,"sat":88,"lo":9,"hi":97,"temp":-4,"sh":[-14,-20],"hl":[4,8],"soft":14,"grain":14,"gs":14,"vig":24,"glow":16},"flash":"soft","frame":"instant square","aspect":"1:1"}
{"id":"mini","name":"snap mini","group":"instant","year":1999,"note":"Small, bright and sweet. Friends.","body":["instant","plastic","#A9D6E5","#FFFFFF","bubble shape, lens ring turns on"],"p":{"con":34,"sat":96,"gam":0.9,"lo":8,"temp":4,"sh":[-10,-16],"hl":[8,8],"soft":18,"grain":14,"gs":15,"vig":20},"flash":"hard","frame":"instant mini","aspect":"3:4"}
{"id":"broad","name":"snap wide","group":"instant","year":1999,"note":"The same film, twice as wide. Groups.","body":["instant wide","plastic","#2B2D31","#B8BABD","wide mouth for the film"],"p":{"con":30,"sat":90,"lo":8,"temp":-6,"sh":[-16,-12],"hl":[2,12],"soft":12,"grain":12,"gs":13,"vig":26},"flash":"hard","frame":"instant wide","aspect":"8:5"}
{"id":"six","name":"birthday","group":"instant","year":1986,"note":"Yellowed and pale, like a drawer full of birthdays.","body":["instant fold","plastic","#2A2A2B","#E4572E","flips up, one orange line"],"p":{"con":0,"sat":78,"lo":14,"hi":93,"temp":18,"sh":[-10,14],"mid":[4,20],"hl":[2,34],"blue":[-26,-24],"soft":22,"grain":20,"gs":18,"vig":34},"flash":"hard","frame":"instant classic","aspect":"1:1"}
{"id":"cream","name":"cream 72","group":"instant","year":1972,"note":"Folding camera, cream whites, soft brown shade.","body":["instant fold","leather","#B98A5A","#D9DADC","folds flat, tan leather"],"p":{"con":12,"sat":70,"lo":12,"hi":94,"temp":14,"tint":6,"sh":[16,6],"mid":[8,16],"hl":[6,24],"soft":26,"glow":20,"grain":16,"gs":16,"vig":28},"flash":"none","frame":"instant classic","aspect":"1:1"}
{"id":"peel","name":"peel","group":"instant","year":1969,"note":"Pull, wait, peel. Clean colour with messy glue edges.","body":["instant bellows","metal","#3B3D40","#D8D9DB","bellows, pull tab"],"p":{"con":60,"sat":98,"temp":-10,"sh":[-24,-22],"mid":[0,-4],"hl":[8,24],"green":[8,-6],"grain":14,"gs":12,"vig":16},"flash":"none","frame":"peel","aspect":"4:5"}
{"id":"blackout","name":"blackout","group":"instant","year":2019,"note":"Instant film in a black frame, more contrast.","body":["instant","matte","#121214","#6D6F73","all black"],"p":{"con":66,"sat":96,"lo":5,"temp":-4,"sh":[-10,-24],"hl":[6,14],"soft":10,"grain":16,"gs":14,"vig":38},"flash":"hard","frame":"instant black","aspect":"1:1"}
{"id":"burnt","name":"burnt","group":"instant","year":1981,"note":"Old instant film that dried out. Brown spots and lost corners.","body":["instant fold","plastic","#6A5B4A","#D9C9A8","yellow plastic, cracked"],"p":{"con":-10,"sat":44,"lo":18,"hi":90,"temp":34,"sh":[20,22],"mid":[12,32],"hl":[4,40],"soft":30,"grain":34,"gs":24,"vig":46,"dust":34,"leak":20},"flash":"none","frame":"instant classic","aspect":"1:1"}
{"id":"press","name":"press 400","group":"mono","year":1954,"note":"News film pushed hard. Grain you can feel.","body":["rangefinder","leather","#0F0F10","#8E9094","worn paint, brass showing"],"p":{"con":84,"mono":1,"mw":[30,56,14],"grain":78,"gs":14,"vig":20,"lo":1},"flash":"hard"}
{"id":"slate","name":"slate","group":"mono","year":1974,"note":"Long soft greys. Portraits and fog.","body":["slr","leather","#2A2B2D","#A6A8AB","grey leather"],"p":{"con":10,"mono":1,"mw":[40,48,12],"lo":5,"grain":30,"gs":10,"glow":16,"vig":10},"flash":"none"}
{"id":"noir","name":"noir","group":"mono","year":1947,"note":"Black is black. One lamp is enough.","body":["slr","matte","#060607","#3B3C3F","no letters, no logo"],"p":{"con":125,"mono":1,"mw":[48,42,10],"gam":1.3,"grain":38,"gs":11,"vig":52,"halo":14},"flash":"hard"}
{"id":"ink","name":"ink","group":"mono","year":1988,"note":"Copy machine black and white with paper dust.","body":["toy","plastic","#ECECEA","#111111","stamped number"],"p":{"con":150,"mono":1,"lo":6,"hi":95,"grain":96,"gs":17,"sharp":60,"hl":[1,12],"dust":18},"flash":"hard"}
{"id":"attic","name":"attic 1905","group":"mono","year":1905,"note":"Brown family pictures from the attic.","body":["folding","wood","#5A3A22","#C2A46A","folding bed, brass"],"p":{"con":16,"mono":1,"mw":[8,40,52],"lo":14,"hi":90,"sh":[12,18],"mid":[14,40],"hl":[6,34],"soft":30,"vig":48,"grain":26,"gs":20,"dust":26,"scr":12},"flash":"none","frame":"deckle"}
{"id":"ortho","name":"ortho","group":"mono","year":1932,"note":"Blind to red: dark lips, white skies.","body":["folding","leather","#1A1A1A","#C9CBCE","round corner folder"],"p":{"con":58,"mono":1,"mw":[0,38,62],"grain":28,"gs":10,"vig":24,"halo":20,"sh":[-2,-6]},"flash":"none"}
{"id":"half","name":"half","group":"special","year":1963,"note":"Two tall pictures on one frame. Tell a small story.","body":["compact35","metal","#CFCBBF","#8D3B2B","cream leather, small and flat"],"p":{"con":18,"sat":84,"lo":8,"temp":18,"sh":[-22,6],"mid":[0,8],"hl":[8,28],"grain":48,"gs":16,"vig":18,"halo":20},"flash":"hard","frame":"half","aspect":"2x 3:4"}
{"id":"wiggle","name":"wiggle 4","group":"special","year":1989,"note":"Four lenses. The picture moves when it is done.","body":["wide compact","plastic","#26272A","#E0B03A","four lenses in a row"],"p":{"con":58,"sat":130,"temp":2,"gam":0.9,"hl":[-6,24],"sh":[6,-24],"grain":40,"gs":14,"vig":20,"halo":24},"flash":"hard","mode":"wiggle"}
{"id":"bubble","name":"bubble","group":"special","year":1995,"note":"A round eye that sees nearly everything.","body":["toy","plastic","#101113","#F2D13C","ball shaped front lens"],"p":{"con":70,"sat":124,"sh":[-10,-20],"hl":[0,18],"fish":100,"ca":80,"grain":26,"gs":12,"vig":20},"flash":"hard","frame":"circle","aspect":"1:1"}
{"id":"swing","name":"swing","group":"special","year":1958,"note":"The lens turns while it shoots. Bent wide lines.","body":["panorama","metal","#8A8C90","#222222","turning drum in front"],"p":{"con":40,"sat":62,"lo":6,"temp":-20,"sh":[-12,-4],"mid":[-10,8],"hl":[2,16],"grain":34,"gs":12,"vig":28},"flash":"none","mode":"sweep","aspect":"65:24"}
{"id":"sampler","name":"sampler","group":"special","year":1998,"note":"Four shots in one second on one picture. Skate, dance, dogs.","body":["toy","clear","#5AB9EA","#F25F5C","four small lenses, clear shell"],"p":{"con":54,"sat":130,"temp":8,"soft":18,"ca":30,"vig":34,"grain":38,"gs":14},"flash":"none","mode":"four in one","frame":"grid 4"}
{"id":"pinhole","name":"pinhole","group":"special","year":1900,"note":"No lens at all. Long, soft and dark round the edge.","body":["box","wood","#9A6B3F","#222222","wooden box, one tiny hole"],"p":{"con":24,"sat":76,"temp":10,"soft":70,"vig":96,"grain":28,"gs":16,"mid":[4,10]},"flash":"none","mode":"long"}
{"id":"prism","name":"prism","group":"special","year":1975,"note":"Rainbows and doubles at the edge of the picture.","body":["slr","leather","#1C1C1E","#B06DE0","glass prism on the lens"],"p":{"con":22,"sat":110,"split":95,"ca":90,"glow":60,"mist":30,"hl":[8,4],"sh":[4,-24],"grain":20,"gs":11},"flash":"none","lens":"prism"}
{"id":"rosewood","name":"rosewood","group":"special","year":1972,"note":"Infrared film: leaves turn pink, skies go dark.","body":["slr","metal","#5C5F55","#D65C8B","olive green, field case"],"p":{"con":64,"sat":130,"green":[-118,70],"blue":[-10,20],"mid":[10,-4],"grain":34,"gs":12,"vig":18},"flash":"none"}
{"id":"twice","name":"twice","group":"special","year":1987,"note":"Shoots two pictures on one. Always.","body":["slr","leather","#3A2E52","#E7D7A8","lever that does not wind"],"p":{"con":26,"sat":96,"lo":5,"sh":[14,-24],"hl":[8,26],"grain":34,"gs":13,"glow":26,"vig":20,"leak":12},"flash":"none","mode":"double"}
{"id":"sparkle","name":"sparkle","group":"special","year":2003,"note":"Every light becomes a star.","body":["compact","pearl","#F3D9EA","#C9A0DC","glitter shell"],"p":{"con":20,"sat":106,"gam":0.9,"tint":10,"glow":80,"mist":24,"hl":[12,0],"mid":[6,-6],"cn":8,"px":2400},"flash":"soft","lens":"star","stamp":"pink"}
{"id":"reel8","name":"reel 8","group":"video","year":1968,"note":"Home movies: warm, shaky and scratched.","body":["cine8","metal","#6D7072","#1A1A1B","pistol grip, long finder"],"p":{"con":40,"sat":112,"temp":26,"lo":6,"red":[0,18],"hl":[4,36],"sh":[8,-8],"soft":30,"grain":66,"gs":26,"vig":36,"dust":24,"scr":28,"halo":30},"flash":"none","fps":18,"aspect":"4:3","frame":"rounded gate"}
{"id":"cine16","name":"cine 16","group":"video","year":1974,"note":"Sixteen millimetre: rich, alive, a documentary.","body":["cine16","metal","#2B2D30","#8F9296","film magazine on top"],"p":{"con":50,"sat":82,"temp":-14,"sh":[-22,-22],"mid":[-6,3],"hl":[10,20],"soft":14,"grain":54,"gs":18,"vig":18,"halo":36,"dust":8},"flash":"none","fps":24,"aspect":"4:3"}
{"id":"tape89","name":"tape 89","group":"video","year":1989,"note":"Tape from the shelf: colour that runs, lines that shake.","body":["shoulder","plastic","#1F2023","#C9CBCF","shoulder camera, big tape door"],"p":{"con":22,"sat":118,"lo":8,"temp":4,"red":[6,20],"sh":[0,-20],"bleed":90,"jit":26,"scan":34,"sharp":50,"cn":34,"px":480},"flash":"none","fps":30,"aspect":"4:3","stamp":"tape"}
{"id":"palm96","name":"palm 96","group":"video","year":1996,"note":"The small family camcorder. Cleaner, cooler.","body":["handycam","satin","#4A4D54","#B9BCC2","side strap, flip screen"],"p":{"con":34,"sat":96,"temp":-10,"sh":[-6,-20],"bleed":52,"jit":9,"scan":20,"sharp":66,"cn":26,"px":576},"flash":"lamp","fps":30,"aspect":"4:3","stamp":"tape"}
{"id":"dv05","name":"dv 05","group":"video","year":2005,"note":"Digital tape: sharp edges, burnt windows, skate films.","body":["handycam","satin","#AEB3BA","#2A2C30","folding screen, wide lens"],"p":{"con":60,"sat":112,"temp":-4,"tint":-10,"hl":[-4,6],"sharp":90,"cn":14,"px":720,"scan":10,"ca":26},"flash":"lamp","fps":30,"aspect":"4:3","stamp":"tape"}
{"id":"clip","name":"clip 320","group":"video","year":2007,"note":"Movie mode of a pocket camera: fifteen frames and a dream.","body":["compact","gloss","#D65C8B","#EDEDEF","pink compact, film icon on the dial"],"p":{"con":30,"sat":88,"lo":5,"mid":[4,6],"sharp":70,"cn":50,"px":340},"flash":"none","fps":15,"aspect":"4:3"}
{"id":"silent","name":"silent 1925","group":"video","year":1925,"note":"Too fast, flickering and full of scratches.","body":["cine box","wood","#4A3220","#B8924E","crank on the side"],"p":{"con":70,"mono":1,"mw":[4,40,56],"lo":6,"hi":94,"mid":[3,12],"hl":[2,12],"soft":24,"vig":66,"grain":52,"gs":20,"dust":40,"scr":60},"flash":"none","fps":16,"aspect":"4:3","frame":"rounded gate"}
{"id":"studio","name":"studio 75","group":"video","year":1975,"note":"Television of the seventies: glow, trails and orange.","body":["studio","metal","#8D8F92","#D9772B","big box on a stand"],"p":{"con":14,"sat":126,"lo":9,"temp":22,"red":[10,24],"hl":[10,22],"glow":66,"soft":26,"bleed":64,"scan":30,"px":480},"flash":"none","fps":25,"aspect":"4:3"}
{"id":"slides","name":"slide show","group":"video","year":1971,"note":"Each picture drops with a click, warm light and dust.","body":["projector","metal","#C9C5BB","#2B2B2B","round tray"],"p":{"con":58,"sat":108,"temp":20,"lo":5,"sh":[24,-10],"hl":[10,20],"red":[0,18],"vig":46,"soft":10,"dust":30,"grain":16,"gs":10},"flash":"none","mode":"slides","aspect":"3:2"}
{"id":"owl","name":"owl","group":"video","year":2001,"note":"Night view: green, noisy and close.","body":["handycam","rubber","#2E3A2F","#7CFF7A","two small lamps beside the lens"],"p":{"con":40,"mono":1,"gam":0.8,"mid":[-90,60],"hl":[-70,70],"sh":[-50,30],"glow":60,"cn":50,"vig":60,"scan":22,"px":560},"flash":"none","fps":25,"aspect":"4:3","stamp":"tape"}
{"id":"watch","name":"watch 24","group":"video","year":1999,"note":"The camera in the corner of the shop.","body":["dome","plastic","#E4E4E1","#333333","bracket and cable"],"p":{"con":36,"mono":1,"lo":8,"mid":[-4,3],"sharp":76,"cn":60,"scan":36,"px":360,"fish":26,"jit":6},"flash":"none","fps":8,"aspect":"4:3","stamp":"tape"}
```

**Bodies are drawn by one painter,** not made as 88 pictures. Write `BodyPainter` with a small kit: shells for each shape, materials (brushed and steel with fine lines and a soft light band, gloss with a clear reflection, pearl, plastic, rubber, leather with grain, wood, clear, card), lenses with glass, rings and coating, flash windows, finders, dials, levers, screws, screens, grips. A line in the file picks the parts, and its last text says what must be recognisable. Light comes from the upper left, always. Each body has a front (shelf, button) and a back (body view). Write the shared parts first, then go through all 88 one by one, look at each, and give each at least one part no other has. They must look like objects somebody would want to hold. A flat rectangle with a circle is a fault. Draw them once into a cache, so that the shelf scrolls without a dropped frame.

**Samples** are made by the engine from about 12 pictures that are free to use (CC0, for example from Poly Haven), chosen so that day, night, food, sea, street and inside are covered. No pictures of real people unless the licence and the person both allow it. Name the sources in the notices.

**The person's own cameras** stand on the third page of the shelf: any look stolen, built or received becomes a camera with a name, a body picked from the kit in a colour of choice, and all settings.

## 6. The engine

One engine in Rust with `wgpu` and one set of WGSL shaders makes the live picture, the photo, the film, the thumbnails and the samples on all five systems. Light is kept in linear 16 bit float until the last step.

**The order of the steps**

1. Light from the camera or file, linear, middle grey at 0.18. Exposure, white balance, tint.
2. Glass: `fish`, `ca` (colour edges that grow to the corner), `split` (colours shifted sideways), `soft`, prism, star, and the shapes of blur.
3. Light in the film: `halo` (red ring around bright spots), `glow`, `mist`.
4. `vig`, then the curve from light to screen.
5. Colour, from a 33 by 33 by 33 table made once for each camera: `con`, `lo`, `hi`, `gam`, `sat`, hue and strength of `red`, `green`, `blue`, `mono` with the filter `mw`, and the tint of `sh`, `mid`, `hl`.
6. The sensor or film: size `px`, `sharp`, colour noise `cn`, `grain` with size `gs`, `pal` colours with a dot pattern, `hard` pixels.
7. The tape: `bleed`, `jit`, `scan`.
8. The object: `dust`, `scr`, `leak`, frame, date.

Sizes are given for a picture 1000 px wide and grow with it, so a thumbnail and a 48 megapixel file look the same. Grain is new for each film frame and fixed for each photo by a seed in its recipe.

**This reference is tested and is the truth.** Port it to WGSL and Rust. A test renders all 88 cameras on three scenes with both and fails when the mean difference without noise is over 0.015. It needs `numpy` and `scipy` and is not part of the app.

```python
import numpy as np
from scipy.ndimage import gaussian_filter as gf, map_coordinates as mc, zoom

M1 = np.array([[.4122214708,.5363325363,.0514459929],[.2119034982,.6806995451,.1073969566],[.0883024619,.2817188376,.6299787005]])
M2 = np.array([[.2104542553,.793617785,-.0040720468],[1.9779984951,-2.428592205,.4505937099],[.0259040371,.7827717662,-.808675766]])
to_lin = lambda v: np.where(v <= .04045, v/12.92, ((np.maximum(v,0)+.055)/1.055)**2.4)
to_srgb = lambda v: np.where(v <= .0031308, 12.92*v, 1.055*np.maximum(v,1e-9)**(1/2.4)-.055)
to_lab = lambda c: np.cbrt(to_lin(c) @ M1.T) @ M2.T
raw_rgb = lambda k: ((k @ np.linalg.inv(M2).T)**3) @ np.linalg.inv(M1).T
def to_rgb(k):                                     # lower chroma until the colour fits, never clip a channel first
    k = k.copy(); k[...,0] = k[...,0].clip(0,1)
    for _ in range(8):
        r = raw_rgb(k); k[...,1:] *= np.where((r.min(-1) < -.003) | (r.max(-1) > 1.003), .86, 1)[...,None]
    return to_srgb(raw_rgb(k).clip(0,1)).clip(0,1)
lum = lambda x: x @ np.array([.2126,.7152,.0722])
blur = lambda x, s: gf(x, (s,s,0)) if s > .05 else x
film = lambda x: ((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14)).clip(0,1)**(1/2.2)     # scene light to screen

def colour(c, p):                                  # the part that is baked into a 33 x 33 x 33 table
    k = to_lab(c); L, a, b = k[...,0], k[...,1], k[...,2]; g = lambda n, d=0: p.get(n, d)
    l = L + g('con')/100*.16*np.sin((L-.5)*2*np.pi)*(1-abs(L-.5)*.6)
    l = (g('lo')/100 + (g('hi',100)-g('lo'))/100*l).clip(0,1)**g('gam',1)
    h, C = np.arctan2(b,a), np.hypot(a,b)
    skin = np.exp(-(h-.95)**2/.18)*np.minimum(1, C*9); s = g('sat',100)/100; s = s+(1-s)*.45*skin
    for name, at, wide in (('red',.45,.22),('green',2.1,.35),('blue',-1.65,.35)):
        turn, more = g(name,(0,0)); w = np.exp(-(np.angle(np.exp(1j*(h-at))))**2/wide); h = h+np.radians(turn)*w; s = s*(1+more/100*w)
    if g('mono'): s = s*0; mw = np.array(g('mw',(30,59,11)))/100; l = l+.55*(c@mw-c@np.array([.3,.59,.11]))
    ws, wm, wh = (1-L)**2*(1-np.exp(-L*9)), 4*L*(1-L), L**1.8*(1-.55*L**8); out = [l.clip(0,1), np.cos(h)*C*s, np.sin(h)*C*s]
    for n, w in (('sh',ws),('mid',wm),('hl',wh)): out[1] = out[1]+g(n,(0,0))[0]/700*w; out[2] = out[2]+g(n,(0,0))[1]/700*w
    return to_rgb(np.stack(out,-1))

def shoot(x, p, seed=1):                           # x: linear scene light, middle grey .18
    rng = np.random.default_rng(seed); H, W = x.shape[:2]; u = W/1000; g = lambda n, d=0: p.get(n, d)
    yy, xx = np.mgrid[0:H,0:W]; nx, ny = (xx-W/2)/(W/2), (yy-H/2)/(W/2); r = np.hypot(nx,ny)/np.hypot(1,H/W)
    x = x*2**g('ev')*np.array([2**(g('temp')/100*.55), 2**(-g('tint')/100*.35), 2**(-g('temp')/100*.55)])
    if g('fish'): f = g('fish')/100*.45; R = np.hypot(nx,ny); d = 1-f+f*R**2; x = np.stack([mc(x[...,i], [H/2+ny*d*W/2, W/2+nx*d*W/2], order=1, mode='nearest') for i in range(3)],-1); x = x*(R[...,None] < .97) if g('fish') > 90 else x
    if g('ca') or g('split'):
        sh = g('ca')/100*.010; x = np.stack([mc(x[...,i], [H/2+(yy-H/2)*(1+k*sh), W/2+(xx-W/2)*(1+k*sh)-k*g('split')/100*14*u], order=1, mode='nearest') for i,k in ((0,-1),(1,0),(2,1))],-1)
    x = blur(x, g('soft')/100*5*u)
    hot = np.minimum(x*np.clip((x.max(-1,keepdims=True)-.75)/1.45,0,1), 7)
    x = x + g('halo')/100*blur(hot,7*u)*np.array([.55,.13,.03]) + g('glow')/100*(blur(hot,10*u)*.22+blur(hot,38*u)*.30) + g('mist')/100*.5*(blur(x,24*u)-x*.55)
    x = x*(1-g('vig')/100*.85*np.clip((r-.25)/.75,0,1)[...,None]**1.6)
    if g('px'): k = g('px')/max(H,W); lo = blur(x,.45/k if k<1 else 0); x = lo
    y = colour(film(x), p)
    if g('px'):
        hh, ww = max(8,int(H*k)), max(8,int(W*k)); y = np.stack([mc(y[...,i], np.mgrid[0:hh,0:ww]/k+.5/k-.5, order=1, mode='nearest') for i in range(3)],-1); u2 = 1
    n = lambda sh, s: (lambda q: q/(q.std()+1e-9))(gf(rng.normal(size=sh), s) if s > .3 else rng.normal(size=sh))
    h2, w2 = y.shape[:2]; l = lum(y)[...,None]; amp = (1-(abs(l-.42)*1.35)**1.6).clip(.12,1)
    if g('sharp'): y = y+g('sharp')/100*1.3*(y-blur(y, 1.1 if g('px') else 1.8*u))
    if g('cn'): y = y+g('cn')/100*.09*amp*np.stack([n((h2,w2),.9) for _ in range(3)],-1)*np.array([1,.5,1.3])
    if g('grain'): y = y+g('grain')/100*.10*amp*n((h2,w2), g('gs',12)/10*(1 if g('px') else max(.45,u)))[...,None]
    if g('pal'): lv = g('pal'); bay = np.array([[0,8,2,10],[12,4,14,6],[3,11,1,9],[15,7,13,5]])/16-.47; y = np.round(y.clip(0,1)*(lv-1)+np.tile(bay,(h2//4+1,w2//4+1))[:h2,:w2,None])/(lv-1)
    if g('px'): iy, ix = (yy*k).astype(int).clip(0,h2-1), (xx*k).astype(int).clip(0,w2-1); y = y[iy,ix] if g('hard') else np.stack([mc(y[...,i], [yy*k,xx*k], order=1, mode='nearest') for i in range(3)],-1)
    if g('bleed'): k3 = to_lab(y.clip(0,1)); s = g('bleed')/100*16*u; k3[...,1:] = np.roll(gf(k3[...,1:],(1*u,s,0)), int(s*.8), 1); y = to_rgb(k3)
    if g('jit'): off = gf(rng.normal(size=H),2)*g('jit')/100*9*u; y = np.stack([mc(y[...,i], [yy, xx+off[:,None]], order=1, mode='nearest') for i in range(3)],-1)
    if g('scan'): y = y*(1-g('scan')/100*.30*((yy/(3.2*max(u,.35)))%2 < 1)[...,None])
    if g('dust'):
        d = np.zeros((H,W)); m = int(g('dust')*1.1); d[rng.integers(0,H,m), rng.integers(0,W,m)] = rng.uniform(.4,1,m); d = gf(d,.8*max(u,.5)); y = y+(d/(d.max()+1e-9))[...,None]*.7
    if g('scr'):
        for _ in range(int(g('scr')/14)+1): cx = rng.uniform(0,W); y = y+(.35*np.exp(-((xx-cx-3*u*np.sin(yy/H*4))/(1.1*max(u,.5)))**2))[...,None]
    if g('leak'):
        e = rng.choice([-1,1]); t = np.exp(-((nx-e*1.05)/.42)**2)*(.55+.45*np.sin(ny*2+rng.uniform(0,6))); y = 1-(1-y.clip(0,1))*(1-g('leak')/100*t[...,None]*np.array([1,.42,.10]))
    return y.clip(0,1)
```

**Stealing a look.** From one to six photos, yfcm works out a colour table, and with it grain, glow and edge darkness. It is a recipe of about 60 numbers, so it fits into a QR code. The photo itself is not kept. Tested as well:

```python
import numpy as np
from engine import to_lab, to_rgb
# baseline of ordinary scenes: 33 brightness steps, then per zone (share, a, b, var a, cov, var b)
BASE_Q = np.array([.1546,.2169,.2596,.2912,.3094,.3281,.3468,.3666,.3865,.4071,.4292,.4526,.4792,.5074,.535,.5601,.5845,.6102,.6375,.6614,.6834,.7032,.7228,.7432,.7643,.7837,.8005,.8146,.831,.8568,.9061,.9658,.9975])
BASE_Z = np.array([[.274884,.01069,.020005,.000371,.000006,.000543],[.426904,.007686,.025344,.001035,.000685,.002636],[.338793,-.000924,-.004766,.000917,.000038,.002599]])
ZONES = np.array([.25,.55,.85])

def zone(k, at, width):
    L, ab = k[:,0], k[:,1:]; w = np.exp(-(L-at)**2/(2*width**2)); m = (w[:,None]*ab).sum(0)/(w.sum()+1e-6)
    for _ in range(4):                              # near grey areas tell the cast, a forest does not
        v = w*np.exp(-((ab-m)**2).sum(1)/.0072)*np.exp(-(ab**2).sum(1)/.012)
        if v.sum() > 1e-4: m = (v[:,None]*ab).sum(0)/v.sum()
    d = ab-m; c = (w[:,None,None]*d[:,:,None]*d[:,None,:]).sum(0)/(w.sum()+1e-6)
    return np.array([w.sum()/len(L), *m, c[0,0], c[0,1], c[1,1]])

def root(m): e, v = np.linalg.eigh(m); return (v*np.sqrt(e.clip(1e-14)))@v.T
def carry(S, T): s = root(S+np.eye(2)*2e-5); i = np.linalg.inv(s); return i@root(s@T@s)@i      # linear Monge Kantorovich

def steal(photo):                                   # photo: rgb 0..1, longest side 200, cinema bars cut off
    k = to_lab(photo.reshape(-1,3)); q = np.quantile(k[:,0], np.clip(np.linspace(0,1,33),.004,.996))
    z = np.array([zone(k,a,.13) for a in ZONES]); whole = zone(k,.5,9.); n = 48; x = np.linspace(0,1,n+1)
    y = np.interp(x, np.r_[0,BASE_Q,1], np.r_[q[0]*.8,q,min(1,q[-1]*1.02)]); t = x+(y-x)*.68
    for _ in range(10): t[1:-1] = (t[:-2]+2*t[1:-1]+t[2:])/4
    t = np.r_[t[0], t[0]+np.cumsum(np.diff(t).clip(.32/n,2.1/n))]; t = t/max(1,t[-1])
    parts = []
    for i in range(3):
        w = min(1,z[i,0]*7); u = whole*(1-w)+z[i]*w; cov = lambda v: np.array([[v[3],v[4]],[v[4],v[5]]])
        m = carry(cov(BASE_Z[i]), cov(u)); size = np.linalg.norm(m)/2**.5; keep = 1 if size < .35 else .62
        m = np.eye(2)*min(1.25,size)*(1-keep) + m*min(size,1.45)/max(size,1e-6)*keep
        d = (u[1:3]-BASE_Z[i,1:3])*.85; d = d*min(1,.085/max(np.linalg.norm(d),1e-6)); parts.append((m,BASE_Z[i,1:3],d))
    def look(rgb):
        c = to_lab(rgb); L = c[...,0]; w = np.stack([np.exp(-(L-a)**2/.045)+1e-5 for a in ZONES],-1); w = w/w.sum(-1,keepdims=True)
        ab = sum(w[...,i,None]*(o+d+(c[...,1:]-o)@m.T) for i,(m,o,d) in enumerate(parts))
        return to_rgb(np.concatenate([np.interp(L,x,t)[...,None], ab*((1-np.exp(-L*10))*(1-.6*((L-.86)/.14).clip(0,1)**2))[...,None]],-1))
    return look                                     # sample it on a 33 grid to get the table
```

Several photos: join their pixels before measuring. Grain: how rough the flattest fifth of the picture is, at full size. Glow: how bright the ring around white areas is. Edges: corners against the middle. It takes colour and tone and nothing else. The app says so in plain words, and offers a strength slider.

**The camera feed on iPhone. Facts that cost time if not known:**

- A live picture in linear light exists only through Apple Log and Log 2, on phones and formats that have it. Apple said in 2026 that a live picture matching Bayer RAW does not exist. So ask each format for its colour spaces, and use Log where it is offered.
- **Find out first, in task E1, whether a RAW photo can be taken while the feed runs in that format.** If not, use the normal feed for photo mode, undo its tone curve with a curve measured once for each lens against a RAW photo of the same scene, and keep Log for film. Write down which one it became.
- Bayer RAW comes in the binned size, about 12 megapixels. 48 needs ProRAW, which has Apple's merging inside. Do not take Bayer RAW with a zoom factor other than 1. Crop it ourselves.
- One RAW picture is noisy in the dark. In low light yfcm takes the merged photo of the system by itself and says "night" in the top bar. There is a switch.
- Use deferred start for a quick opening and responsive capture so that no early press is lost. Work in the frame callback must be small: hand the buffer over and return.
- Frames never go through Dart. The engine draws into a shared buffer (IOSurface) that Flutter shows as a texture.

**Android:** CameraX with Camera2 for what it lacks. Ask each phone what it can do, RAW as DNG where it is offered, and never show what it cannot. The live picture goes in as YUV planes, and out through a surface of Flutter.

**Computers:** any webcam, any phone connected as a webcam, and above all files: photos, films and RAW files dropped onto the window.

## 7. Every feature

Everything the paid tiers of vintage, film, pro, long exposure, booth and video camera apps sell, and what the system camera does. Each number is one box in `docs/features.md`. A feature is done when a person can do exactly what its sentence says.

**Shooting**

- **shoot-1 Photo.** The shutter takes a photo at once, also while the last one is still being saved.
- **shoot-2 Hold to film.** Holding the shutter films, sliding right locks it, sliding left takes a burst.
- **shoot-3 Every lens.** All back lenses and the front one, with the system's own switching or one lens fixed.
- **shoot-4 Zoom dial.** A round dial with real focal lengths: 13, 24, 28, 35, 50, 77, 120 and free steps between.
- **shoot-5 Touch focus.** Tap for focus and light, slide for light, hold to lock both, also as two separate points.
- **shoot-6 Buttons of the phone.** Volume, the camera button of new iPhones, headset and Bluetooth buttons shoot. Sliding on the camera button changes camera, light or zoom.
- **shoot-7 Timer.** 2, 3, 5 and 10 seconds, with 1 to 10 photos after it.
- **shoot-8 Flash.** Off, on, by itself, always on, with strength. The front uses the screen.
- **shoot-9 Flash of the camera.** The light falls off as it did on that camera, on the phone's own flash or added afterwards where depth is known.
- **shoot-10 Coloured flash.** Red, orange, yellow, green, blue, violet, pink or two halves.
- **shoot-11 Live photo.** A moment before and after, with the look on it, and any frame of it can become the photo.
- **shoot-12 Burst.** As fast as the phone can, then the best are suggested by sharpness and open eyes.
- **shoot-13 Steady shot.** Waits for the calmest moment after the press, for dark places.
- **shoot-14 Mirror.** The front picture as seen or as others see you.
- **shoot-15 Frames of view.** 3:4, 1:1, 9:16, 16:9, 4:5, 2:3, 2.39, 65:24, 2:1 and own numbers.
- **shoot-16 Grids and level.** Thirds, square, golden, diagonal, centre, and a level that turns gold when straight.
- **shoot-17 Composition help.** Lines drawn from an older photo of yours, to take the same picture again.
- **shoot-18 Smile and wave.** Shoots when everyone smiles, or three seconds after a raised hand.
- **shoot-19 Voice.** A chosen word shoots, understood on the device.
- **shoot-20 Remote.** Another device with yfcm shows the picture and shoots, over the local network only.
- **shoot-21 Both sides at once.** Front and back in one photo or film, as inset, split or two files.
- **shoot-22 Look of the last photo.** A small see-through copy to line up a series.
- **shoot-23 Quiet mode.** No sound where the law allows it, no flash, dark screen.

**Cameras**

- **cam-1 88 cameras.** All cameras of section 5, live before the press.
- **cam-2 Bodies.** Each with its own drawn body, front and back.
- **cam-3 Body view.** Shoot from the back of the camera, with working dials and levers.
- **cam-4 Favourites.** Hearts, own order, own groups, hide what you never use.
- **cam-5 Search.** By name, year, colour, mood, "night", "food" or "film".
- **cam-6 Luck.** One button picks a camera for you, and a mode picks another for each shot.
- **cam-7 Settings for each camera.** Strength, grain, glow, edges, dust, leaks, colour, softness and light, remembered for each one.
- **cam-8 Versions of a camera.** Save as many own settings for one camera as you like, each with a name.
- **cam-9 Limit of film.** If wanted, a roll of 12, 24 or 36, developed when full.
- **cam-10 Waiting to develop.** If wanted, photos appear after an hour, tonight or tomorrow at nine. Always skippable.
- **cam-11 Shake to develop.** Instant photos fade in, faster when shaken, or at once.
- **cam-12 Two cameras on one shot.** Stack two looks with a mix.
- **cam-13 Every camera on old photos.** Any look on any photo or film you already have.
- **cam-14 Compare.** Hold to see it without the look, or slide a line between two cameras.
- **cam-15 Try all.** One photo with all 88 looks on one page, tap to choose.

**Film and texture**

- **film-1 Grain.** Size, strength, colour, and more in the dark parts, like real film.
- **film-2 Halation and bloom.** Red rings and soft glow around lights.
- **film-3 Mist filters.** Black mist, white mist and glow in quarter steps.
- **film-4 Light leaks.** Drawn new each time, never the same picture twice, with place, colour and strength.
- **film-5 Dust, hair and scratches.** Each with its own strength, new for each shot.
- **film-6 Edges.** Darker or lighter, round or oval.
- **film-7 Fade and paper.** Matt blacks, yellowed whites, paper grain, folds.
- **film-8 Expired film.** A slider for years in the drawer.
- **film-9 Push and pull.** Develop two steps darker or three brighter, with the grain that comes with it.
- **film-10 Digital faults.** Colour noise, hard edges, blocks, lines, dead pixels, blooming lines at lamps.
- **film-11 Tape faults.** Tracking, dropouts, colour that runs, head noise at the bottom.
- **film-12 Pixel and four colours.** Low sizes and small palettes with dot patterns.
- **film-13 Date stamp.** Colour, place, size, six ways to write it, digits drawn as segments, glow, any date.
- **film-14 Words and small signs.** A line of own text, place, camera name or film data at the edge.

**Lenses and glass**

- **lens-1 Fisheye.** Round or full frame, from slight to extreme.
- **lens-2 Star.** 4, 6 or 8 rays, length and angle.
- **lens-3 Sparkle.** Glitter on lights and jewellery that moves in film.
- **lens-4 Prism.** Doubles, rainbows and split pictures, placed with a finger.
- **lens-5 Kaleidoscope.** 3 to 12 mirrors, live.
- **lens-6 Tilt and shift.** A line or circle of sharpness, and small-world pictures.
- **lens-7 Colour glass.** Yellow, orange, red, green and blue for black and white, graduated ones for skies.
- **lens-8 Grey glass.** 1 to 10 steps of long light in bright sun, made by joining frames.
- **lens-9 Polariser.** Less glare and deeper skies, as far as it can be done honestly from the picture.
- **lens-10 Close up.** Uses the closest lens by itself, with a switch and focus stacking.
- **lens-11 Old lenses.** Swirl, soap bubbles, soft portrait and dreamy glow.
- **lens-12 Wide film look.** Oval lights and blue streaks, and unsqueezing for real front lenses.

**Frames**

- **frame-1 Instant paper.** Square, mini, wide and classic, in white, black, cream, colours and patterns, with room to write.
- **frame-2 Film edges.** Holes, numbers, rounded gates, half frame, contact sheet and medium format borders.
- **frame-3 Slide mounts.** Card and plastic, with date and pencil notes.
- **frame-4 Plain borders.** Any width, colour, round corners, blur of the photo or its own colours.
- **frame-5 Data line.** Camera, lens, time and light under the photo, with no brand signs.
- **frame-6 Handwriting.** Write or draw on the frame with a finger, in five inks.
- **frame-7 Prints.** Deckle edges, album corners, tape, clips, shadows on a table.
- **frame-8 Stickers and stamps.** A drawn set of our own, and own cut-outs from photos.
- **frame-9 Own frame.** Any PNG with a hole becomes a frame.

**Editing**

- **edit-1 Develop again.** Change camera, light and white balance from the negative, months later.
- **edit-2 Basic light.** Exposure, contrast, highlights, shadows, white, black, brilliance.
- **edit-3 Colour.** Warmth, tint, saturation, vibrance.
- **edit-4 Curves.** All together, red, green, blue and brightness.
- **edit-5 Eight colours.** Hue, strength and brightness for each, or pick a colour with a finger.
- **edit-6 Split tone and wheels.** Shadows, middle and highlights.
- **edit-7 Detail.** Sharpness, texture, clarity, haze, noise of light and colour.
- **edit-8 Local changes.** Brush, circle, line, and sky, person or background found on the device.
- **edit-9 Crop and turn.** Free, fixed, straighten by itself, perspective, mirror.
- **edit-10 Healing.** Small spots and dust taken away from what is around them. Nothing invented.
- **edit-11 Skin.** Gentle smoothing that keeps texture, off at first, never changes a face.
- **edit-12 Light on a face.** Move a soft lamp around where depth is known.
- **edit-13 Text.** Own words in ten free typefaces.
- **edit-14 Lens repair.** Bent lines, colour edges and dark corners.
- **edit-15 History.** Every step can be taken back, any time, also after closing.
- **edit-16 Copy and paste.** All settings or chosen ones, to one or a hundred photos.
- **edit-17 Own recipes.** Save steps as a recipe, use it live as a camera.
- **edit-18 RAW files.** Open DNG and the files of real cameras.
- **edit-19 Export.** JPEG, HEIF, PNG, TIFF 16 bit, DNG, size, quality, colour space, with or without place and data.

**Looks of your own**

- **steal-1 Steal a look.** Any photo becomes a live camera.
- **steal-2 Several photos.** Up to six of one look for a closer result.
- **steal-3 What was taken.** Its colours, contrast, warmth, grain and glow are shown, with a strength slider.
- **steal-4 From anywhere.** Photos, camera, clipboard, files, a page dropped on the window, "open in".
- **steal-5 Camera builder.** Make a camera from nothing with every number of the engine, and give it a body.
- **steal-6 Share a look.** As a small file, a link or a QR code. Scanning adds it.
- **steal-7 Tables.** Import .cube of 17, 33 and 65, use them live, export any camera as .cube.
- **steal-8 Folders.** Import a folder or ZIP of tables at once.
- **steal-9 Look by place.** Suggests nothing by itself, but remembers per album or trip if asked.

**Pro controls**

- **pro-1 Manual light.** ISO, shutter from 1/8000 to the longest the phone gives, as wheels, each one can stay automatic.
- **pro-2 Aperture.** Where the phone has a real one.
- **pro-3 Manual focus.** A wheel with a loupe, and coloured edges on what is sharp.
- **pro-4 White balance.** Kelvin, tint, presets and measuring on a grey card.
- **pro-5 Three captures.** Natural is one RAW without the system's processing. Night is the merged photo. Max is the largest the phone has.
- **pro-6 Formats.** RAW, RAW with JPEG, HEIF 10 bit, JPEG, at every size the phone has.
- **pro-7 Bracket.** 3, 5 or 7 photos in steps, joined to one with soft highlights if wanted.
- **pro-8 Focus bracket.** A row of focus steps, joined on the device.
- **pro-9 Metering.** Whole, centre, spot, and protect the highlights.
- **pro-10 Scopes.** Histogram, colour histogram, waveform, false colour, stripes on blown and drowned parts.
- **pro-11 Priority.** Fix shutter, ISO or aperture and leave the rest.
- **pro-12 Interval.** A photo every second to every hour, from now or at a set time.
- **pro-13 Presets of controls.** Save a whole set, for example "concert".
- **pro-14 Camera data.** See and change what is written in the file, copyright line too.

**Long light and night**

- **long-1 Long exposure.** 1 second to 30 minutes without a tripod where the hand allows it, growing live on the screen.
- **long-2 Light trails.** Only brighter parts are added, for cars and sparklers.
- **long-3 Smooth water.** The average of many frames, with sharp ground.
- **long-4 Empty places.** People who walk by disappear.
- **long-5 Stars.** Long frames joined and turned with the sky, trails or points.
- **long-6 Night.** More light by itself, with the time shown and a way to switch it off.
- **long-7 Lightning and fireworks.** Waits and keeps the frames with the flash.

**More than one picture**

- **multi-1 Double exposure.** Two to nine shots on one picture, the first seen through while taking the next, five ways to mix.
- **multi-2 From old photos.** Any photo can be one of the layers.
- **multi-3 Half frame.** Two tall pictures side by side.
- **multi-4 Four in one.** Four or nine shots over a chosen time.
- **multi-5 Wiggle.** A moving 3D picture from two lenses or a small sideways move, as film, GIF or live photo.
- **multi-6 Depth movement.** A slight camera move made from one photo with depth.
- **multi-7 Wide.** Pull the phone for a long picture, upright or flat, with a line to follow.
- **multi-8 Slit.** Time runs across the picture.
- **multi-9 Clone.** The same person several times in one picture.

**Booth and collage**

- **booth-1 Booth.** Four shots with countdown on a strip, in three sizes and own colours.
- **booth-2 Booth for a party.** The device stands there, shoots, shows, and starts again. No menu can be reached.
- **booth-3 Collage.** 120 layouts, free or fixed, with gaps, corners and backgrounds.
- **booth-4 Story pages.** Templates for tall pages with photos, films and words.
- **booth-5 Contact sheet.** A roll as one sheet with numbers and red pencil marks.
- **booth-6 Moving booth.** Strips and collages with live photos or film.
- **booth-7 Print.** To the system's printers, with sizes of real photo papers and cutting lines.

**Portrait**

- **port-1 Blur.** Strength from f/1.2 to f/16, before and after.
- **port-2 Focus later.** Tap somebody else after the shot.
- **port-3 Shapes of light.** Round, six and eight blades, heart, star, cat eye, swirl.
- **port-4 Edges by hand.** Correct the mask with a brush.
- **port-5 Portrait on all.** People, animals and things, where depth or a mask can be found.
- **port-6 Backgrounds.** Darker, black and white, or another colour. Not another place.

**Filming**

- **video-1 Film with a look.** Every camera also films, live, with sound.
- **video-2 Eleven film cameras.** With their speeds, shaking gate, flicker, tape faults and starts and ends.
- **video-3 Sound of the time.** Thin, hissing, one channel, projector noise, or clean.
- **video-4 Tape screen.** REC, counter, battery and date, drawn live or left out.
- **video-5 Sizes and speeds.** 480p to the largest the phone has, 8, 12, 15, 18, 24, 25, 30, 48, 50, 60, 100, 120 and 240.
- **video-6 Pause.** Pause and go on in the same film.
- **video-7 Steadiness.** Off, normal, strong, and shaking as with an old camera.
- **video-8 Log and ProRes.** Where the phone has it, with the look only on the screen or baked in.
- **video-9 Bit rate.** Set by hand, with the size per minute shown.
- **video-10 Sound meters.** Level, gain, choice of microphone, wind filter, listening by headset.
- **video-11 Focus pull.** Two marks and the time between them.
- **video-12 Lens change while filming.** Smooth, at a chosen speed.
- **video-13 Slow motion.** With a ramp set afterwards.
- **video-14 Time lapse.** From twice to a thousand times, also with long frames for night.
- **video-15 Stop motion.** With the last picture see-through and any speed.
- **video-16 Cinema blur.** Focus that moves between people, where the phone offers it.
- **video-17 Time code.** Clock, free or from zero, and a clapper.
- **video-18 External disk.** Record straight to a connected disk.
- **video-19 Words to read.** A text that runs under the lens, at your speed or by voice.
- **video-20 Hold up.** Keeps the last 5 to 30 seconds and saves them when you press.
- **video-21 Slide show.** Photos as a slide projector with sound, saved as film.

**Cutting films**

- **cut-1 Trim and join.** Cut, split, order, and join with cuts, fades or film burns.
- **cut-2 Look afterwards.** Any camera on any film, and colour tools as for photos.
- **cut-3 Speed.** Slower, faster, backwards.
- **cut-4 Frame and turn.** Change shape and move the picture inside it.
- **cut-5 Music.** From your own files, with volume and fades.
- **cut-6 Photo from film.** Any frame at full size.
- **cut-7 Export.** H.264, HEVC, ProRes, GIF and live photo, with size shown before.

**Photos**

- **roll-1 Roll.** All shots by day, camera, look, place or heart.
- **roll-2 Photos of the phone.** Seen here too, without copying them.
- **roll-3 Albums and rolls.** Own albums, trips, and rolls with a cover.
- **roll-4 Search.** By date, camera, colour and what is in the picture, worked out on the device.
- **roll-5 Private album.** Locked with face, finger or code, encrypted, not in the system's photos.
- **roll-6 Bin.** 30 days, then gone.
- **roll-7 Room.** How much each kind takes, and one button to free it safely.
- **roll-8 Map.** Photos on a small map from a file in the app, only if place is on.
- **roll-9 Originals.** Keep all, keep hearts, or 30 days.
- **roll-10 Same photos.** Finds doubles and blurred ones, and only suggests.
- **roll-11 Year in pictures.** A page made on the device, only when opened.

**Sharing**

- **share-1 Share.** To any app, with or without the original, data and place.
- **share-2 Sizes for apps.** Ready shapes with borders or blur, no crop.
- **share-3 Before and after.** A slider film or a picture of both.
- **share-4 Making of.** A short film of the look going onto the photo.
- **share-5 To your computer.** Over the local network to yfcm there, with a code.
- **share-6 To the yf apps.** Films open in yfvp, a place in yfgo, a photo as a note in yfme, when they are there.
- **share-7 Backup.** All shots, looks and settings into one file or folder, and back.

**In the system**

- **sys-1 Lock Screen camera.** For builds signed by the person.
- **sys-2 Control Center and buttons.** Open the last camera or a chosen one.
- **sys-3 Widgets.** Last photo, a memory, or a camera to open.
- **sys-4 Shortcuts.** Shoot, film, develop and steal from automations.
- **sys-5 Watch.** Live picture, shutter, timer and camera choice.
- **sys-6 Long press on the icon.** Four favourites.
- **sys-7 Links.** yfcm://camera/ruby opens that camera.
- **sys-8 Languages.** English first, then Hindi and 22 more, checked for length on every page.
- **sys-9 Colour blind and large text.** Scopes and marks work without colour.
- **sys-10 Settings.** One page, with search, and everything back to normal.

**On a computer**

- **desk-1 Drop anything.** Photos, films, folders and RAW files, on any page.
- **desk-2 Batches.** One look on a folder, with names, sizes and a queue.
- **desk-3 Watch a folder.** New files are developed by themselves.
- **desk-4 Webcam with a look.** Shoot and film with any connected camera.
- **desk-5 Look on the screen.** Steal from a region of the screen, where the system allows it.
- **desk-6 Side by side.** Two or four versions of one photo.
- **desk-7 Keys.** Every tool has a key, all listed on one page.
- **desk-8 Command line.** `yfcm develop in.dng --camera ruby --out out.jpg`.

**Small joys**

- **fun-1 Camera of the day.** A quiet hint on the shelf, never a message.
- **fun-2 Challenge.** One word for a photo each day, only for those who turn it on.
- **fun-3 Contact with old shots.** "One year ago" on the roll, seen only there.
- **fun-4 Your numbers.** Most used camera, hours, light. On the device.
- **fun-5 Hidden cameras.** Three more to find. No hint, no price.

## 8. How it is built

```text
lib/        main.dart app.dart
  core/     log, errors, settings, files, share, words, test helpers
  camera/   the page, modes, controls, gestures, lens dial, buttons of the phone
  shelf/    cameras, frames, yours, the page of one camera
  body/     BodyPainter, parts, materials, body view
  roll/     photos, one photo, albums, private album
  edit/     all tools on a shot
  film/     video modes, cutting, sound
  booth/    booth, collage, wiggle, moving pictures
  steal/    stealing, own cameras, sharing looks
  desk/     computer layout, batches, keys
rust/
  core/     cameras, recipes, colour tables, stealing, .cube, no graphics, no files
  engine/   wgpu, shaders, live, develop, film, thumbnails
  bridge/   what Dart sees, nothing else
native/     ios/ android/ macos/ windows/ linux/   capture only, one interface
packages/yf_kit/   assets/   reference/   tool/   integration_test/
```

`core` imports no other folder of `lib`. The feature folders do not import each other. `tool/check_imports.dart` proves it.

**Newest stable versions,** checked on the day you start and written down. For orientation, yfgo used Flutter 3.50.4, flutter_riverpod 3.5, go_router 18, drift 2.36, flutter_rust_bridge 2.13. Add a package only when it saves real work and its licence fits.

**One interface for capture,** the same on all systems: list lenses and what they can do, open, set, take, film, stop, and a stream of states. Each system has one implementation. A sixth one is the **fake camera**: with `YFCM_FAKE=1` it plays pictures and films from `test/scenes`, with lenses, focus, noise in the dark and a flash. The simulators and the test machines have no camera, so this is how every page is seen and tested.

**A shot on the disk**

```text
shots/2026/12/<id>/
  original.dng | .heic | .jpg | .mov     never changed
  recipe.json                            camera, numbers, edits, frame, seed, version
  view.jpg                               for the grid, can be made again
```

Write to a temporary name, sync, then rename. The database is only an index and can be rebuilt from the folders. `recipe.json` carries a version, and old ones always open. The finished picture is also saved to the photos of the system, in an album yfcm. What happens to originals is one setting: keep all, keep those with a heart, or keep 30 days. At first: keep all, with a clear number of how much room they take.

**How the person installs it on an iPhone.** An unsigned IPA from GitHub Actions goes into LiveContainer. Apps in there cannot have extensions: no Lock Screen camera, Control Center button, widget or share extension. So:

- Everything important works inside the app, and extensions are extra. The IPA holds them for people who sign it themselves.
- Receiving a photo works through "open in", paste and the file picker as well.
- Permissions belong to the container. Ask at the first real use, and handle "never asked", "refused" and "limited" without a dead end.
- Memory is shared with the container. Stay under the number in section 9.
- Updates come the same way. Settings and shots survive a new version. Test that.

**The Lock Screen camera** for signed builds is a separate small SwiftUI target on `LockedCameraCapture`. The extension point is `com.apple.securecapture`. It has no network, no shared folder and no shared settings, and the system closes it when no live picture is on screen. Its last look comes through the small app context of the capture intent.

**Android builds are signed with one key,** made once and kept as a secret of the repository, so that a new version installs over the old one. If there is no secret, make a key in the workflow, warn in the log, and write how to add one in `docs/release.md`.

## 9. Numbers it must meet

Measured by tests where a machine can, and by a hidden page with real values on the phone. Slower than this is a bug.

- From tap to live picture: under 1.0 s on an iPhone 16 Pro, under 1.5 s on a middle Android phone.
- Live picture with any camera: 60 per second on an iPhone 16 Pro for 10 minutes, 30 on a middle Android phone. When it gets hot, lower the size of the live picture first, never the photo.
- Ready for the next shot: under 150 ms. 20 shots in a row lose none.
- 12 megapixels developed: under 1.0 s. 48: under 3.5 s. In the background, never in the way.
- Another camera on the live picture: under 100 ms. The shelf scrolls without a dropped frame.
- Stealing a look: under 0.5 s.
- Film with a look at 4K: 30 per second without a lost frame on an iPhone 16 Pro.
- Memory: under 400 MB while shooting, under 700 MB while developing 48 megapixels.
- The app: under 120 MB.

## 10. The plan

Each task ends with its tests, all checks, a commit and a push. **At every checkpoint** run the iOS and Android builds on GitHub Actions, open the app in the simulator with the fake camera, walk through it, and leave the IPA and APK as files of that run. Send the person one line with the link and what to try, and go on without waiting. If they answer, their word comes first.

**F: the ground**

- **F1** Repository, documents, kit, brand, icon, five empty projects, import check, CI for tests.
- **F2** `rust/core`: read the cameras, recipes with version, colour tables, `.cube` in and out, stealing. Tests against the reference.
- **F3** `rust/engine`: all steps on test pictures without a screen. The test over 88 cameras. Look at every picture yourself, in one large sheet by day and by night.
- **F4** The capture interface and the fake camera. Live picture in Flutter on Linux.

**E: a real camera on the phone**

- **E1** iPhone: feed, engine, texture, one camera, shutter, saved photo. Answer the question about Log and RAW from section 6. Measure frames, heat and memory with the hidden page. If `wgpu` cannot hold the numbers on iOS, write the same steps in Metal behind the same interface, with the same tests.
- **E2** The camera page as in section 4, with lenses, focus, light, zoom dial, timer, flash, turning, buttons of the phone.
- **E3** Safe saving, the roll, one photo, share. **Checkpoint 1: it can replace the camera app for a day.**

**S: the shelf**

- **S1** `BodyPainter` with parts and materials. **S2** All 88 bodies, front and back. **S3** Shelf, camera pages, favourites, samples. **S4** Dates, frames, lenses, flashes and light leaks. **S5** Body view. **Checkpoint 2: everything the vintage apps sell for photos.**

**N: the negative**

- **N1** Developing again with any camera. **N2** All edit tools. **N3** Copy to many, batches, import from the photos. **N4** Steal, own cameras, share by file and QR. **Checkpoint 3.**

**V: film**

- **V1** Film with a look, sound, steadiness. **V2** The eleven video cameras with their sounds and faults. **V3** Pro film: log, tables, meters, formats. **V4** Slow, time lapse, stop motion, cutting. **Checkpoint 4.**

**X: more ways to shoot**

- **X1** Long exposure, night, stars, light trails. **X2** Double exposure, wiggle, four in one, wide. **X3** Booth, collage, moving pictures. **X4** Portrait and blur shapes. **X5** Pro controls and scopes. **Checkpoint 5.**

**A: Android,** the same on Android phones, with the list of what differs. **D: computers,** layout, keys, webcam, files, batches. **Checkpoint 6.**

**Z: system** Lock Screen camera, Control Center, widgets, shortcuts, watch, private album, backup, languages.

**R: the release**

- **R1** Every page at 320 px, large text, landscape, screen reader, reduced motion, no permission, full disk. **R2** Every number in section 9, written down. **R3** Go through section 7 from the first to the last number in the running app, and take back each tick that is not true. **R4** Look for faults as if somebody else wrote it: crashes, lost shots, wrong colours, dead buttons. Fix them all. **R5** README with real pictures, notices, changelog, `docs/device-tests.md`. **R6** The draft `v1.0.0` with all files from one green run and `SHA256SUMS.txt`.

**Which task builds which features:** shoot in E2 and X, roll in E3, Z and N3, cam in S and N1, film, lens and frame in S4, edit and steal in N, video and cut in V, pro, long, multi, booth and port in X, share in E3 and Z, sys and fun in Z, desk in D. When a group ends, all its boxes are ticked or the reason stands in `docs/findings.md`.

**Keep the build machines cheap.** Tests on Linux for each push. iOS and macOS only at checkpoints and for the release, or when their own code changed. Cache Rust, Gradle, pods and Flutter. A newer push stops the older run. Text changes start nothing.

**The files:** `yfcm-<version>-ios-unsigned.ipa`, `yfcm-<version>-android-arm64.apk` and the other two kinds, `yfcm-<version>-macos.dmg`, `yfcm-<version>-windows-x64.zip` and installer, `yfcm-<version>-linux-x64.deb` and `.AppImage`. The bundle is `io.github.qap1.yfcm`.

## 11. Finished

You are finished when every box in the plan and the features is ticked and true, all checks and builds are green on the same commit, no page has a dead button or an empty place, and the draft release `v1.0.0` has every file. Then send: the link to the draft, what is in it in ten lines, the measured numbers, what differs between the systems, and the list from `docs/device-tests.md`. Say plainly what no person has tried on a real device yet.

If you stop before that, for any reason, push everything and write `HANDOFF.md`: what is done, what is half done, what is broken, what is next. The person will write `continue`. Then read `AGENTS.md`, `HANDOFF.md` and `docs/progress/`, and go on from the first unticked box.

End of the start file.
