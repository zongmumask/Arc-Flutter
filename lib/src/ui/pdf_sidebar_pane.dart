import 'package:material_ui/material_ui.dart';

class PdfSidebarPane extends StatelessWidget {
  const PdfSidebarPane({super.key});

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xfff5f5f7),
      child: Center(
        child: Text(
          'Sidebar',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
    );
  }
}
