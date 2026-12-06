import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import 'arc_pdfium_bindings.dart';

/// Result of the P1 smoke: open -> render -> extension readback -> close.
class ArcPdfiumSmokeResult {
  const ArcPdfiumSmokeResult({
    required this.documentPath,
    required this.pageCount,
    required this.pageWidth,
    required this.pageHeight,
    required this.renderedBytes,
    required this.firstPixel,
    required this.labelPrefix,
    required this.labelCount,
  });

  final String documentPath;
  final int pageCount;
  final double pageWidth;
  final double pageHeight;
  final int renderedBytes;
  final List<int> firstPixel;
  final String labelPrefix;
  final int labelCount;

  bool get rendered => renderedBytes > 0;

  @override
  String toString() => 'ArcPdfiumSmokeResult('
      'pages=$pageCount, size=${pageWidth.toStringAsFixed(1)}x'
      '${pageHeight.toStringAsFixed(1)}, renderedBytes=$renderedBytes, '
      'firstPixel=$firstPixel, labelPrefix=$labelPrefix, labels=$labelCount)';
}

sealed class _EngineCommand {
  const _EngineCommand();
}

final class _SmokeCommand extends _EngineCommand {
  const _SmokeCommand(this.documentPath);
  final String documentPath;
}

final class _ShutdownCommand extends _EngineCommand {
  const _ShutdownCommand();
}

class _Request {
  const _Request(this.id, this.command);
  final int id;
  final _EngineCommand command;
}

class _Reply {
  const _Reply(this.id, this.value, this.error);
  final int id;
  final Object? value;
  final String? error;
}

class _EngineInit {
  const _EngineInit(this.commands, this.replies);
  final SendPort commands;
  final SendPort replies;
}

/// The public entry point. All PDFium calls happen on one engine isolate.
class ArcPdfiumFlutter {
  ArcPdfiumFlutter._(this._commands, this._replies, this._isolate) {
    _replies.listen((Object? message) {
      if (message is! _Reply) return;
      final completer = _pending.remove(message.id);
      if (completer == null) return;
      if (message.error != null) {
        completer.completeError(StateError(message.error!));
      } else {
        completer.complete(message.value);
      }
    });
  }

  static Future<ArcPdfiumFlutter> create() async {
    final ready = ReceivePort();
    final replies = ReceivePort();
    final isolate = await Isolate.spawn<_EngineInit>(
      _engineMain,
      _EngineInit(ready.sendPort, replies.sendPort),
    );
    final commands = await ready.first as SendPort;
    ready.close();
    return ArcPdfiumFlutter._(commands, replies, isolate);
  }

  final SendPort _commands;
  final ReceivePort _replies;
  final Isolate _isolate;
  final Map<int, Completer<Object?>> _pending = <int, Completer<Object?>>{};
  int _nextId = 0;

  Future<T> _send<T>(_EngineCommand command) {
    final id = _nextId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    _commands.send(_Request(id, command));
    return completer.future.then((Object? value) => value as T);
  }

  Future<ArcPdfiumSmokeResult> smoke(String documentPath) =>
      _send<ArcPdfiumSmokeResult>(_SmokeCommand(documentPath));

  Future<void> dispose() async {
    await _send<bool>(const _ShutdownCommand());
    _replies.close();
    _isolate.kill();
  }
}

const String _frameworkName = 'arc_pdfium_flutter';

DynamicLibrary _openLibrary() {
  if (Platform.isMacOS || Platform.isIOS) {
    return DynamicLibrary.open('$_frameworkName.framework/$_frameworkName');
  }
  if (Platform.isAndroid || Platform.isLinux) {
    return DynamicLibrary.open('lib$_frameworkName.so');
  }
  if (Platform.isWindows) {
    return DynamicLibrary.open('$_frameworkName.dll');
  }
  throw UnsupportedError('ArcPDFium is not available on ${Platform.operatingSystem}');
}

void _engineMain(_EngineInit init) {
  final commandPort = ReceivePort();
  init.commands.send(commandPort.sendPort);
  final bindings = ArcPdfiumBindings(_openLibrary());
  bindings.ArcPdf_InitLibrary();
  commandPort.listen((Object? message) {
    if (message is! _Request) return;
    Object? value;
    String? error;
    try {
      value = _execute(bindings, message.command);
    } catch (caught, stack) {
      error = '$caught\n$stack';
    }
    init.replies.send(_Reply(message.id, value, error));
  });
}

