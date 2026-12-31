import 'log.dart';

/// What goes wrong, in a short plain sentence and with a way out. The text of an exception goes into the log only.
enum Trouble {
  noCard('This device cannot draw the pictures.', 'Update the system, then try again.'),
  noCamera('No camera was found.', 'Connect one, or open a photo.'),
  cameraRefused('yfcm may not use the camera.', 'Allow it in the settings of the system.'),
  cameraTaken('Another app is using the camera.', 'Close it, then come back.'),
  cameraFailed('The camera did not start.', 'Try again.'),
  photoFailed('The photo could not be taken.', 'Try again.'),
  diskFull('There is no room left for photos.', 'Free some, then try again.'),
  saveFailed('The photo could not be saved.', 'Try again.'),
  photosRefused('yfcm may not add to your photos.', 'It is safe in the roll of yfcm.'),
  shareFailed('This could not be shared.', 'Try again.'),
  printFailed('This could not be printed.', 'Share the PDF, or try again.'),
  openFailed('This file could not be opened.', 'Try another one.'),
  filmStrange('This device cannot open films of this kind.', 'The film itself is safe.'),
  musicStrange('This device cannot play music of this kind.', 'Try MP3, WAV, FLAC or M4A.'),
  exportFailed('The film could not be made.', 'Try again.'),
  exportStopped('It was stopped.', 'Nothing was made.');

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
