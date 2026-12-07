import 'package:arc_pdf/arc_pdf.dart';
import 'package:arc_pdfium/arc_pdfium.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ArcPdfError preserves structured engine errors', () {
    const engineError = ArcPdfiumException(
      code: 'native-call',
      message: 'bad document',
      stack: 'stack',
    );

    final error = ArcPdfError.from(engineError);

    expect(error.code, 'native-call');
    expect(error.message, 'bad document');
    expect(error.stack, 'stack');
    expect(error.toString(), contains('ArcPdfError(native-call)'));
  });

  test('ArcPdfError wraps unknown errors', () {
    final error = ArcPdfError.from(StateError('broken'));

    expect(error.code, 'unknown');
    expect(error.message, contains('broken'));
  });
}
