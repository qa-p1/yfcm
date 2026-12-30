import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// The whole app. The camera page is the first page and always dark; the rest follows the system.
class YfcmApp extends StatefulWidget {
  const YfcmApp({super.key});

  @override
  State<YfcmApp> createState() => _YfcmAppState();
}

class _YfcmAppState extends State<YfcmApp> {
  final _router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: Center(child: YfWordmark('yfcm'))),
      ),
    ],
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
  );
}
