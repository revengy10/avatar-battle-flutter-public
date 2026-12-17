import 'dart:async';
import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:photo_manager/photo_manager.dart';

import 'package:avatarx/common/v2_theme.dart';
import 'package:avatarx/di/injection.dart';
import 'package:avatarx/home/home_cubit.dart';
import 'package:avatarx/services/analytics/avatar_analytics.dart';
import 'package:avatarx/l10n/app_localizations.dart';
import 'package:avatarx/create_avatar/create_avatar_page.dart';

/// Live camera capture — the entry point of the Create Avatar flow (the + FAB).
class CameraCapturePage extends StatefulWidget {
  static const String name = 'camera-capture';
  static const String path = '/camera-capture';

  const CameraCapturePage({super.key, this.returnPhotoOnly = false});
  final bool returnPhotoOnly;

  @override
  State<CameraCapturePage> createState() => _CameraCapturePageState();
}

class _CameraCapturePageState extends State<CameraCapturePage>
    with WidgetsBindingObserver {
  CameraController? _controller;
  List<CameraDescription> _cameras = const [];
  int _cameraIndex = 0;
  bool _initializing = true;
  bool _capturing = false;
  String? _error;
  Uint8List? _latestThumb;

  /// False while the create flow is pushed on top of the camera. Guards the
  /// lifecycle `resumed` handler so a background/foreground cycle can't spin up
  /// a camera session behind the covering route.
  bool _routeActive = true;

  final ImagePicker _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  Future<void> _init() async {
    // Initialise the camera first, THEN read the latest gallery photo. Doing
    // both at once let the gallery permission prompt push the app to inactive
    // mid camera-init, which left a frozen first frame.
    await _setupCameras();
    if (!mounted) return;
    await _loadLatestPhoto();
  }

  /// Loads the most recent gallery photo's thumbnail for the gallery button
  /// (mirrors the native camera UI). Silently no-ops without photo access.
  Future<void> _loadLatestPhoto() async {
    try {
      final ps = await PhotoManager.requestPermissionExtend();
      if (!ps.hasAccess) return;
      final paths = await PhotoManager.getAssetPathList(
        type: RequestType.image,
        onlyAll: true,
        filterOption: FilterOptionGroup(
          orders: [
            const OrderOption(type: OrderOptionType.createDate, asc: false),
          ],
        ),
      );
      if (paths.isEmpty) return;
      final assets = await paths.first.getAssetListRange(start: 0, end: 1);
      if (assets.isEmpty) return;
      final thumb = await assets.first.thumbnailDataWithSize(
        const ThumbnailSize(240, 240),
      );
      if (mounted && thumb != null) setState(() => _latestThumb = thumb);
    } catch (_) {
      // No photo access / platform issue — keep the icon fallback.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _teardownController();
    super.dispose();
  }

  /// Detaches and disposes the current controller (if any). Awaiting this
  /// guarantees the AVCaptureSession is fully torn down before a new one is
  /// created — overlapping sessions are what hand back black frames on iOS.
  Future<void> _teardownController() async {
    final controller = _controller;
    if (controller == null) return;
    _controller = null;
    controller.removeListener(_onControllerUpdate);
    if (mounted) setState(() {});
    try {
      await controller.dispose();
    } catch (_) {
      // Already disposed / platform teardown race — nothing to recover.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Only tear down on a real backgrounding (`paused`). Transient `inactive`
    // states — the photo-library permission dialog, Control Center, a
    // notification banner — must NOT dispose the camera, otherwise the preview
    // comes back black. We re-init on `resumed`.
    if (state == AppLifecycleState.paused) {
      _teardownController();
    } else if (state == AppLifecycleState.resumed) {
      // Don't resurrect the camera while the create flow covers this page —
      // an invisible session left running behind another route is exactly what
      // breaks the next capture (black photo).
      if (_routeActive && _controller == null && _cameras.isNotEmpty) {
        _initController(_cameraIndex);
      }
    }
  }

  Future<void> _setupCameras() async {
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        setState(() {
          _initializing = false;
          _error = 'noCamera';
        });
        return;
      }
      // Prefer the front camera for selfies.
      _cameraIndex = _cameras.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
      );
      if (_cameraIndex < 0) _cameraIndex = 0;
      await _initController(_cameraIndex);
    } catch (_) {
      setState(() {
        _initializing = false;
        _error = 'cameraError';
      });
    }
  }

  Future<void> _initController(int index) async {
    // Never let two sessions overlap: fully tear down the previous controller
    // (awaited) before opening a new one.
    await _teardownController();
    if (!mounted) return;

    // iOS occasionally hands back a session that reports "initialized" but
    // never delivers a single frame — black preview AND black captures (the
    // recurring "2nd photo is black, 3rd is fine" bug: the user's retry was
    // simply a fresh session). So after initialize we VERIFY frames are
    // actually flowing and silently rebuild the session if they aren't —
    // doing the "3rd try" internally, before the user can capture black.
    const maxAttempts = 3;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      // NOTE: do NOT set imageFormatGroup to jpeg here — on iOS that isn't a
      // valid *preview* format and renders the preview black. The default
      // handles both the live preview and takePicture().
      final controller = CameraController(
        _cameras[index],
        ResolutionPreset.high,
        enableAudio: false,
      );
      try {
        await controller.initialize();
        if (!mounted) {
          controller.dispose();
          return;
        }
        final streaming = await _deliversFrames(controller);
        if (!mounted) {
          controller.dispose();
          return;
        }
        if (!streaming && attempt < maxAttempts) {
          developer.log(
            'camera session delivered no frames (attempt $attempt) — '
            'rebuilding',
            name: 'CameraCapture',
          );
          // Dead session — tear it down, give the OS a beat to release the
          // device, then start over with a brand-new session.
          try {
            await controller.dispose();
          } catch (_) {}
          await Future.delayed(const Duration(milliseconds: 250));
          if (!mounted) return;
          continue;
        }
        controller.addListener(_onControllerUpdate);
        setState(() {
          _controller = controller;
          _cameraIndex = index;
          _initializing = false;
          _error = null;
        });
        return;
      } catch (_) {
        try {
          await controller.dispose();
        } catch (_) {}
        if (!mounted) return;
        if (attempt < maxAttempts) {
          await Future.delayed(const Duration(milliseconds: 250));
          if (!mounted) return;
          continue;
        }
        setState(() {
          _initializing = false;
          _error = 'cameraError';
        });
      }
    }
  }

  /// Verifies the capture session is actually producing frames by opening a
  /// short-lived image stream and waiting for the first frame. Returns false
  /// when nothing arrives in time (the "black session"). If streaming isn't
  /// supported on the platform, assume the session is fine.
  Future<bool> _deliversFrames(CameraController controller) async {
    final firstFrame = Completer<bool>();
    try {
      await controller.startImageStream((_) {
        if (!firstFrame.isCompleted) firstFrame.complete(true);
      });
    } catch (_) {
      return true;
    }
    final ok = await firstFrame.future
        .timeout(const Duration(milliseconds: 1500), onTimeout: () => false)
        .catchError((_) => false);
    try {
      await controller.stopImageStream();
    } catch (_) {}
    return ok;
  }

  /// Self-healing: if the platform reports a camera error mid-session (session
  /// interrupted / runtime error — the states that produce black frames),
  /// rebuild the controller instead of silently capturing black photos.
  void _onControllerUpdate() {
    final controller = _controller;
    if (controller == null || !controller.value.hasError) return;
    if (!_routeActive || _capturing) return;
    _initController(_cameraIndex);
  }

  Future<void> _flipCamera() async {
    if (_cameras.length < 2) return;
    await _initController((_cameraIndex + 1) % _cameras.length);
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _capturing) {
      return;
    }
    setState(() => _capturing = true);
    try {
      var file = await controller.takePicture();
      // A fully black frame compresses to a tiny JPEG. If we got one the
      // session died silently after init — rebuild it and retake once instead
      // of handing the user a black photo.
      if (await _looksBlack(file)) {
        developer.log(
          'captured photo looks black — rebuilding session and retaking',
          name: 'CameraCapture',
        );
        if (!mounted) return;
        await _initController(_cameraIndex);
        final retry = _controller;
        if (retry != null && retry.value.isInitialized) {
          file = await retry.takePicture();
        }
      }
      if (!mounted) return;
      getIt<AvatarAnalytics>().log('photo_picked', {'source': 'camera'});
      _proceedWithPhoto(file);
    } catch (_) {
      if (mounted) setState(() => _capturing = false);
    }
  }

  /// Heuristic black-capture detector: an all-black high-res JPEG compresses
  /// to a few tens of KB, far below any real photo (even a dark scene).
  Future<bool> _looksBlack(XFile file) async {
    try {
      return await file.length() < 50 * 1024;
    } catch (_) {
      return false;
    }
  }

  Future<void> _pickFromGallery() async {
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 90,
        requestFullMetadata: false,
      );
      if (file != null && mounted) {
        getIt<AvatarAnalytics>().log('photo_picked', {'source': 'gallery'});
        _proceedWithPhoto(file);
      }
    } catch (_) {}
  }

  Future<void> _proceedWithPhoto(XFile file) async {
    if (widget.returnPhotoOnly) {
      _routeActive = false;
      await _teardownController();
      if (mounted) Navigator.of(context).pop(file);
      return;
    }
    context.read<HomeCubit>().setCapturedPhoto(file);
    // Fully release the camera BEFORE the create flow opens, and re-create it
    // from scratch when the flow pops back. Keeping the session alive (or only
    // half torn down) underneath the create flow is what made the next capture
    // come back as a black photo on iOS. `pushNamed`'s future completes when
    // the pushed route is popped, so no route observers are needed.
    _routeActive = false;
    setState(() => _capturing = false);
    await _teardownController();
    if (!mounted) return;
    await context.pushNamed(CreateAvatarPage.name);
    if (!mounted) return;
    _routeActive = true;
    if (_cameras.isNotEmpty) await _initController(_cameraIndex);
  }

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            _buildPreview(l),
            // Close (X) — available to everyone now that the create funnel is
            // no longer gated behind a subscription.
            V2CloseButton(onTap: _close),
            // Bottom controls — shutter centered (raised), gallery thumbnail
            // bottom-left, flip-camera bottom-right (matches Figma).
            Align(
              alignment: Alignment.bottomCenter,
              child: SafeArea(
                child: SizedBox(
                  height: 128,
                  child: Stack(
                    children: [
                      Align(
                        alignment: Alignment.topCenter,
                        child: _ShutterButton(
                          busy: _capturing,
                          onTap: _capture,
                        ),
                      ),
                      Align(
                        alignment: Alignment.bottomLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 24, bottom: 8),
                          child: _GalleryButton(
                            thumb: _latestThumb,
                            onTap: _pickFromGallery,
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.bottomRight,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 24, bottom: 8),
                          child: _FlipButton(
                            onTap: _cameras.length > 1 ? _flipCamera : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreview(AppLocalizations l) {
    if (_initializing) {
      return const Center(child: CircularProgressIndicator(color: V2.accent));
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.no_photography_outlined,
                color: Colors.white54,
                size: 48,
              ),
              const SizedBox(height: 12),
              Text(
                l.cameraPermissionDescription,
                textAlign: TextAlign.center,
                style: V2.body(color: Colors.white70),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _pickFromGallery,
                style: V2.primaryButtonStyle(),
                child: Text(l.chooseFromGallery, style: V2.button(size: 15)),
              ),
            ],
          ),
        ),
      );
    }
    final controller = _controller;
    if (controller == null) {
      // Transient (e.g. re-initialising after returning from background) —
      // show the loader instead of a frozen/disposed preview.
      return const Center(child: CircularProgressIndicator(color: V2.accent));
    }
    return FittedBox(
      fit: BoxFit.cover,
      child: SizedBox(
        width: controller.value.previewSize?.height ?? 1,
        height: controller.value.previewSize?.width ?? 1,
        child: CameraPreview(controller),
      ),
    );
  }
}

