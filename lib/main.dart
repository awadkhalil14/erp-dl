import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

const String kErpUrl = 'https://teamtrack.alwaysdata.net/erp/';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ErpApp());
}

class ErpApp extends StatelessWidget {
  const ErpApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'عوض خليل للمنظفات',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF0D6E6E), useMaterial3: true),
      home: const ErpHome(),
    );
  }
}

class ErpHome extends StatefulWidget {
  const ErpHome({super.key});
  @override
  State<ErpHome> createState() => _ErpHomeState();
}

class _ErpHomeState extends State<ErpHome> {
  InAppWebViewController? _c;
  bool _failed = false;
  bool _loading = true;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_c != null && await _c!.canGoBack()) {
          await _c!.goBack();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Stack(children: [
            InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri(kErpUrl)),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                domStorageEnabled: true,
                useShouldOverrideUrlLoading: false,
                supportZoom: false,
              ),
              onWebViewCreated: (c) => _c = c,
              onLoadStart: (c, u) => setState(() { _loading = true; _failed = false; }),
              onLoadStop: (c, u) => setState(() => _loading = false),
              onReceivedError: (c, req, err) {
                if (req.isForMainFrame ?? true) {
                  setState(() { _failed = true; _loading = false; });
                }
              },
            ),
            if (_loading && !_failed)
              const Center(child: CircularProgressIndicator()),
            if (_failed)
              Container(
                color: Colors.white,
                alignment: Alignment.center,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('لا يوجد اتصال بالإنترنت', style: TextStyle(fontSize: 20)),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () { setState(() { _failed = false; _loading = true; }); _c?.loadUrl(urlRequest: URLRequest(url: WebUri(kErpUrl))); },
                    child: const Text('إعادة المحاولة'),
                  ),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}
