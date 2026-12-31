import 'package:flutter/gestures.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import 'booth/booth_page.dart';
import 'booth/page_doc.dart' show PageKind;
import 'booth/page_editor.dart';
import 'booth/print_page.dart';
import 'camera/camera_page.dart';
import 'camera/numbers_page.dart';
import 'roll/grid_page.dart';
import 'roll/roll_page.dart';
import 'shelf/shelf_page.dart';

/// The whole app. The camera page is the first page and always dark; the rest follows the system.
class YfcmApp extends StatefulWidget {
  const YfcmApp({super.key});

  @override
  State<YfcmApp> createState() => _YfcmAppState();
}

class _YfcmAppState extends State<YfcmApp> {
  final _router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const CameraPage()),
      GoRoute(path: '/numbers', builder: (_, _) => const NumbersPage()),
      GoRoute(
        path: '/roll/:id',
        pageBuilder: (_, s) => _over(s, RollPage(start: s.pathParameters['id']!)),
      ),
      GoRoute(path: '/roll', pageBuilder: (_, s) => _over(s, const GridPage())),
      GoRoute(path: '/booth', pageBuilder: (_, s) => _over(s, const BoothPage())),
      GoRoute(
        path: '/page',
        pageBuilder: (_, s) => _over(
          s,
          PageEditor(
            kind: PageKind.values.asNameMap()[s.uri.queryParameters['kind']] ?? PageKind.collage,
            ids: _ids(s),
            open: s.uri.queryParameters['open'],
          ),
        ),
      ),
      GoRoute(
        path: '/paper',
        pageBuilder: (_, s) => _over(s, PrintPage(ids: _ids(s))),
      ),
      GoRoute(path: '/shelf', pageBuilder: (_, s) => _sheet(s, const ShelfPage())),
    ],
  );

  static List<String> _ids(GoRouterState s) => [
    for (final id in (s.uri.queryParameters['ids'] ?? '').split(','))
      if (id.isNotEmpty) id,
  ];

  /// A page that fades in while the photo that was tapped grows into it. The camera stays alive behind it.
  static Page<void> _over(GoRouterState s, Widget child) => CustomTransitionPage(
    key: s.pageKey,
    opaque: false,
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    transitionsBuilder: (context, a, _, child) => FadeTransition(opacity: a, child: child),
    child: child,
  );

  /// A sheet from below over the live picture.
  static Page<void> _sheet(GoRouterState s, Widget child) => CustomTransitionPage(
    key: s.pageKey,
    opaque: false,
    barrierDismissible: true,
    transitionDuration: const Duration(milliseconds: 380),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    transitionsBuilder: (context, a, _, child) => context.yfCalm
        ? FadeTransition(opacity: a, child: child)
        : SlideTransition(
            position: Tween(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(CurvedAnimation(parent: a, curve: YfMotion.curve)),
            child: child,
          ),
    child: child,
  );

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'yfcm',
    debugShowCheckedModeBanner: false,
    scrollBehavior: const _Pulled(),
    theme: yfTheme(YfBrand.yfcm.light),
    darkTheme: yfTheme(YfBrand.yfcm.dark),
    routerConfig: _router,
  );
}

/// A mouse pulls pages and lists as a finger does. Flutter leaves that out on computers, where only the wheel scrolls.
class _Pulled extends MaterialScrollBehavior {
  const _Pulled();
  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();
}
