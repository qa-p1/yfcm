import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import 'camera/camera_page.dart';
import 'camera/numbers_page.dart';
import 'edit/edit_page.dart';
import 'roll/bring_in.dart';
import 'roll/grid_page.dart';
import 'roll/roll_page.dart';
import 'shelf/shelf_page.dart';
import 'steal/builder_page.dart';
import 'steal/door.dart';
import 'steal/scan_page.dart';
import 'steal/steal_page.dart';

/// The whole app. The camera page is the first page and always dark; the rest follows the system.
class YfcmApp extends StatefulWidget {
  const YfcmApp({super.key});

  @override
  State<YfcmApp> createState() => _YfcmAppState();
}

class _YfcmAppState extends State<YfcmApp> {
  late final _router = GoRouter(
    // Pictures of a page are taken without a finger that goes there.
    initialLocation: kDebugMode ? Platform.environment['YFCM_PAGE'] ?? '/' : '/',
    routes: [
      GoRoute(path: '/', builder: (_, _) => const CameraPage()),
      GoRoute(path: '/numbers', builder: (_, _) => const NumbersPage()),
      GoRoute(
        path: '/roll/:id',
        pageBuilder: (_, s) => _over(s, RollPage(start: s.pathParameters['id']!)),
      ),
      GoRoute(path: '/roll', pageBuilder: (_, s) => _over(s, const GridPage())),
      GoRoute(
        path: '/edit/:id',
        pageBuilder: (_, s) => _over(s, EditPage(id: s.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/steal',
        pageBuilder: (_, s) => _over(s, StealPage(photos: [...?s.uri.queryParametersAll['from']])),
      ),
      GoRoute(
        path: '/build',
        pageBuilder: (_, s) => _over(s, BuilderPage(own: s.uri.queryParameters['own'] ?? '')),
      ),
      GoRoute(
        path: '/yours',
        builder: (_, _) => const Scaffold(body: SafeArea(child: YoursPage())),
      GoRoute(path: '/scan', pageBuilder: (_, s) => _over(s, const ScanPage())),
      GoRoute(path: '/shelf', pageBuilder: (_, s) => _sheet(s, const ShelfPage())),
    ],
  );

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
    theme: yfTheme(YfBrand.yfcm.light),
    darkTheme: yfTheme(YfBrand.yfcm.dark),
    routerConfig: _router,
    builder: (_, child) => HandedDoor(
      router: _router,
      onPhotos: (context, ref, paths) => bringFiles(context, ref, [for (final p in paths) File(p)]),
      child: child!,
    ),
  );
}
