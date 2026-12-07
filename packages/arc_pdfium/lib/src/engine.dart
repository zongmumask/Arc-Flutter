import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'arc_pdfium_bindings.dart';

class ArcPdfiumException implements Exception {
  const ArcPdfiumException({
    required this.code,
    required this.message,
    this.stack,
  });

  final String code;
  final String message;
  final String? stack;

  @override
  String toString() => 'ArcPdfiumException($code): $message';
}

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

class ArcPdfPagePreview {
  const ArcPdfPagePreview({
    required this.path,
    required this.pageIndex,
    required this.width,
    required this.height,
    required this.stride,
    required this.pixels,
  });

  final String path;
  final int pageIndex;
  final int width;
  final int height;
  final int stride;
  final Uint8List pixels;

  double get aspectRatio => width / height;
}

sealed class _EngineCommand {
  const _EngineCommand();
}

final class _RenderPreviewCommand extends _EngineCommand {
  const _RenderPreviewCommand(this.path, this.pageIndex, this.scale);
  final String path;
  final int pageIndex;
  final double scale;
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

sealed class _EngineReply {
  const _EngineReply(this.id);
  final int id;
}

final class _RenderPreviewReply extends _EngineReply {
  const _RenderPreviewReply(super.id, this.value);
  final ArcPdfPagePreview value;
}

final class _SmokeReply extends _EngineReply {
  const _SmokeReply(super.id, this.value);
  final ArcPdfiumSmokeResult value;
}

final class _ShutdownReply extends _EngineReply {
  const _ShutdownReply(super.id);
}

final class _FailureReply extends _EngineReply {
  const _FailureReply({
    required int id,
    required this.code,
    required this.message,
    this.stack,
  }) : super(id);

  final String code;
  final String message;
  final String? stack;
}

final class _EngineReady {
  const _EngineReady(this.commands);
  final SendPort commands;
}

final class _EngineFailure {
  const _EngineFailure({
    required this.code,
    required this.message,
    this.stack,
  });

  final String code;
  final String message;
  final String? stack;
}

class _EngineInit {
  const _EngineInit(this.ready, this.replies);
  final SendPort ready;
  final SendPort replies;
}

/// Process-wide engine. All PDFium calls happen on one engine isolate.
class ArcPdfiumEngine {
  ArcPdfiumEngine._(this._commands, this._replies, this._isolate) {
    _replies.listen((Object? message) {
      if (message is! _EngineReply) return;
      final completer = _pending.remove(message.id);
      if (completer == null) return;
      if (message is _FailureReply) {
        completer.completeError(
          ArcPdfiumException(
            code: message.code,
            message: message.message,
            stack: message.stack,
          ),
        );
      } else {
        completer.complete(message);
      }
    });
  }

  static Future<ArcPdfiumEngine>? _instance;

  static Future<ArcPdfiumEngine> get instance => _instance ??= _create();

  static Future<void> dispose() async {
    final pending = _instance;
    if (pending == null) return;
    _instance = null;
    final engine = await pending;
    await engine._shutdown();
  }

  static Future<ArcPdfiumEngine> _create() async {
    final ready = ReceivePort();
    final replies = ReceivePort();
    Isolate? isolate;
    try {
      isolate = await Isolate.spawn<_EngineInit>(
        _engineMain,
        _EngineInit(ready.sendPort, replies.sendPort),
      );
      final message = await ready.first;
      if (message is _EngineFailure) {
        throw ArcPdfiumException(
          code: message.code,
          message: message.message,
          stack: message.stack,
        );
      }
      if (message is! _EngineReady) {
        throw const ArcPdfiumException(
          code: 'engine-protocol',
          message: 'Unexpected engine ready message',
        );
      }
      return ArcPdfiumEngine._(message.commands, replies, isolate);
    } catch (error, stack) {
      replies.close();
      isolate?.kill();
      throw ArcPdfiumException(
        code: 'engine-init',
        message: '$error',
        stack: stack.toString(),
      );
    } finally {
      ready.close();
    }
  }

  final SendPort _commands;
  final ReceivePort _replies;
  final Isolate _isolate;
  final Map<int, Completer<_EngineReply>> _pending =
      <int, Completer<_EngineReply>>{};
  int _nextId = 0;

  Future<_EngineReply> _send(_EngineCommand command) {
    final id = _nextId++;
    final completer = Completer<_EngineReply>();
    _pending[id] = completer;
    _commands.send(_Request(id, command));
    return completer.future;
  }

