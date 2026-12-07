import 'dart:io';

import 'package:arc_pdf/arc_pdf.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(const ArcPdfiumDemoApp());

class ArcPdfiumDemoApp extends StatelessWidget {
  const ArcPdfiumDemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Arc PDF',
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
    _future = _inspectDocument();
  }

  String get _fixturePath {
    final configured = Platform.environment['ARCPDF_SMOKE_PDF'];
    if (configured != null && File(configured).existsSync()) return configured;

    const relative = 'packages/arc_pdfium/test/fixtures/smoke.pdf';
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

  Future<String> _inspectDocument() async {
    final document = await PdfDocument.inspect(_fixturePath);
    return document.info.toString();
  }

  void _rerun() {
    final future = _inspectDocument();
    setState(() => _future = future);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Arc PDF — macOS')),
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
                'INSPECT FAILED\n${snapshot.error}',
                style: const TextStyle(color: Colors.red),
              );
            }
            return SelectableText(
              'Document inspected through arc_pdf\n\n${snapshot.data}',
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
