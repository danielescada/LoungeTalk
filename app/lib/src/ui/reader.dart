// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';

import '../network/invite.dart';
import '../strings.dart';
import 'design.dart';
import 'qr.dart';

/// The camera is opened only after the explicit "Use camera" action.
/// No stills are recorded. At most one frame is processed at a time.
class InviteReader extends StatefulWidget {
  const InviteReader({super.key});
  @override
  State<InviteReader> createState() => _InviteReaderState();
}

class _InviteReaderState extends State<InviteReader>
    with WidgetsBindingObserver {
  CameraController? _camera;
  bool _opening = false, _decoding = false, _picking = false;
  int _generation = 0;
  T? _error;
  final _clock = Stopwatch()..start();
  int _next = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(_stop());
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_stop());
    super.dispose();
  }

  Future<void> _stop() async {
    _generation++;
    final old = _camera;
    _camera = null;
    _opening = false;
    if (old != null) {
      try {
        if (old.value.isStreamingImages) await old.stopImageStream();
      } on CameraException {
        // The operating system can revoke the stream as the app is hidden.
      } finally {
        try {
          await old.dispose();
        } on CameraException {
          // The native camera may already have been released.
        }
      }
    }
  }

  Future<void> _start() async {
    if (_opening || _camera != null) return;
    setState(() {
      _opening = true;
      _error = null;
    });
    final generation = ++_generation;
    try {
      final available = await availableCameras();
      if (!mounted || generation != _generation) return;
      final lens = available.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => available.first,
      );
      final camera = _camera = CameraController(
        lens,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: Platform.isIOS
            ? ImageFormatGroup.bgra8888
            : ImageFormatGroup.yuv420,
      );
      await camera.initialize();
      if (!mounted || generation != _generation) return;
      await camera.startImageStream((frame) => _scan(frame, generation));
      if (mounted && generation == _generation) {
        setState(() => _opening = false);
      }
    } catch (_) {
      if (generation != _generation) return;
      await _stop();
      if (mounted) setState(() => _error = T.cameraError);
    }
  }

  Future<void> _scan(CameraImage frame, int generation) async {
    if (_decoding ||
        generation != _generation ||
        _clock.elapsedMilliseconds < _next ||
        frame.planes.isEmpty) {
      return;
    }
    _decoding = true;
    _next = _clock.elapsedMilliseconds + 230;
    try {
      final plane = frame.planes.first;
      final text = await decodeFrame(
        plane.bytes,
        frame.width,
        frame.height,
        plane.bytesPerRow,
        frame.format.group == ImageFormatGroup.bgra8888 ? 4 : 1,
      );
      if (text == null || !mounted || generation != _generation) return;
      final invite = InviteInput.parse(text);
      await _stop();
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, invite);
      }
    } catch (_) {
      if (mounted && _error == null && generation == _generation) {
        setState(() => _error = T.scanError);
      }
    } finally {
      _decoding = false;
    }
  }

  Future<void> _pick() async {
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      await _stop();
      if (!mounted) return;
      setState(() {});
      final result = await openQr();
      if (mounted &&
          result != null &&
          ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, result);
      }
    } catch (_) {
      if (mounted) setState(() => _error = T.scanError);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final camera = _camera;
    return PanelDialog(
      title: t(T.readQr),
      close: t(T.close),
      children: [
        if (_opening || _picking)
          const Center(child: CircularProgressIndicator())
        else if (camera != null && camera.value.isInitialized)
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: CameraPreview(camera),
          )
        else if (Platform.isIOS || Platform.isAndroid)
          FilledButton.icon(
            onPressed: _start,
            icon: const Icon(Icons.photo_camera_outlined),
            label: Text(t(T.camera)),
          ),
        if (_error != null) Note(t(_error!), error: true),
        if (!_opening && !_picking) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _pick,
            icon: const Icon(Icons.image_outlined),
            label: Text(t(T.openImage)),
          ),
        ],
      ],
    );
  }
}
