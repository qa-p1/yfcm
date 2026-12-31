# Links and automation

How other apps, scripts and buttons open yfcm. All of it is the same few links; nothing goes over the internet.

## Links

They work on all five systems: in a message, in a browser, in a terminal behind the name of the program.

- `yfcm://camera/ruby` opens that camera. `yfcm://camera` opens the one in use.
- `yfcm://shoot` takes a photo. `yfcm://shoot?camera=ruby&timer=3` with that camera and a timer of 0, 2, 3, 5 or 10 seconds.
- `yfcm://film` changes to film.
- `yfcm://steal` opens the page that takes a look from a photo.
- `yfcm://roll` opens all photos.
- `yfcm://booth` opens the photo booth.
- `yfcm://settings` and `yfcm://remote` open those pages.

The names of the cameras are the ones in `assets/cameras.jsonl`. A link never names a file, because it can come from anywhere.

## iPhone

Shortcuts has the actions Take a photo, Open a camera, Film, Develop a photo and Steal a look. Develop a photo hands the new
photo to the next step.

## Android

Apps like Tasker or Automate send an intent to the activity of `io.github.qap1.yfcm`. The action begins with
`io.github.qap1.yfcm.action.` and ends with one of these words:

- `SHOOT`, with the words `camera` and `timer` if you like
- `CAMERA` with the word `camera`
- `FILM`, `ROLL`, `BOOTH`
- `STEAL` and `DEVELOP` with photos as `android.intent.extra.STREAM` or as data, and for `DEVELOP` the word `camera`

```sh
adb shell am start -a io.github.qap1.yfcm.action.SHOOT --es camera ruby --ei timer 3
```

## Computers

`yfcm develop photo.jpg --camera ruby` works without a window. `yfcm help` lists the rest.
