import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// What a link of yfcm asks for. The same links come from other apps, from widgets, tiles, shortcuts and the long press on
/// the icon.
enum LinkTo { camera, shoot, film, steal, roll, booth, settings, remote, near }

/// `yfcm://camera/ruby`, `yfcm://shoot`, and with more words `yfcm://shoot?camera=ruby&timer=3`.
@immutable
class YfLink {
  const YfLink(this.to, {this.id = '', this.words = const {}, this.whole = ''});

  final LinkTo to;

  /// What stands behind the first word: the camera, or a shot of the roll.
  final String id;
  final Map<String, String> words;

  /// The link as it came.
  final String whole;

  /// Null when it is no link of this kind. A link with a camera in it begins with `yfcm:look/` and is read elsewhere.
  static YfLink? read(String said) {
    final text = said.trim();
    if (!text.toLowerCase().startsWith('yfcm:') || text.length > 2000) return null;
    final u = Uri.tryParse(text.replaceFirst(RegExp('^yfcm:/*', caseSensitive: false), 'yfcm:///'));
    if (u == null || u.pathSegments.isEmpty) return null;
    final to = LinkTo.values.asNameMap()[u.pathSegments.first.toLowerCase()];
    if (to == null) return null;
    final id = u.pathSegments.length > 1 ? u.pathSegments[1] : '';
    if (to == LinkTo.camera && id.isEmpty) return null;
    return YfLink(to, id: id, words: u.queryParameters, whole: text);
  }
}

/// Follows a link. False when it was none of these, and then somebody else may know it.
typedef FollowLink = Future<bool> Function(GoRouter router, String link);

/// `main.dart` puts it in.
final followLinkProvider = Provider<FollowLink>(
  (ref) =>
      (_, _) async => false,
);

/// Pages for codes of another device, by the purpose in the code: where a scanned `yfcm:near/photos/...` leads. The page
/// gets the whole code in its word `code`.
final nearPagesProvider = Provider<Map<String, String>>((ref) => const {});