Object? _execute(ArcPdfiumBindings b, _EngineCommand command) {
  if (command is _ShutdownCommand) {
    b.ArcPdf_DestroyLibrary();
    return true;
  }
  if (command is _SmokeCommand) {
    return _runSmoke(b, command.documentPath);
  }
  throw StateError('Unknown command: $command');
}

StateError _fail(String message) => StateError('ArcPDFium smoke: $message');

ArcPdfiumSmokeResult _runSmoke(ArcPdfiumBindings b, String documentPath) {
  final pathPtr = documentPath.toNativeUtf8(allocator: calloc);
  final passwordPtr = ''.toNativeUtf8(allocator: calloc);
  try {
    final document = b.ArcPdf_LoadDocument(
      pathPtr.cast<Char>(),
      passwordPtr.cast<Char>(),
    );
    if (document == nullptr) {
      throw _fail('ArcPdf_LoadDocument failed for $documentPath');
    }
    try {
      final pageCount = b.ArcPdf_GetPageCount(document);
      if (pageCount < 1) throw _fail('document has no pages');

      final page = b.ArcPdf_LoadPage(document, 0);
      if (page == nullptr) throw _fail('ArcPdf_LoadPage(0) failed');
      try {
        final widthPt = b.ArcPdf_GetPageWidth(page);
        final heightPt = b.ArcPdf_GetPageHeight(page);
        final width = widthPt > 1 ? widthPt.ceil() : 1;
        final height = heightPt > 1 ? heightPt.ceil() : 1;

        final bitmap = b.ArcPdf_CreateBitmap(width, height);
        if (bitmap == nullptr) throw _fail('ArcPdf_CreateBitmap failed');
        try {
          final buffer = b.ArcPdf_GetBitmapBuffer(bitmap);
          final stride = b.ArcPdf_GetBitmapStride(bitmap);
          if (buffer == nullptr || stride <= 0) {
            throw _fail('empty bitmap buffer');
          }
          final pixels = buffer.cast<Uint8>();
          final total = stride * height;
          for (var i = 0; i < total; i++) {
            pixels[i] = 0xff;
          }
          b.ArcPdf_RenderPage(bitmap, page, width, height);
          var renderedBytes = 0;
          var sample = 0;
          for (var i = 0; i < total; i++) {
            if (pixels[i] != 0xff) {
              renderedBytes++;
              if (sample == 0 && i + 3 < total) sample = i + 1;
            }
          }
          if (renderedBytes == 0) throw _fail('rendered page is blank');
          final pixelAt = sample == 0 ? 0 : sample - 1;
          final firstPixel = <int>[
            pixels[pixelAt],
            pixels[pixelAt + 1],
            pixels[pixelAt + 2],
            pixels[pixelAt + 3],
          ];
          final label = _readWritePageLabel(b, document);

          return ArcPdfiumSmokeResult(
            documentPath: documentPath,
            pageCount: pageCount,
            pageWidth: widthPt,
            pageHeight: heightPt,
            renderedBytes: renderedBytes,
            firstPixel: firstPixel,
            labelPrefix: label.prefix,
            labelCount: label.count,
          );
        } finally {
          b.ArcPdf_DestroyBitmap(bitmap);
        }
      } finally {
        b.ArcPdf_ClosePage(page);
      }
    } finally {
      b.ArcPdf_CloseDocument(document);
    }
  } finally {
    calloc.free(pathPtr);
    calloc.free(passwordPtr);
  }
}

({String prefix, int count}) _readWritePageLabel(
  ArcPdfiumBindings b,
  ArcPdfDocument document,
) {
  final prefixPtr = 'P1-'.toNativeUtf8(allocator: calloc);
  try {
    final written = b.ArcPdf_SetPageLabels(
      document,
      1,
      prefixPtr.cast<Char>(),
      1, // FPDFPAGELABEL_Decimal
      1,
    );
    if (written < 1) throw _fail('ArcPdf_SetPageLabels failed');
  } finally {
    calloc.free(prefixPtr);
  }

  final out = calloc<Uint8>(128);
  try {
    final count = b.ArcPdf_GetPageLabelPrefix(
      document,
      out.cast<Char>(),
      128,
    );
    if (count < 1) throw _fail('ArcPdf_GetPageLabelPrefix failed');
    return (prefix: out.cast<Utf8>().toDartString(), count: count);
  } finally {
    calloc.free(out);
  }
}
