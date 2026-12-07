import 'dart:typed_data';

import 'package:arc_pdfium/arc_pdfium.dart';

class PdfPagePreview {
  const PdfPagePreview._({
    required this.path,
    required this.pageIndex,
    required this.width,
    required this.height,
    required this.stride,
    required this.pixels,
  });

  factory PdfPagePreview.fromNative(ArcPdfPagePreview native) {
    return PdfPagePreview._(
      path: native.path,
      pageIndex: native.pageIndex,
      width: native.width,
      height: native.height,
      stride: native.stride,
      pixels: native.pixels,
    );
  }

  final String path;
  final int pageIndex;
  final int width;
  final int height;
  final int stride;
  final Uint8List pixels;

  double get aspectRatio => width / height;
}
