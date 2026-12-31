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
  openFailed('This file could not be opened.', 'Try another one.'),
  filmStrange('This device cannot open films of this kind.', 'The film itself is safe.'),
  musicStrange('This device cannot play music of this kind.', 'Try MP3, WAV, FLAC or M4A.'),
  exportFailed('The film could not be made.', 'Try again.'),
  exportStopped('It was stopped.', 'Nothing was made.'),
  nearNobody('The other device was not found.', 'Both need the same Wi-Fi, and its page must be open.'),
  nearWrongCode('That is not its code.', 'Look at the other device and try again.'),
  nearOther('The other device waits for something else.', 'Open the same page on both.'),
  nearGone('The other device is gone.', 'Connect again.'),
  nearFull('There is no room left on the other device.', 'Free some there, then send them again.'),
  nearFailed('The devices could not talk to each other.', 'Try again.');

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
