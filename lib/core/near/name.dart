import 'dart:io';

import '../words.dart';

/// How this device calls itself to another one of the same person. Phones do not tell apps their name.
String ownName() {
  final host = Platform.localHostname.split('.').first;
  if (Platform.isIOS) return 'iPhone or iPad'.t;
  if (Platform.isAndroid) return 'Android phone'.t;
  if (host.isEmpty || host == 'localhost') return 'Computer'.t;
  return host;
}
