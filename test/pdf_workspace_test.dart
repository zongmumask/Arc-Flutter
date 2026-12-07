import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:arc_pdf_flutter/src/ui/pdf_inspector_pane.dart';
import 'package:arc_pdf_flutter/src/ui/pdf_sidebar_pane.dart';
import 'package:arc_pdf_flutter/src/ui/pdf_workspace_split_view.dart';

void main() {
  testWidgets('workspace split view keeps sidebar and inspector slots', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: PdfWorkspaceSplitView(
          sidebar: PdfSidebarPane(),
          content: SizedBox.expand(),
          inspector: PdfInspectorPane(),
        ),
      ),
    );

    expect(find.text('Sidebar'), findsOneWidget);
    expect(find.text('Inspector'), findsOneWidget);
  });
}
