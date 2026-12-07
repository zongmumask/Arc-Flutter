import 'package:arc_pdfium/arc_pdfium.dart';

class ArcPdfError implements Exception {
  const ArcPdfError({
    required this.code,
    required this.message,
    this.stack,
  });

  factory ArcPdfError.from(
    Object error, {
    String code = 'unknown',
  }) {
    if (error is ArcPdfiumException) {
      return ArcPdfError(
        code: error.code,
        message: error.message,
        stack: error.stack,
      );
    }
    return ArcPdfError(code: code, message: '$error');
  }

  final String code;
  final String message;
  final String? stack;

  @override
  String toString() => 'ArcPdfError($code): $message';
}