/// Bottom-left circular gallery button showing the most recent photo.
class _GalleryButton extends StatelessWidget {
  final Uint8List? thumb;
  final VoidCallback onTap;

  const _GalleryButton({required this.thumb, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withValues(alpha: 0.1),
          border: Border.all(color: Colors.white, width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: thumb != null
            ? Image.memory(thumb!, fit: BoxFit.cover)
            : const Icon(
                Icons.photo_library_rounded,
                color: Colors.white,
                size: 24,
              ),
      ),
    );
  }
}

/// Bottom-right light rounded-square flip-camera button.
class _FlipButton extends StatelessWidget {
  final VoidCallback? onTap;

  const _FlipButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: onTap == null ? 0.4 : 0.92),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Center(
          child: SvgPicture.asset(
            'assets/v2/create/flip_camera.svg',
            width: 26,
            height: 26,
            colorFilter: const ColorFilter.mode(
              Colors.black87,
              BlendMode.srcIn,
            ),
          ),
        ),
      ),
    );
  }
}

class _ShutterButton extends StatelessWidget {
  final bool busy;
  final VoidCallback onTap;
  const _ShutterButton({required this.busy, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: busy ? null : onTap,
      child: Container(
        width: 78,
        height: 78,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 4),
        ),
        padding: const EdgeInsets.all(6),
        child: Container(
          decoration: const BoxDecoration(
            color: Color(0xFFFF3B30),
            shape: BoxShape.circle,
          ),
          child: busy
              ? const Padding(
                  padding: EdgeInsets.all(18),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : null,
        ),
      ),
    );
  }
}
