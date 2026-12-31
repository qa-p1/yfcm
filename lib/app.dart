import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import 'around/about_page.dart';
import 'around/errand/errand_pages.dart';
import 'around/remote/remote_page.dart';
import 'around/settings_page.dart';
import 'around/speaking.dart';
import 'booth/booth_page.dart';
import 'booth/page_doc.dart' show PageKind;
import 'booth/page_editor.dart';
import 'booth/print_page.dart';
import 'camera/camera_page.dart';
import 'camera/numbers_page.dart';
import 'camera/prints.dart';
import 'core/errand.dart';
import 'core/film/job_view.dart';
import 'core/words.dart';
import 'edit/cut/cut_page.dart';
import 'edit/cut/slides_page.dart';
import 'edit/edit_page.dart';
import 'roll/between_page.dart';
import 'roll/bring_in.dart';
import 'roll/burst_page.dart';
import 'desk/backup_page.dart';
import 'desk/batch_page.dart';
import 'desk/compare_page.dart';
import 'desk/door.dart';
import 'desk/keys_page.dart';
import 'desk/shell.dart';
import 'roll/collections_page.dart';
import 'roll/data_page.dart';
import 'roll/grid_page.dart';
import 'roll/moment_page.dart';
import 'roll/roll_page.dart';
import 'roll/map_page.dart';
import 'roll/mine_page.dart';
import 'roll/quiet_work.dart';
import 'roll/private_page.dart';
import 'roll/room_page.dart';
import 'roll/same_page.dart';
import 'roll/search_page.dart';
import 'roll/word_page.dart';
import 'roll/year_page.dart';
import 'shelf/arrange.dart';
import 'shelf/grow.dart';
import 'shelf/one_camera.dart';
import 'shelf/shelf_page.dart';
import 'shelf/try_all.dart';
import 'shelf/waiting_page.dart';
import 'steal/builder_page.dart';
import 'steal/door.dart';
import 'steal/scan_page.dart';
import 'steal/steal_page.dart';

/// The whole app. The camera page is the first page and always dark; the rest follows the system.
class YfcmApp extends StatefulWidget {
  const YfcmApp({super.key, this.errand = Errand.none});
  final Errand errand;

  @override
  State<YfcmApp> createState() => _YfcmAppState();
}

