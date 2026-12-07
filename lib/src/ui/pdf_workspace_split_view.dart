import 'package:material_ui/material_ui.dart';

class PdfWorkspaceSplitView extends StatelessWidget {
  const PdfWorkspaceSplitView({
    super.key,
    required this.sidebar,
    required this.content,
    required this.inspector,
  });

  final Widget sidebar;
  final Widget content;
  final Widget inspector;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(width: 240, child: sidebar),
        const VerticalDivider(width: 1),
        Expanded(child: content),
        const VerticalDivider(width: 1),
        SizedBox(width: 280, child: inspector),
      ],
    );
  }
}
