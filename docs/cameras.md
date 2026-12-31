# The cameras

What a line in the camera file means, and how bodies and samples are made from it.

One line for each camera, 88 in all. This is the content of `assets/cameras.jsonl`, and the app reads it. A new camera is a new line and nothing else. The numbers were rendered on real scenes and compared with each other, so begin with them exactly as they are.

**The keys**

- `body`: shape, material, main colour, second colour, and what makes it special.
- `p`: the look. What is missing is 0, or 100 for `sat` and `hi`, or 1 for `gam`. Section 6 says what each number does.
- `flash`: what its flash is like. `hard` is a small lamp close to the lens: bright middle, dark ground, sharp shadow. `soft` is wide. `colour` has red, yellow, blue and green glass in front. `screen` lights the display. `lamp` stays on while filming.
- `stamp`: the colour of its date. `tape` is the white text of a video recorder, with REC, counter and battery.
- `words`: what else a person may look for: moods, places, colours, things to photograph. The search of the shelf reads them.
- `seen`: the five sample pictures that suit it, by their names in `assets/samples`, the best one first.
- `frame`, `aspect`, `lens`, `mode`, `fps`: its paper or film edge, shape, front glass, way of shooting and speed.

The lines are in [assets/cameras.jsonl](../assets/cameras.jsonl).

**Bodies are drawn by one painter,** not made as 88 pictures. Write `BodyPainter` with a small kit: shells for each shape, materials (brushed and steel with fine lines and a soft light band, gloss with a clear reflection, pearl, plastic, rubber, leather with grain, wood, clear, card), lenses with glass, rings and coating, flash windows, finders, dials, levers, screws, screens, grips. A line in the file picks the parts, and its last text says what must be recognisable. Light comes from the upper left, always. Each body has a front (shelf, button) and a back (body view). Write the shared parts first, then go through all 88 one by one, look at each, and give each at least one part no other has. They must look like objects somebody would want to hold. A flat rectangle with a circle is a fault. Draw them once into a cache, so that the shelf scrolls without a dropped frame.

**Samples** are made by the engine from about 12 pictures that are free to use (CC0, for example from Poly Haven), chosen so that day, night, food, sea, street and inside are covered. No pictures of real people unless the licence and the person both allow it. Name the sources in the notices.

**The person's own cameras** stand on the third page of the shelf: any look stolen, built or received becomes a camera with a name, a body picked from the kit in a colour of choice, and all settings.
