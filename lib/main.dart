import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'src/ui/pdf_window.dart';

void main() {
  runApp(ArcPdfApp(documentPath: _resolveDocumentPath()));
}

String _resolveDocumentPath() {
  final configured = Platform.environment['ARCPDF_DOCUMENT'] ??
      Platform.environment['ARCPDF_SMOKE_PDF'];
  if (configured != null && File(configured).existsSync()) return configured;

  const relative = 'packages/arc_pdfium/test/fixtures/smoke.pdf';
  final direct = File(relative).absolute;
  if (direct.existsSync()) return direct.path;

  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 8; i++) {
    dir = dir.parent;
  }
  final fromBundle = File('${dir.path}/$relative');
  if (fromBundle.existsSync()) return fromBundle.path;
  return direct.path;
}

class ArcPdfApp extends StatelessWidget {
  const ArcPdfApp({super.key, required this.documentPath});

  final String documentPath;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Arc PDF',
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo)),
      home: PdfWindow(documentPath: documentPath),
    );
  }
}