class _YfcmAppState extends State<YfcmApp> {
  final _words = GlobalKey<ScaffoldMessengerState>();
  late final _router = GoRouter(
    // Pictures of a page are taken without a finger that goes there.
    initialLocation: kDebugMode ? Platform.environment['YFCM_PAGE'] ?? '/' : '/',
    redirect: (_, s) => widget.errand.way(s.uri),
    routes: [
      GoRoute(path: '/since', pageBuilder: (_, s) => _over(s, const SincePage())),
      GoRoute(path: '/closed', pageBuilder: (_, s) => _over(s, const ClosedPage())),
      GoRoute(path: '/', builder: (_, _) => const CameraPage()),
      GoRoute(path: '/numbers', builder: (_, _) => const NumbersPage()),
      GoRoute(
        path: '/roll/:id',
        pageBuilder: (_, s) => _over(
          s,
          RollPage(start: s.pathParameters['id']!, within: s.extra is List<String> ? s.extra! as List<String> : null),
        ),
      ),
      GoRoute(path: '/collections', pageBuilder: (_, s) => _over(s, const CollectionsPage())),
      GoRoute(
        path: '/album',
        pageBuilder: (_, s) =>
            _over(s, AlbumPage(name: s.uri.queryParameters['name'] ?? '', roll: s.uri.queryParameters['roll'])),
      ),
      GoRoute(
        path: '/search',
        pageBuilder: (_, s) => _over(s, SearchPage(ask: s.uri.queryParameters['for'] ?? '')),
      ),
      GoRoute(path: '/room', pageBuilder: (_, s) => _over(s, const RoomPage())),
      GoRoute(path: '/same', pageBuilder: (_, s) => _over(s, const SamePage())),
      GoRoute(path: '/private', pageBuilder: (_, s) => _over(s, const PrivatePage())),
      GoRoute(path: '/places', pageBuilder: (_, s) => _over(s, const MapPage())),
      GoRoute(path: '/year', pageBuilder: (_, s) => _over(s, const YearPage())),
      GoRoute(path: '/mine', pageBuilder: (_, s) => _over(s, const MinePage())),
      GoRoute(path: '/word', pageBuilder: (_, s) => _over(s, const WordPage())),
      GoRoute(
        path: '/near',
        pageBuilder: (_, s) => _over(s, BetweenPage(code: s.uri.queryParameters['code'])),
      ),
      GoRoute(path: '/bin', pageBuilder: (_, s) => _over(s, const BinPage())),
      GoRoute(path: '/data/:id', pageBuilder: (_, s) => _over(s, DataPage(s.pathParameters['id']!))),
      GoRoute(
        path: '/burst/:id',
        pageBuilder: (_, s) => _over(s, BurstPage(id: s.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/moment/:id',
        pageBuilder: (_, s) => _over(s, MomentPage(id: s.pathParameters['id']!)),
      ),
      GoRoute(path: '/roll', pageBuilder: (_, s) => _over(s, const GridPage())),
      GoRoute(
        path: '/edit/:id',
        pageBuilder: (_, s) => _over(s, EditPage(id: s.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/cut/:id',
        pageBuilder: (_, s) => _over(s, CutPage(id: s.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/slides',
        pageBuilder: (_, s) => _over(s, SlidesPage(ids: _ids(s))),
      ),
      GoRoute(
        path: '/steal',
        pageBuilder: (_, s) => _over(s, StealPage(photos: [...?s.uri.queryParametersAll['from']])),
      ),
      GoRoute(
        path: '/build',
        pageBuilder: (_, s) => _over(s, BuilderPage(own: s.uri.queryParameters['own'] ?? '')),
      ),
      GoRoute(path: '/scan', pageBuilder: (_, s) => _over(s, const ScanPage())),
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
        pageBuilder: (_, s) => _over(s, PaperPage(ids: _ids(s))),
      ),
      GoRoute(path: '/shelf', pageBuilder: (_, s) => _sheet(s, const ShelfPage())),
      GoRoute(
        path: '/shelf/:id',
        pageBuilder: (_, s) => growPage(s, OneCamera(id: s.pathParameters['id']!)),
      ),
      GoRoute(path: '/arrange', pageBuilder: (_, s) => _over(s, const ArrangeRoom())),
      GoRoute(path: '/all', pageBuilder: (_, s) => _over(s, const TryAllPage())),
      GoRoute(
        path: '/all/:id',
        pageBuilder: (_, s) => _over(s, TryAllPage(shot: s.pathParameters['id'])),
      ),
      GoRoute(path: '/waiting', pageBuilder: (_, s) => _over(s, const WaitingPage())),
      GoRoute(
        path: '/print/:id',
        pageBuilder: (_, s) => _over(s, PrintPage(id: s.pathParameters['id']!)),
      ),
      GoRoute(path: '/batch', pageBuilder: (_, s) => _over(s, const BatchPage())),
      GoRoute(path: '/compare/:id', pageBuilder: (_, s) => _over(s, ComparePage(s.pathParameters['id']!))),
      GoRoute(path: '/keys', pageBuilder: (_, s) => _over(s, const KeysPage())),
      GoRoute(path: '/settings', pageBuilder: (_, s) => _over(s, const SettingsPage())),
      GoRoute(
        path: '/remote',
        pageBuilder: (_, s) => _over(s, RemotePage(code: s.uri.queryParameters['code'])),
      ),
      GoRoute(path: '/about', pageBuilder: (_, s) => _over(s, const AboutPage())),
      GoRoute(path: '/licences', pageBuilder: (_, s) => _over(s, const LicencesPage())),
      GoRoute(path: '/log', pageBuilder: (_, s) => _over(s, const LogPage())),
      GoRoute(path: '/backup', pageBuilder: (_, s) => _over(s, const BackupPage())),
    ],
  );

  /// The camera page is seen. Nothing lies over the picture there.
  final _shooting = ValueNotifier(true);
  void _went() => _shooting.value = _router.routerDelegate.currentConfiguration.uri.path == '/';

  @override
  void initState() {
    super.initState();
    _router.routerDelegate.addListener(_went);
  }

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
              // Where it stands as a panel on the left, it comes from the left.
              begin: hasPanel(MediaQuery.sizeOf(context)) ? const Offset(-1, 0) : const Offset(0, 1),
              end: Offset.zero,
            ).animate(CurvedAnimation(parent: a, curve: YfMotion.curve)),
            child: child,
          ),
    child: child,
  );

  @override
  void dispose() {
    _router.dispose();
    _shooting.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Speaking(builder: _app);

  Widget _app(BuildContext context, Locale locale) => MaterialApp.router(
    title: 'yfcm',
    locale: locale,
    supportedLocales: [for (final l in languages.keys) Locale(l)],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    debugShowCheckedModeBanner: false,
    scrollBehavior: const _Pulled(),
    theme: yfTheme(YfBrand.yfcm.light),
    darkTheme: yfTheme(YfBrand.yfcm.dark),
    routerConfig: _router,
    scaffoldMessengerKey: _words,
    builder: (_, child) => widget.errand.closed
        ? ErrandGuard(router: _router, child: child!)
        : JobsPill(
            sheet: () => _router.routerDelegate.navigatorKey.currentContext,
            hidden: _shooting,
            child: QuietWork(
              child: isDesk
                  ? DeskShell(router: _router, words: _words, child: child!)
                  : HandedDoor(
                      router: _router,
                      onPhotos: (context, ref, paths) => bringFiles(context, ref, [for (final p in paths) File(p)]),
                      child: child!,
                    ),
            ),
          ),
  );
}

/// A mouse pulls pages and lists as a finger does. Flutter leaves that out on computers, where only the wheel scrolls.
class _Pulled extends MaterialScrollBehavior {
  const _Pulled();
  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();
}
