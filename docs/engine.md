# The engine

What happens to light between the lens and the picture, and what the camera feeds of the phones can do.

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

**What a person puts on top**

Five parts of a recipe say what belongs to the shot and not to the camera: `glass`, `texture`, `flash`, `stamp` and `frame`. They came with version 2 of the recipe. All are optional. A part that is not there does nothing, a number that is not there is the usual one, and a part that cannot be read counts as not there. So a recipe of version 1 looks as it always did. Amounts go from 0 to 1, places from 0 to 1 across and down, angles are degrees, colours are `#rrggbb`.

`glass`, what is in front of the lens:

- `fish`: `much`, and `round` for a round picture in the dark
- `star`: `rays` (4, 6 or 8), `long`, `angle`, `much`
- `sparkle`: glitter on small lights
- `prism`: `kind` (`double`, `rainbow`, `split`, `facets`), `x`, `y`, `angle`, `much`
- `mirrors`: `count` from 3 to 12, `x`, `y`, `angle`
- `tilt`: `kind` (`line`, `circle`), `x`, `y`, `wide` (half of what is sharp), `angle`, `much`, `small` for the colours of a toy world
- `colour`: `colour`, `much`. `graded`: the same with `at`, `edge` and `angle`
- `polar`, `swirl`, `bubbles`, `portrait`, `dream`
- `cine`: `ovals`, `streaks`, `colour`
- `unsqueeze`: by how much a real front lens pressed the picture together, from 1 to 2.5

`texture`, what the film, the sensor, the tape and time do:

- `grain`: `much`, `size`, `colour`. It takes the place of the grain of the camera
- `halation`, `bloom`, and `mist` with `kind` (`black`, `white`, `glow`) and `step` (0.125, 0.25, 0.5, 1)
- `leaks`: `much`, `place` (`any`, `left`, `right`, `top`, `bottom`, `corner`, `across`), `colour` (`warm`, `red`, `pink`, `gold`, `blue`, `rainbow`)
- `dust`, `hair`, `scratches`, `fade`, `yellow`, `paper`, `folds`
- `edges`: `much` from -1 (lighter) to 1 (darker), `round`
- `years` in the drawer up to 40, `push` from -2 to 3 steps
- `digital`: `noise`, `hard`, `blocks`, `lines`, `dead`, `smear`
- `tape`: `tracking`, `dropouts`, `run`, `head`
- `pixels`: `across` (along the long side), `palette` (none, or 2 to 16 colours), `dots`

`flash` is either the one word of the camera, which draws nothing, or its light: `kind` (`hard`, `soft`, `screen`, `lamp`), `colour` (`white`, `red`, `orange`, `yellow`, `green`, `blue`, `violet`, `pink`), `second` for the right half, `much`. Without depth it falls off from the middle to the corners.

`stamp`: `style` (`orange`, `white`, `green`, `pink`, `tape`), `colour`, `date` (`2026-12-30T20:14`), `written` (`year`, `day`, `month`, `long`, `word`, `time`), `place` (`right`, `left`, `middle`, `top right`, `top left`) or `at`, `size`, `glow`, `counter`, and `line` with `text`, `facts`, `side` and `colour`. With `facts` the data of the photo are added when it is made.

`frame`:

- `kind`: `none`, `square`, `mini`, `wide`, `classic`, `peel`, `film`, `half`, `contact`, `medium`, `holes`, `gate`, `slide`, `border`, `print`, `circle`, `plate`, `grid`, `own`
- `paper`, `pattern` (`dots`, `stripes`, `checks`, `hearts`, `stars`, `waves`, `confetti`) with `second`, `wide`, `round`, `fill` (`colour`, `blur`, `own`), `plastic`, `edge` (`plain`, `deckle`), `hold` (`none`, `corners`, `tape`, `clip`), `table`
- `date` and `note` on a slide, `data` with `name`, `under`, `right`, `right_under` and `facts`
- `strokes`: `ink`, `wide`, and `points` as x, y, x, y. `words`: `text`, `ink`, `at`, `size`, `angle`. `stickers`: `name` or `file`, `at`, `size`, `angle`, `colour`. Their places are parts of the whole framed picture, so they are drawn sharp at any size
- `file`: an own PNG with a hole. `others`: finished pictures for the other places of `half`, `contact` and `grid`. Files are named from the data folder of the app

