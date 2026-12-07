import 'package:material_ui/material_ui.dart';

class PdfContentPane extends StatelessWidget {
  const PdfContentPane({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xffd9dce1),
      child: child,
    );
  }
}
