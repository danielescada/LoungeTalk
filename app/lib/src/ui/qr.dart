// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';
import 'package:zxing2/qrcode.dart' as zx;

import '../network/address.dart';
import '../network/invite.dart';

/// Paint whole modules with the mandatory four-module white margin. No
/// network service, temporary rendering file, or device-theme recoloring.
class InvitePainter extends CustomPainter {
  InvitePainter(this.value)
    : matrix = QrImage(QrCode(payload: QrPayload.fromString(value)));
  final String value;
  final QrImage matrix;
  @override
  void paint(Canvas canvas, Size size) {
    final n = matrix.moduleCount;
    final step = (size.shortestSide / (n + 8)).floorToDouble();
    final left = ((size.width - n * step) / 2).floorToDouble();
    final top = ((size.height - n * step) / 2).floorToDouble();
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final paint = Paint()
      ..isAntiAlias = false
      ..color = Colors.black;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (matrix.isDark(y, x)) {
          canvas.drawRect(
            Rect.fromLTWH(left + x * step, top + y * step, step, step),
            paint,
          );
        }
      }
    }
  }

  Future<Uint8List> png() async {
    final side = (matrix.moduleCount + 8) * 10;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    paint(canvas, Size.square(side.toDouble()));
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(side, side);
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        return bytes!.buffer.asUint8List(
          bytes.offsetInBytes,
          bytes.lengthInBytes,
        );
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  @override
  bool shouldRepaint(InvitePainter oldDelegate) => value != oldDelegate.value;
}

const _images = XTypeGroup(
  label: 'PNG / JPEG',
  extensions: ['png', 'jpg', 'jpeg'],
  mimeTypes: ['image/png', 'image/jpeg'],
  uniformTypeIdentifiers: ['public.png', 'public.jpeg'],
);
const _png = XTypeGroup(
  label: 'PNG',
  extensions: ['png'],
  uniformTypeIdentifiers: ['public.png'],
);

Future<bool> saveQr(InvitePainter painter) async {
  final target = await getSaveLocation(
    suggestedName: 'LoungeTalk.png',
    acceptedTypeGroups: [_png],
  );
  if (target == null) return false;
  await XFile.fromData(
    await painter.png(),
    mimeType: 'image/png',
  ).saveTo(target.path);
  return true;
}

/// Only user-picked files, bounded before decoding. The Android and iOS
/// document pickers may create a private temporary import copy.
Future<InviteInput?> openQr() async {
  final file = await openFile(acceptedTypeGroups: [_images]);
  if (file == null) return null;
  try {
    if (await file.length() > 12 * 1024 * 1024) throw const FormatException();
    return await readQrImage(await file.readAsBytes());
  } finally {
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        final cache = await Directory.systemTemp.resolveSymbolicLinks();
        final path = await File(file.path).resolveSymbolicLinks();
        final imported = File(path);
        // Never remove a selected original. Only dispose of the picker's
        // temporary copy inside this process's private cache.
        final folder = imported.parent.uri.pathSegments
            .where((s) => s.isNotEmpty)
            .last;
        final generated =
            RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F-]{27}$').hasMatch(folder) ||
            (Platform.isIOS && folder.endsWith('-Inbox'));
        if (path.startsWith('$cache/') &&
            generated &&
            !await FileSystemEntity.isLink(file.path)) {
          await imported.delete();
        }
      } on FileSystemException {
        /* The OS manages the private cache. */
      }
    }
  }
}

Future<InviteInput> readQrImage(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final desc = await ui.ImageDescriptor.encoded(buffer);
    try {
      final longest = math.max(desc.width, desc.height);
      if (longest > 12000 || desc.width * desc.height > 24000000) {
        throw const FormatException();
      }
      final scale = math.min(1.0, 1600 / longest);
      final codec = await desc.instantiateCodec(
        targetWidth: (desc.width * scale).round(),
        targetHeight: (desc.height * scale).round(),
      );
      try {
        final img = (await codec.getNextFrame()).image;
        try {
          final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
          final found = await decodeFrame(
            Uint8List.sublistView(data!),
            img.width,
            img.height,
            img.width * 4,
            4,
          );
          if (found == null) throw const FormatException();
          return InviteInput.parse(found);
        } finally {
          img.dispose();
        }
      } finally {
        codec.dispose();
      }
    } finally {
      desc.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

/// Work only on the Y plane of YUV420, or on RGBA/BGRA bytes. Row padding
/// is common in Android camera previews. ZXing handles rotation itself.
Future<String?> decodeFrame(
  Uint8List data,
  int width,
  int height,
  int stride,
  int pixelStride,
) => Isolate.run(() {
  if (width < 21 ||
      height < 21 ||
      width * height > 3000000 ||
      (pixelStride != 1 && pixelStride != 4) ||
      stride < width * pixelStride ||
      data.length < (height - 1) * stride + width * pixelStride) {
    return null;
  }
  final gray = Int8List(width * height);
  for (int row = 0; row < height; row++) {
    final target = row * width;
    final offset = row * stride;
    if (pixelStride == 1) {
      gray.setRange(target, target + width, data, offset);
    } else {
      for (int x = 0; x < width; x++) {
        final i = offset + 4 * x;
        gray[target + x] = (data[i] + 2 * data[i + 1] + data[i + 2]) >> 2;
      }
    }
  }
  final source = zx.RGBLuminanceSource.crop(
    gray,
    width,
    height,
    0,
    0,
    width,
    height,
  );
  final bitmap = zx.BinaryBitmap(zx.HybridBinarizer(source));
  // On dense, axis-aligned exports the detector can mistake data modules
  // for alignment marks. Sample a square code directly first, then use
  // normal perspective detection for photos, rotated codes and screenshots.
  for (final mode in [
    if (width == height) _QrMode.square,
    _QrMode.photo,
    _QrMode.reversed,
  ]) {
    try {
      final hints = zx.DecodeHints();
      if (mode == _QrMode.square) hints.put(zx.DecodeHintType.pureBarcode);
      // Change the detector's scan order without converting the frame again.
      if (mode == _QrMode.reversed) bitmap.getBlackMatrix().rotate180();
      final text = zx.QRCodeReader().decode(bitmap, hints: hints).text;
      return text.length <= maxInviteLength ? text : null;
    } on zx.ReaderException {
      continue;
    } on FormatException {
      continue;
    } on RangeError {
      continue;
    }
  }
  return null;
});

enum _QrMode { square, photo, reversed }
