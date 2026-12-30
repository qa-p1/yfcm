# The screen

What the pages look like and how they move.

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
