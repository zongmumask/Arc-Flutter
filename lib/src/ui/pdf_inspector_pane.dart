import 'package:material_ui/material_ui.dart';

class PdfInspectorPane extends StatelessWidget {
  const PdfInspectorPane({super.key});

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xfff7f7f9),
      child: Center(
        child: Text(
          'Inspector',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
    );
  }
}
