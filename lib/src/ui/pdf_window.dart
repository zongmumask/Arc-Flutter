import 'package:arc_pdf/arc_pdf.dart';
import 'package:material_ui/material_ui.dart';

import 'pdf_content_pane.dart';
import 'pdf_inspector_pane.dart';
import 'pdf_sidebar_pane.dart';
import 'pdf_view.dart';
import 'pdf_workspace_split_view.dart';

class PdfWindow extends StatefulWidget {
  const PdfWindow({super.key, required this.documentPath});

  final String documentPath;

  @override
  State<PdfWindow> createState() => _PdfWindowState();
}

class _PdfWindowState extends State<PdfWindow> {
  Future<PdfPagePreview>? _preview;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant PdfWindow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.documentPath != widget.documentPath) _load();
  }

  void _load() {
    final future = PdfDocument.previewPage(widget.documentPath, scale: 1.5)
        .then((preview) {
      debugPrint(
        'PDF preview loaded: page=${preview.pageIndex + 1}, '
        'size=${preview.width}x${preview.height}, bytes=${preview.pixels.length}',
      );
      return preview;
    });
    setState(() {
      _preview = future;
    });
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    return Scaffold(
      appBar: AppBar(
        title: Text('Arc PDF — ${widget.documentPath.split('/').last}'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Reload preview',
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: PdfWorkspaceSplitView(
        sidebar: const PdfSidebarPane(),
        inspector: const PdfInspectorPane(),
        content: PdfContentPane(
          child: FutureBuilder<PdfPagePreview>(
            future: preview,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError || !snapshot.hasData) {
                return Center(
                  child: SelectableText(
                    'Preview failed\n${snapshot.error}',
                    style: const TextStyle(color: Colors.red),
                  ),
                );
              }
              return PdfView(preview: snapshot.data!);
            },
          ),
        ),
      ),
    );
  }
}