  Future<ArcPdfiumSmokeResult> smoke(String documentPath) async {
    final reply = await _send(_SmokeCommand(documentPath));
    if (reply is _SmokeReply) return reply.value;
    throw const ArcPdfiumException(
      code: 'engine-protocol',
      message: 'Expected smoke reply',
    );
  }

  Future<ArcPdfPagePreview> renderPreview(
    String documentPath, {
    int pageIndex = 0,
    double scale = 1.5,
  }) async {
    final reply = await _send(
      _RenderPreviewCommand(documentPath, pageIndex, scale),
    );
    if (reply is _RenderPreviewReply) return reply.value;
    throw const ArcPdfiumException(
      code: 'engine-protocol',
      message: 'Expected render preview reply',
    );
  }

  Future<void> _shutdown() async {
    await _send(const _ShutdownCommand());
    _replies.close();
    _isolate.kill();
  }
}

const String _frameworkName = 'arc_pdfium';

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
  late final ArcPdfiumBindings bindings;
  try {
    bindings = ArcPdfiumBindings(_openLibrary());
    bindings.ArcPdf_InitLibrary();
    init.ready.send(_EngineReady(commandPort.sendPort));
  } catch (caught, stack) {
    init.ready.send(
      _EngineFailure(
        code: 'native-init',
        message: '$caught',
        stack: stack.toString(),
      ),
    );
    commandPort.close();
    return;
  }

  commandPort.listen((Object? message) {
    if (message is! _Request) return;
    _EngineReply reply;
    try {
      reply = _execute(message.id, bindings, message.command);
    } catch (caught, stack) {
      reply = _FailureReply(
        id: message.id,
        code: 'native-call',
        message: '$caught',
        stack: stack.toString(),
      );
    }
    init.replies.send(reply);
  });
}

_EngineReply _execute(
  int id,
  ArcPdfiumBindings b,
  _EngineCommand command,
) {
  if (command is _ShutdownCommand) {
    b.ArcPdf_DestroyLibrary();
    return _ShutdownReply(id);
  }
  if (command is _RenderPreviewCommand) {
    return _RenderPreviewReply(
      id,
      _renderPreview(
        b,
        command.path,
        command.pageIndex,
        command.scale,
      ),
    );
  }
  if (command is _SmokeCommand) {
    return _SmokeReply(id, _runSmoke(b, command.documentPath));
  }
  return _FailureReply(
    id: id,
    code: 'unknown-command',
    message: 'Unknown command: $command',
  );
}

StateError _fail(String message) => StateError('ArcPDFium smoke: $message');

ArcPdfPagePreview _renderPreview(
  ArcPdfiumBindings b,
  String documentPath,
  int pageIndex,
  double scale,
) {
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
      if (pageIndex < 0 || pageIndex >= pageCount) {
        throw _fail('page index $pageIndex out of range ($pageCount pages)');
      }
      final page = b.ArcPdf_LoadPage(document, pageIndex);
      if (page == nullptr) throw _fail('ArcPdf_LoadPage($pageIndex) failed');
      try {
        final widthPt = b.ArcPdf_GetPageWidth(page);
        final heightPt = b.ArcPdf_GetPageHeight(page);
        final width = (widthPt * scale).round().clamp(1, 4096).toInt();
        final height = (heightPt * scale).round().clamp(1, 4096).toInt();

        final bitmap = b.ArcPdf_CreateBitmap(width, height);
        if (bitmap == nullptr) throw _fail('ArcPdf_CreateBitmap failed');
        try {
          final buffer = b.ArcPdf_GetBitmapBuffer(bitmap);
          final stride = b.ArcPdf_GetBitmapStride(bitmap);
          if (buffer == nullptr || stride <= 0) {
            throw _fail('empty bitmap buffer');
          }
          final source = buffer.cast<Uint8>();
          for (var i = 0; i < stride * height; i++) {
            source[i] = 0xff;
          }
          b.ArcPdf_RenderPage(bitmap, page, width, height);

          final rgba = Uint8List(width * height * 4);
          for (var y = 0; y < height; y++) {
            final sourceRow = y * stride;
            for (var x = 0; x < width; x++) {
              final sourceOffset = sourceRow + x * 4;
              final targetOffset = (y * width + x) * 4;
              rgba[targetOffset] = source[sourceOffset + 2];
              rgba[targetOffset + 1] = source[sourceOffset + 1];
              rgba[targetOffset + 2] = source[sourceOffset];
              rgba[targetOffset + 3] = source[sourceOffset + 3];
            }
          }
          return ArcPdfPagePreview(
            path: documentPath,
            pageIndex: pageIndex,
            width: width,
            height: height,
            stride: width * 4,
            pixels: rgba,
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
