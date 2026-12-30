# Findings

What outside things turned out to be like while yfcm was built, and what was chosen because of it. Newest at the end of each part.

## Pictures

- Poly Haven (CC0) could not be reached from the machine where yfcm was started. Some of its round pictures are in the three.js repository, `examples/textures/equirectangular`. The three test scenes are cut out of those by `reference/scenes.py`.

## Glass, flashes, dates and frames

- There is no depth yet. So the light of a flash falls off from the middle to the corners, and ovals and bubbles grow by place and brightness. With depth both can become true later.
- The flash of a camera shows on a photo when the lamp is on or always on, or when a person chose a flash look. With "auto" nobody knows before the shot whether it fires, so then it does not.
- A polariser cannot be added afterwards. `polar` deepens blue skies and calms pale glare, and brings back nothing that the glare has covered.
- The finder shows the picture and not the paper, or it would become tiny. While the editor of frames is open, the whole paper is shown.
- Lens, light and time in a line are known only when the photo is made, so the finder shows the words without them.
- A pair, a contact sheet and a grid of four repeat the one picture until `others` names more. Booth and roll can fill that.
- Handwriting is Caveat and the text of a recorder is Share Tech Mono, both under the OFL. Neither has Devanagari. Letters that they lack are left out in typed words. Writing with a finger works in every script.
- When passes follow the last step of the engine, its dither is turned off. With it, colours of a small palette flipped to their neighbour.
- One shader with eighteen places that read the light took 11 seconds to compile on a software card. With one loop over a list it takes 0.4.
- Own frames and cut-outs come in as PNG through `file_selector` (BSD). yfcm does not cut a person out of a photo by itself yet, so frame-8 takes a PNG that is cut out already.
