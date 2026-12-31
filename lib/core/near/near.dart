/// A secret channel to another device of the person, over the local network only, and only after the person started it.
///
/// One device shows a code: [NearHost.open]. The other one types or scans it: [NearCode.read], then [joinNear]. Both get
/// a [NearChannel] for messages with a head in JSON and bytes, and `sendFile` and `takeFile` for files.
library;

export 'channel.dart' show NearChannel, NearMessage;
export 'code.dart';
export 'code_view.dart';
export 'files.dart';
export 'guest.dart';
export 'host.dart';
export 'name.dart';
