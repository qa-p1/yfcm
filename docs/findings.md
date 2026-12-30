# Findings

What outside things turned out to be like while yfcm was built, and what was chosen because of it. Newest at the end of each part.

## Pictures

- Poly Haven (CC0) could not be reached from the machine where yfcm was started. Some of its round pictures are in the three.js repository, `examples/textures/equirectangular`. The three test scenes are cut out of those by `reference/scenes.py`.

## Bodies

- A back is not the real back of a camera turned by 90 degrees, because then the screen would be small and the buttons out of reach. It is the same camera thought anew for one hand and a phone that stands: the picture above, the parts that work below.
- A drawn key that does nothing would be a dead button, so a back shows only parts that work. Letters of the keyboard phone are printed on one mat, not on keys.
- Phones lie on the shelf twice, with their back and their face, because the face is what one knows them by and the back has the camera.
- A picture made with `toImage` waits for the graphics thread. One after the other, a shelf filled at the pace of the frames; six at a time are quick, also with the live picture behind.
