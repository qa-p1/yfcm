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
