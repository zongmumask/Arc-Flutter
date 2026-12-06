import 'dart:io';

import 'package:arc_pdfium_flutter/arc_pdfium_flutter.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(const ArcPdfiumDemoApp());

class ArcPdfiumDemoApp extends StatelessWidget {
  const ArcPdfiumDemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Arc PDFium P1',
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo)),
      home: const SmokePage(),
    );
  }
}

class SmokePage extends StatefulWidget {
  const SmokePage({super.key});

  @override
  State<SmokePage> createState() => _SmokePageState();
}

class _SmokePageState extends State<SmokePage> {
  Future<String>? _future;

  @override
  void initState() {
    super.initState();
    _future = _runSmoke();
  }

  String get _fixturePath {
    final configured = Platform.environment['ARCPDF_SMOKE_PDF'];
    if (configured != null && File(configured).existsSync()) return configured;

    const relative = 'packages/arc_pdfium_flutter/test/fixtures/smoke.pdf';
    final direct = File(relative).absolute;
    if (direct.existsSync()) return direct.path;

    // When launched from the built .app, walk back from the executable to the
    // Flutter project root.
    var dir = File(Platform.resolvedExecutable).parent;
    for (var i = 0; i < 8; i++) {
      dir = dir.parent;
    }
    final fromBundle = File('${dir.path}/$relative');
    if (fromBundle.existsSync()) return fromBundle.path;
    return direct.path;
  }

  Future<String> _runSmoke() async {
    final engine = await ArcPdfiumFlutter.create();
    try {
      final result = await engine.smoke(_fixturePath);
      return result.toString();
    } finally {
      await engine.dispose();
    }
  }

  void _rerun() {
    final future = _runSmoke();
    setState(() => _future = future);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Arc PDFium P1 — macOS')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: FutureBuilder<String>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return SelectableText(
                'P1 FAILED\n${snapshot.error}',
                style: const TextStyle(color: Colors.red),
              );
            }
            return SelectableText(
              'P1 OK — PDFium loaded, extension called\n\n${snapshot.data}',
              style: Theme.of(context).textTheme.bodyLarge,
            );
          },
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _rerun,
        tooltip: 'Rerun smoke',
        child: const Icon(Icons.refresh),
      ),
    );
  }
}