**Two cameras on one shot.** `second` in a recipe is another camera: `camera`, its numbers `p`, `strength` and `mix`, 0 for only the first and 1 for only the second. The numbers of both are mixed before anything is drawn (`Params::between`), sizes in even steps of times, and so are their colours. So two looks cost no more than one. Date, paper and glass are those of the first.

**Another look on the live picture.** `Live::run_look` draws both looks for 300 ms and lets the new one run over the old one along a soft edge, to the left, to the right or everywhere at once. `Live::compare` holds a line between two looks. Both use the pass `beside`. When neither is on, only one look is drawn, as before.
**Several originals in one shot**

`layers` came with version 3 of the recipe. The first original is always the photo itself, the others lie beside it. All stay as they were taken, so another way of mixing or another camera can be chosen later.

- `kind`: `mix` (light on light), `places` (each in a place of its own, the frame says where), `clone` (one place, and what moved in it seen in each), `wide` (side by side), `wiggle` (shown one after the other)
- `way` for `mix`: `film` (light is added and shared), `screen`, `lighten`, `darken`, `average`
- `own`: the place of the first one. `pictures`: `file`, and a place of `x`, `y`, `size`, `turn`, `much`, with `cut` and `mirror` as they were when it was taken. Up to nine count for the first three kinds, up to 400 for the others
- for `wiggle`: `at` is the point that stands still, `pace` the views in a second, `round` starts anew in place of going back
- for `wide`: `upright` when it was pulled upwards, `focal` when the lens is known

`mix`, `clone` and `wide` become one picture of light before step 1, so grain, glow and date lie on the whole and not on each part. `places` develops each one alone, like pictures on one piece of film. The code is in `rust/engine/src/join`: `mix.rs`, `clone.rs`, `wide.rs` and `sweep.rs` for the long ones, `wiggle.rs`, and `track.rs`, which finds how one picture lies on another. Nothing of it comes from another project.

**A page** with several photos is no recipe but a document of its own, `page.json`, see `rust/core/src/page.rs`. Places are parts of the width and height, sizes are parts of the width, so the same document is drawn for the screen and for a print.

- `ratio`, `ground` (`colour`, `to`, `pattern`, `second`, `blur`, `paper`), `seed`
- `cells`: `at`, `shape` (`box`, `oval`, `heart`, `arch`, `points`), `round`, `turn`, `files`, the `recipe` they are developed with, `zoom`, `shift`, `edge`, `rim`, `foot`, `shadow`, `tape`. Several files in one cell are shown one after the other
- `films`: strips with holes and numbers for a contact sheet. `words`, `stickers`, `strokes`, where `soft` is a wax pencil

A page moves when a cell does. It goes on until all cells end together, at most 24 pictures.

**Where they stand in the order.** Glass that bends, colours or doubles, the flash and the polariser act while the light is read, in step 2. Tilt, swirl, bubbles, ovals, star, sparkle, streaks and mist work on blurred copies of the light, in steps 2 and 3. `fade`, `yellow` and the colours of old film go into the colour table of step 5. Tape and digital faults come after step 7. Last come the date, which is light on the film and so lies under the grain, then leaks, grain, paper, folds, scratches, dust and hair. The frame goes around all of it. Their shaders are in `extras.wgsl`, and each pass is made and drawn only when a recipe asks for it.

**Live and photo.** Both use the same numbers. Everything thrown like dice comes from the seed, which is new for each shot. The live picture has what lies inside the picture: the date, the holes of film, stickers. The paper around it belongs to the photo, and the editor of frames shows it around the live picture. Paper, writing and stickers are drawn on the processor by `draw/`, in bands, so a large photo needs little memory.

**What a person changes on a shot**

