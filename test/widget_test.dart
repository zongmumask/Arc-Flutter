import 'package:arc_pdfium_flutter/arc_pdfium_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('smoke result formats the P1 acceptance summary', () {
    const result = ArcPdfiumSmokeResult(
      documentPath: 'fixture.pdf',
      pageCount: 1,
      pageWidth: 595.3,
      pageHeight: 841.9,
      renderedBytes: 1234,
      firstPixel: <int>[255, 255, 255, 255],
      labelPrefix: 'P1-',
      labelCount: 1,
    );

    expect(result.rendered, isTrue);
    expect(result.toString(), contains('pages=1'));
    expect(result.toString(), contains('labelPrefix=P1-'));
  });
}
