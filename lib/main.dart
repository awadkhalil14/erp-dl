import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_windows/webview_windows.dart' as win;

const String kErpUrl = 'https://teamtrack.alwaysdata.net/erp/';

// Called by the native shell when the app goes to the background / loses focus.
// The web app then ends the session (server-side too) and shows the login page.
const String kLogoutHook = "window.__erpLogoutOnHide && window.__erpLogoutOnHide('shell');";

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ErpApp());
}

class ErpApp extends StatelessWidget {
  const ErpApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'ERP',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: const Color(0xFF1F5F8B), useMaterial3: true),
        home: defaultTargetPlatform == TargetPlatform.windows ? const WinHome() : const AndroidHome(),
      );
}

class AndroidHome extends StatefulWidget {
  const AndroidHome({super.key});
  @override
  State<AndroidHome> createState() => _AndroidHomeState();
}

class _AndroidHomeState extends State<AndroidHome> with WidgetsBindingObserver {
  late final WebViewController _c;
  bool _failed = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) => setState(() { _loading = true; _failed = false; }),
        onPageFinished: (_) => setState(() => _loading = false),
        onWebResourceError: (e) {
          if (e.isForMainFrame ?? true) setState(() { _failed = true; _loading = false; });
        },
      ))
      ..loadRequest(Uri.parse(kErpUrl));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Leaving the app ends the session, even if the WebView keeps the page alive.
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden || state == AppLifecycleState.inactive) {
      _c.runJavaScript(kLogoutHook);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          if (await _c.canGoBack()) await _c.goBack();
        },
        child: Scaffold(
          backgroundColor: Colors.white,
          body: SafeArea(
            child: Stack(children: [
              WebViewWidget(controller: _c),
              if (_loading && !_failed) const Center(child: CircularProgressIndicator()),
              if (_failed)
                Container(
                  color: Colors.white,
                  alignment: Alignment.center,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('لا يوجد اتصال بالإنترنت', style: TextStyle(fontSize: 20)),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () { setState(() { _failed = false; _loading = true; }); _c.loadRequest(Uri.parse(kErpUrl)); },
                      child: const Text('إعادة المحاولة'),
                    ),
                  ]),
                ),
            ]),
          ),
        ),
      );
}

class WinHome extends StatefulWidget {
  const WinHome({super.key});
  @override
  State<WinHome> createState() => _WinHomeState();
}

class _WinHomeState extends State<WinHome> with WidgetsBindingObserver {
  final _c = win.WebviewController();
  bool _ready = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_ready) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden || state == AppLifecycleState.inactive) {
      _c.executeJavaScript(kLogoutHook);
    }
  }

  Future<void> _init() async {
    try {
      await _c.initialize();
      await _c.loadUrl(kErpUrl);
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      if (mounted) setState(() => _err = 'تعذر فتح البرنامج: $e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.white,
        body: _err != null
            ? Center(child: Text(_err!))
            : !_ready
                ? const Center(child: CircularProgressIndicator())
                : win.Webview(_c),
      );
}
