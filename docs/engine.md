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
