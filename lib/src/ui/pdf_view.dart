import 'package:arc_pdf/arc_pdf.dart';
import 'package:material_ui/material_ui.dart';

import 'pdf_page_view.dart';

class PdfView extends StatelessWidget {
  const PdfView({super.key, required this.preview});

  final PdfPagePreview preview;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = (constraints.maxWidth - 48).clamp(80.0, 1600.0).toDouble();
        final displayWidth = preview.width.toDouble().clamp(80.0, maxWidth).toDouble();
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 24),
          child: Center(
            child: PdfPageView(preview: preview, width: displayWidth),
          ),
        );
      },
    );
  }
}
