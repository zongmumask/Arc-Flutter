import 'package:arc_pdfium/arc_pdfium.dart';

class PdfSize {
  const PdfSize(this.width, this.height);

  final double width;
  final double height;

  @override
  String toString() => '${width.toStringAsFixed(1)}x${height.toStringAsFixed(1)}';
}

class PdfPageRef {
  const PdfPageRef({
    required this.index,
    required this.size,
  });

  final int index;
  final PdfSize size;
}

class PdfRenderSummary {
  const PdfRenderSummary({
    required this.renderedBytes,
    required this.firstPixel,
  });

  final int renderedBytes;
  final List<int> firstPixel;

  bool get isNonEmpty => renderedBytes > 0;
}

class PdfPageLabel {
  const PdfPageLabel({
    required this.prefix,
    required this.count,
  });

  final String prefix;
  final int count;
}

class PdfDocumentInfo {
  const PdfDocumentInfo({
    required this.path,
    required this.pageCount,
    required this.pageSize,
    required this.render,
    required this.label,
  });

  factory PdfDocumentInfo.fromSmoke(ArcPdfiumSmokeResult result) {
    return PdfDocumentInfo(
      path: result.documentPath,
      pageCount: result.pageCount,
      pageSize: PdfSize(result.pageWidth, result.pageHeight),
      render: PdfRenderSummary(
        renderedBytes: result.renderedBytes,
        firstPixel: List<int>.unmodifiable(result.firstPixel),
      ),
      label: PdfPageLabel(prefix: result.labelPrefix, count: result.labelCount),
    );
  }

  final String path;
  final int pageCount;
  final PdfSize pageSize;
  final PdfRenderSummary render;
  final PdfPageLabel label;

  PdfPageRef get firstPage => PdfPageRef(index: 0, size: pageSize);

  @override
  String toString() => 'PdfDocumentInfo('
      'pages=$pageCount, size=$pageSize, renderedBytes=${render.renderedBytes}, '
      'labelPrefix=${label.prefix}, labels=${label.count})';
}
