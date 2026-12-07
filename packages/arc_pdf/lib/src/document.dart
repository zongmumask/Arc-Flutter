import 'package:arc_pdfium/arc_pdfium.dart';

import 'errors.dart';
import 'models.dart';
import 'preview.dart';

class PdfDocument {
  const PdfDocument._(this.info);

  final PdfDocumentInfo info;

  int get pageCount => info.pageCount;
  PdfSize get pageSize => info.pageSize;

  static Future<PdfDocument> inspect(String documentPath) async {
    try {
      final engine = await ArcPdfiumEngine.instance;
      final result = await engine.smoke(documentPath);
      return PdfDocument._(PdfDocumentInfo.fromSmoke(result));
    } catch (error) {
      throw ArcPdfError.from(error, code: 'document-inspect');
    }
  }

  static Future<PdfPagePreview> previewPage(
    String documentPath, {
    int pageIndex = 0,
    double scale = 1.5,
  }) async {
    try {
      final engine = await ArcPdfiumEngine.instance;
      final result = await engine.renderPreview(
        documentPath,
        pageIndex: pageIndex,
        scale: scale,
      );
      return PdfPagePreview.fromNative(result);
    } catch (error) {
      throw ArcPdfError.from(error, code: 'page-preview');
    }
  }
}
