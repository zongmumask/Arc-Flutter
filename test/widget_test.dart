import 'package:arc_pdf/arc_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PdfDocumentInfo formats the acceptance summary', () {
    const info = PdfDocumentInfo(
      path: 'fixture.pdf',
      pageCount: 1,
      pageSize: PdfSize(595.3, 841.9),
      render: PdfRenderSummary(
        renderedBytes: 1234,
        firstPixel: <int>[255, 255, 255, 255],
      ),
      label: PdfPageLabel(prefix: 'P1-', count: 1),
    );

    expect(info.render.isNonEmpty, isTrue);
    expect(info.firstPage.index, 0);
    expect(info.firstPage.size, same(info.pageSize));
    expect(info.toString(), contains('pages=1'));
    expect(info.toString(), contains('labelPrefix=P1-'));
  });
}
