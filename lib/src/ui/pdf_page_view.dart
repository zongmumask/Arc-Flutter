import 'dart:async';
import 'dart:ui' as ui;

import 'package:arc_pdf/arc_pdf.dart';
import 'package:material_ui/material_ui.dart';

class PdfPageView extends StatefulWidget {
  const PdfPageView({
    super.key,
    required this.preview,
    required this.width,
  });

  final PdfPagePreview preview;
  final double width;

  @override
  State<PdfPageView> createState() => _PdfPageViewState();
}

class _PdfPageViewState extends State<PdfPageView> {
  ui.Image? _image;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant PdfPageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.preview != widget.preview) _load();
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final previous = _image;
    try {
      final image = await _decode(widget.preview);
      if (!mounted) {
        image.dispose();
        return;
      }
      setState(() {
        _image = image;
        _error = null;
      });
      previous?.dispose();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
      });
    }
  }

  Future<ui.Image> _decode(PdfPagePreview preview) {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      preview.pixels,
      preview.width,
      preview.height,
      ui.PixelFormat.rgba8888,
      completer.complete,
      rowBytes: preview.stride,
    );
    return completer.future;
  }

  @override
  Widget build(BuildContext context) {
    final width = widget.width;
    final height = width / widget.preview.aspectRatio;
    if (_error != null) {
      return SizedBox(
        width: width,
        height: height,
        child: Center(child: Text('Preview failed: $_error')),
      );
    }
    final image = _image;
    if (image == null) {
      return SizedBox(
        width: width,
        height: height,
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: RawImage(image: image, fit: BoxFit.contain),
    );
  }
}