`edit` came with version 3 of the recipe. It is one more optional part, and it follows the same rules: what is not there does nothing and costs nothing, and a part that cannot be read counts as not there. Numbers go from -1 to 1 where nothing else is said. All places are parts of the whole upright negative, not of the cut picture, so a circle stays on its face when the picture is cut, turned or gets another camera.

- `light`: `ev` in steps of light, `brilliance`, `highlights`, `shadows`, `contrast`, `white`, `black`
- `colour`: `warmth`, `tint`, `saturation`, `vibrance` (weak colours first, skin last)
- `colours`: `red`, `orange`, `yellow`, `green`, `aqua`, `blue`, `violet`, `pink`, each a list of three: turn of the hue, strength, brightness. They stand at eight hues of Oklab, and what lies between two takes from both
- `curves`: `all`, `red`, `green`, `blue`, `bright`, each a list of points from (0, 0) to (1, 1). The line through them never swings back between two points. `bright` leaves the strength of colours alone
- `wheels`: `shadows`, `middle`, `lights`, each hue in degrees, strength from 0 to 1 and brightness; `split_shadows` and `split_lights` with hue and strength; `balance`
- `detail`: `sharp`, `noise`, `colour_noise` and `skin` from 0 to 1; `texture`, `clarity` and `haze` from -1 to 1. Above 0 `haze` takes haze away
- `local`: up to 12 places, 8 of them drawn or found. `kind` is `circle`, `line`, `brush`, `sky`, `person` or `background`, with `x`, `y`, `wide`, `high`, `angle`, `soft`, `much`, `invert`; `strokes` of a brush with `points`, `size`, `soft`, `much`, `wipe`; `file` for a grey PNG of what was found; and its own `light`, `colour`, `clarity`, `haze`
- `crop`: the middle `x`, `y` and the size `wide`, `high`, `angle` up to 45 degrees, `across` and `down` for lines that lean, `quarters`, `mirror`. It is always made small enough that nothing outside of the negative shows
- `heal`: up to 40 spots with `x`, `y`, `size` and the place `from` that covers them
- `lens`: `bend`, `red`, `blue`, `corners`
- `lamp`: `x`, `y`, `near`, `much`, `warmth` and `depth`, a grey PNG in which near is white. Without it there is no lamp

Words stand in `frame.words`. Their `font` is `hand`, `sans`, `serif`, `round`, `tall`, `script`, `typewriter`, `mono`, `groove` or `pixel`, all under the OFL and part of the engine, so they are the same on every system.

**The order of an edit.** Its shader is `edit.wgsl`.

1. While light is read from the negative, before any glass: cut and straightening, lens repair, healing, lamp, then the places with their own light, then light, colour, eight colours and haze of the whole. The camera sees a better lit scene, it does not get a repainted print.
2. After the glass, on roots of light, where noise is as strong in the dark as in the light: noise, skin, texture, clarity, sharpness.
3. After the colour table of the camera and before the grain: curves and wheels, so a curve does to the print what its line says.

**No halos.** Highlights, shadows, brilliance, clarity and haze need to know the large even parts of the picture. The engine makes a small copy of the whole negative, 512 px on its longer side, and finds for each place how brightness follows the picture there (a guided filter with its weight in steps of light). The large pass reads that line with its own sharp pixels. So an edge stays where it is, and no light creeps around a roof. The copy is always made of the whole negative, never of a band or a cut, and for this reason a thumbnail, the live picture, a band of a large photo and a cut all come out the same.

**Haze** never takes more from a place than its darkest colour holds. Before that rule, trees against a night sky got a black rim.

**What tests hold on to,** in `rust/engine/tests/edit.rs`: an empty edit gives the same bits as none, each number moves what it names and nothing else, more light never comes out darker, no rim at a hard edge for shadows, highlights and haze, bands show no seam, 300 px and four times that look the same, and the live picture matches the photo. To look at it: `cargo run --example edit -p yfcm-engine -- day out.ppm '{"light":{"shadows":1}}'`.

**Own cameras** are recipes with a name and a body. Three more words of a recipe serve them:

