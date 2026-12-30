# Progress of E, a real camera on the phone

What each task of this group left behind: commit, tests, numbers, and what the next person must know.

## How a photo goes

- `lib/core/shooter.dart` is the camera at work. The camera page, and later the body view and the remote, only press its buttons and read its state.
- `lib/core/shots.dart` keeps the shots. The folders are the truth, `index.json` only makes the start quick. The original and `recipe.json` are written at the same time as the press, so an app that dies loses nothing: the next start finds the folder and develops it.
- `lib/core/darkroom.dart` develops one after the other, small pictures first. What an earlier run left undone is done after the start.
- `lib/core/capture/native.dart` talks to the plugin over `yfcm/capture`, `yfcm/states` and `yfcm/tilt`. Swift is in `native/ios/Classes`.
- `lib/core/slots.dart` is where one feature folder shows a part of another without knowing it.
