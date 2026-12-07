import 'package:arc_pdfium/arc_pdfium.dart';

import 'errors.dart';
import 'models.dart';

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
}
