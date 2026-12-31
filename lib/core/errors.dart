import 'log.dart';

/// What goes wrong, in a short plain sentence and with a way out. The text of an exception goes into the log only.
enum Trouble {
  noCard('This device cannot draw the pictures.', 'Update the system, then try again.'),
  noCamera('No camera was found.', 'Connect one, or open a photo.'),
  cameraRefused('yfcm may not use the camera.', 'Allow it in the settings of the system.'),
  cameraTaken('Another app is using the camera.', 'Close it, then come back.'),
  cameraFailed('The camera did not start.', 'Try again.'),
  photoFailed('The photo could not be taken.', 'Try again.'),
  filmFailed('The film could not go on.', 'What was filmed before is kept.'),
  filmFull('There is no room left for this film.', 'It was ended here and is kept.'),
  earsRefused('yfcm may not use the microphone.', 'This film has no sound. Allow it in the settings of the system.'),
  diskGone('The disk for films is not connected.', 'This film goes to the roll as usual.'),
  filmUnknown('This device cannot open this film.', 'Share it, and look at it elsewhere.'),
  filmAway('This film is not here now.', 'Connect the disk that it is on.'),
  diskFull('There is no room left for photos.', 'Free some, then try again.'),
  saveFailed('The photo could not be saved.', 'Try again.'),
  photosRefused('yfcm may not add to your photos.', 'It is safe in the roll of yfcm.'),
  shareFailed('This could not be shared.', 'Try again.'),
  printFailed('This could not be printed.', 'Share the PDF, or try again.'),
  openFailed('This file could not be opened.', 'Try another one.');

  const Trouble(this.what, this.out);
  final String what;
  final String out;
}

class YfTrouble implements Exception {
  YfTrouble(this.trouble, [Object? why]) {
    Log.say(trouble.name, why);
  }
  final Trouble trouble;

  @override
  String toString() => trouble.what;
}
