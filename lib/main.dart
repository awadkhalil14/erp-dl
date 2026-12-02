import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_windows/webview_windows.dart' as win;
import 'package:printing/printing.dart';

const String kRemote = 'https://teamtrack.alwaysdata.net';
const int kPort = 38517;
// The app opens from a small server inside the app, so it starts with no internet.
// /erp/api goes to the real server; the pages come from the live site when it is reachable (saved on the device) and from the device otherwise.
String kErpUrl = 'http://127.0.0.1:$kPort/erp/';

class LocalErp {
  static HttpServer? _srv;
  static late Directory _dir;
  static final HttpClient _hc = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  static DateTime _remoteDownUntil = DateTime.fromMillisecondsSinceEpoch(0);

  static Future<void> start() async {
    _dir = Directory('${(await getApplicationSupportDirectory()).path}/webcache');
    await _dir.create(recursive: true);
    for (var p = kPort; p < kPort + 6 && _srv == null; p++) {
      try {
        _srv = await HttpServer.bind(InternetAddress.loopbackIPv4, p);
        kErpUrl = 'http://127.0.0.1:$p/erp/';
      } catch (_) {}
    }
    _srv?.listen((r) { _handle(r).catchError((_) {}); });
  }

  static const _types = {
    'html': 'text/html; charset=utf-8', 'js': 'application/javascript; charset=utf-8', 'css': 'text/css; charset=utf-8',
    'png': 'image/png', 'svg': 'image/svg+xml', 'webmanifest': 'application/manifest+json', 'json': 'application/json',
  };

  static Future<void> _handle(HttpRequest req) async {
    final path = req.uri.path;
    if (path == '/' || path == '/erp') { req.response.redirect(Uri.parse('/erp/')); return; }
    if (path.startsWith('/erp/api')) return _proxy(req);
    return _static(req);
  }

  static Future<void> _drop(HttpRequest req) async {
    // Same effect as no network: the page's fetch() fails, and the web app switches to its offline mode.
    try { final s = await req.response.detachSocket(writeHeaders: false); s.destroy(); } catch (_) {}
  }

  static Future<void> _proxy(HttpRequest req) async {
    try {
      final body = await req.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
      final out = await _hc.openUrl(req.method, Uri.parse(kRemote + req.uri.toString()));
      out.followRedirects = false;
      req.headers.forEach((n, vs) {
        final l = n.toLowerCase();
        if (l == 'host' || l == 'content-length' || l == 'connection' || l == 'accept-encoding' || l == 'origin' || l == 'referer') return;
        for (final v in vs) { out.headers.add(n, v); }
      });
      if (body.isNotEmpty) { out.add(body); }
      final resp = await out.close().timeout(const Duration(seconds: 60));
      req.response.statusCode = resp.statusCode;
      resp.headers.forEach((n, vs) {
        final l = n.toLowerCase();
        if (l == 'transfer-encoding' || l == 'content-encoding' || l == 'content-length' || l == 'connection' || l == 'set-cookie') return;
        for (final v in vs) { req.response.headers.add(n, v); }
      });
      for (final c in resp.headers[HttpHeaders.setCookieHeader] ?? <String>[]) {
        final fixed = c.split(';').map((x) => x.trim()).where((x) {
          final l = x.toLowerCase();
          return l != 'secure' && !l.startsWith('domain=');
        }).join('; ');
        req.response.headers.add(HttpHeaders.setCookieHeader, fixed);
      }
      await resp.pipe(req.response);
    } catch (_) {
      await _drop(req);
    }
  }

  static String _key(Uri u) => u.toString().replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

  static Future<void> _send(HttpRequest req, List<int> bytes, String name) async {
    final ext = name.contains('.') ? name.split('.').last : 'html';
    req.response.headers.set('content-type', _types[ext] ?? 'application/octet-stream');
    req.response.headers.set('cache-control', 'no-store');
    req.response.add(bytes);
    await req.response.close();
  }

  static Future<void> _static(HttpRequest req) async {
    var rel = req.uri.path.replaceFirst('/erp/', '');
    if (rel.isEmpty) rel = 'index.html';
    if (rel.contains('..')) { req.response.statusCode = 404; await req.response.close(); return; }
    final file = File('${_dir.path}/${_key(Uri(path: rel, query: req.uri.query.isEmpty ? null : req.uri.query))}');
    if (DateTime.now().isAfter(_remoteDownUntil)) {
      try {
        final out = await _hc.getUrl(Uri.parse('$kRemote/erp/${rel == 'index.html' ? '' : rel}${req.uri.hasQuery ? '?${req.uri.query}' : ''}'));
        final resp = await out.close().timeout(const Duration(seconds: 4));
        if (resp.statusCode == 200) {
          final bytes = await resp.fold<List<int>>(<int>[], (a, b) => a..addAll(b)).timeout(const Duration(seconds: 15));
          try { await file.writeAsBytes(bytes, flush: true); } catch (_) {}
          return _send(req, bytes, rel);
        }
        await resp.drain();
      } catch (_) {
        _remoteDownUntil = DateTime.now().add(const Duration(seconds: 20));
      }
    }
    if (await file.exists()) return _send(req, await file.readAsBytes(), rel);
    try {
      final d = await rootBundle.load('assets/web/$rel');
      return _send(req, d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes), rel);
    } catch (_) {
      req.response.statusCode = 404;
      await req.response.close();
    }
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LocalErp.start();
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
      ..addJavaScriptChannel('ErpNative', onMessageReceived: (m) => _onNative(m.message))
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

  // The web app sends {type: 'print'|'pdf', name, data(base64 pdf)} through this channel.
  Future<void> _onNative(String message) async {
    try {
      final m = jsonDecode(message) as Map<String, dynamic>;
      final bytes = base64Decode(m['data'] as String);
      final name = ((m['name'] as String?) ?? '').isNotEmpty ? m['name'] as String : 'invoice.pdf';
      if (m['type'] == 'print') {
        await Printing.layoutPdf(onLayout: (_) async => bytes);
      } else {
        await Printing.sharePdf(bytes: bytes, filename: name);
      }
    } catch (_) {}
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