- `look`: a stolen look. `tone` has 49 values of brightness, `parts` has three times a turn `m` and a shift `d` of colours, for the dark, the middle and the light
- `table`: a `.cube` file in the data folder with 17, 33 or 65 steps (from 2 to 129 are read)
- `strength`: 0 is no look, 1 all of it. It counts for the look, the table and the numbers `p` of the camera

Grain, glow, soft edges and dark corners of a photo are measured by `rust/core/src/measure.rs` and become the usual numbers of `p`.

**How a camera travels.** The JSON is cut down to what belongs to a camera, without places, files and drawn lines. The look becomes 86 bytes, the rest is packed with deflate behind a short sign. As a file it ends in `.yfcm`. As text it is `yfcm:look/` and the same bytes in letters that need no change in a link, and a QR code holds that text. What comes in goes through the same sieve: unknown words are dropped, and numbers that no camera has are an error. A camera with a table is too large for a code, so it travels as `.cube`.

**Finished files.** `export_photo` makes JPEG, PNG with 8 or 16 bits and TIFF with 16 bits, in sRGB or Display P3 with a profile that is made in `files/deep.rs`. A shape puts paper or a blurred copy around the whole picture and cuts nothing. Before and after is one picture: side by side, one above the other, or two halves. A picture without paper keeps its 16 bits all the way, also with a shape around it; paper and writing are drawn with 8. HEIF is written by the system from a PNG with 16 bits, where the system can.

**RAW files.** `files/raw.rs` reads DNG with a pattern of two by two or with three colours, unpacked or packed without loss, and uses the black, the white, the balance and the matrix that the file names. Files of single makers are read by the system on iPhone, Mac and Android, as far as it knows them. On Windows and Linux they are not offered.

**This reference is tested and is the truth.** Port it to WGSL and Rust. A test renders all 88 cameras on three scenes with both and fails when the mean difference without noise is over 0.015. It needs `numpy` and `scipy` and is not part of the app.

The reference is in [reference/engine.py](../reference/engine.py).

**Stealing a look.** From one to six photos, yfcm works out a colour table, and with it grain, glow and edge darkness. It is a recipe of about 60 numbers, so it fits into a QR code. The photo itself is not kept. Tested as well:

The reference is in [reference/steal.py](../reference/steal.py).

Several photos: join their pixels before measuring. Grain: how rough the flattest fifth of the picture is, at full size. Glow: how bright the ring around white areas is. Edges: corners against the middle. It takes colour and tone and nothing else. The app says so in plain words, and offers a strength slider.

**The camera feed on iPhone. Facts that cost time if not known:**

- A live picture in linear light exists only through Apple Log and Log 2, on phones and formats that have it. Apple said in 2026 that a live picture matching Bayer RAW does not exist. So ask each format for its colour spaces, and use Log where it is offered.
- **Find out first, in task E1, whether a RAW photo can be taken while the feed runs in that format.** If not, use the normal feed for photo mode, undo its tone curve with a curve measured once for each lens against a RAW photo of the same scene, and keep Log for film. Write down which one it became.
- Bayer RAW comes in the binned size, about 12 megapixels. 48 needs ProRAW, which has Apple's merging inside. Do not take Bayer RAW with a zoom factor other than 1. Crop it ourselves.
- One RAW picture is noisy in the dark. In low light yfcm takes the merged photo of the system by itself and says "night" in the top bar. There is a switch.
- Use deferred start for a quick opening and responsive capture so that no early press is lost. Work in the frame callback must be small: hand the buffer over and return.
- Frames never go through Dart. The engine draws into a shared buffer (IOSurface) that Flutter shows as a texture.

**Android:** CameraX with Camera2 for what it lacks. Ask each phone what it can do, RAW as DNG where it is offered, and never show what it cannot. The live picture goes in as YUV planes, and out through a surface of Flutter, which the engine draws into by itself (`rust/bridge/src/screen.rs`). When the graphics card cannot do that, pixels are copied, and the page of numbers says so.

**Computers:** any webcam, any phone connected as a webcam, and above all files: photos, films and RAW files dropped onto the window.
