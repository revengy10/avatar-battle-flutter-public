import 'dart:convert';
import 'package:image_picker/image_picker.dart';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'dart:async';
import 'package:avatarx/battle/combat_style.dart';
import 'package:avatarx/battle/battle_road_page.dart';
import 'package:avatarx/battle/realtime_battle_engine.dart';
import 'package:avatarx/create_avatar/style_backdrop.dart';
import 'package:avatarx/create_avatar/flatten_sprite.dart';
import 'package:flutter/foundation.dart';

import 'package:avatarx/bloc/bloc_state.dart';
import 'package:avatarx/common/v2_theme.dart';
import 'package:avatarx/create_avatar/camera_capture_page.dart';
import 'package:avatarx/create_avatar/style_batch_cubit.dart';
import 'package:avatarx/di/injection.dart';
import 'package:avatarx/services/analytics/avatar_analytics.dart';
import 'package:avatarx/home/home_cubit.dart';
import 'package:avatarx/l10n/app_localizations.dart';
import 'package:avatarx/models/photo_response.dart';
import 'package:avatarx/profile/profile_repository.dart';
import 'package:avatarx/response/response_cubit.dart';
import 'package:avatarx/services/review/review_service.dart';

/// Full-screen Create Avatar result screen (V2). Shows the captured photo /
/// live preview / generated avatar full-bleed, with a style strip and the
/// generate / customize controls anchored at the bottom.
class CreateAvatarPage extends StatefulWidget {
  static const name = 'create-avatar';

  const CreateAvatarPage({super.key, this.savedAvatars = const {}});
  final Map<String, Uint8List> savedAvatars;

  @override
  State<CreateAvatarPage> createState() => _CreateAvatarPageState();
}

class _CreateAvatarPageState extends State<CreateAvatarPage> {
  bool _generatingStyles = false;
  bool _openingFirstResult = false;
  // True once the user closes this page (X / back). Guards the auto-open
  // callback in [_styleFlow] against firing during the teardown build/pop.
  bool _closing = false;

  // True while [_startBattle] is waiting on the three extra generations
  // (back view, punch pose, punch-impact pose) it kicks off before
  // navigating to the fight — see that method's doc comment for why this
  // happens here instead of eagerly during style browsing.

  void _startStyleBatch(BuildContext context) {
    final photo = context.read<HomeCubit>().state.photo;
    if (photo == null) return;
    setState(() => _generatingStyles = true);
    context.read<StyleBatchCubit>().generateAll(photo);
  }

  void _close() {
    // Mark the page as closing BEFORE clearing state: clearPhoto() triggers one
    // more build while this page is still mounted, and that build must not
    // re-arm the auto-open-first-result callback in [_styleFlow] — that's what
    // silently flipped resultShown back on and made the NEXT capture open as an
    // empty (black) result view instead of the capture review.
    _closing = true;
    final cubit = context.read<HomeCubit>();
    cubit.clearPhoto();
    cubit.clearResponse();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(CameraCapturePage.path);
    }
  }

  /// Opens the fight for the currently-shown avatar.
  ///
  /// It used to do considerably more: three extra generations of the same
  /// avatar — a back view and two punch poses — because the Flame battle
  /// animated a single flat PNG by cropping it into pieces and needed more
  /// than one angle to fake motion with. That cost 1.5-2 minutes and a
  /// loading overlay before every fight. Unity animates real sprite sheets,
  /// so the fight starts immediately and there is nothing to prepare.
  Future<void> _startBattle() async {
    // The fighter the player is looking at is the fighter they take in.
    final cubit = context.read<HomeCubit>();
    final fighter = cubit.state.selectedStyle;
    final avatarBytes = cubit.state.fastPreviewStyle == fighter
        ? cubit.state.fastPreviewBytes
        : null;

    // Where the player left off. Read before the push so the fight opens on
    // the right rung; a first-time player and a storage failure both start at
    // level one, which is the harmless answer either way.
    final profile = getIt<ProfileRepository>();
    final level = await profile.battleLevel();
    if (!mounted) return;

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BattleRoadPage(
          fighter: fighter,
          roster: HomeCubit.availableStyles,
          avatarBytes: avatarBytes,
          initialLevel: level,
          profile: profile,
          reviewService: getIt<ReviewService>(),
        ),
      ),
    );
  }

  Future<void> _saveToGallery(BuildContext context) async {
    final cubit = context.read<HomeCubit>();
    final bytes = cubit.state.fastPreviewBytes;
    if (bytes == null) return;
    // Captured before the await: ResponseCubit is provided inside this
    // widget's own build, so only a context from below it can resolve it.
    final response = context.read<ResponseCubit>();

    // Bake the backdrop in: saving the transparent sprite as-is would land a
    // PNG that most gallery viewers show on black.
    final flat = await compute(
      flattenOnBackdrop,
      FlattenRequest(bytes, cubit.state.selectedStyle),
    );
    if (!mounted) return;

    response.setResponse(PhotoResponse(image: base64Encode(flat)));
    await response.saveImageToGallery();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => getIt<ResponseCubit>()),
        BlocProvider(
          create: (_) => getIt<StyleBatchCubit>()..restore(widget.savedAvatars),
        ),
      ],
      child: MultiBlocListener(
        listeners: [
          BlocListener<HomeCubit, HomePageState>(
            listenWhen: (p, c) =>
                (p.error != c.error) ||
                (c.resultShown && p.fastPreviewBytes != c.fastPreviewBytes),
            listener: (context, state) {
              if (state.error && !state.loading) {
                _handleHomeError(context, state);
              }
              // Feed the current result bytes to ResponseCubit so Download /
              // Share operate on the chosen fast-generated avatar.
              if (state.resultShown && state.fastPreviewBytes != null) {
                context.read<ResponseCubit>().setResponse(
                  PhotoResponse(image: base64Encode(state.fastPreviewBytes!)),
                );
              }
            },
          ),
          BlocListener<StyleBatchCubit, StyleBatchState>(
            listenWhen: (previous, current) =>
                current.done.length > previous.done.length,
            listener: (context, batch) {
              if (_closing) return;
              final style = batch.latestReadyStyle;
              if (style == null) return;

              final home = context.read<HomeCubit>();
              final bytes = batch.done[style];
              // The first result is opened by [_styleFlow]. Once that result
              // screen is visible, follow every later completion so the large
              // preview and its centred carousel selection advance together.
              if (!home.state.resultShown ||
                  home.state.photo == null ||
                  bytes == null ||
                  home.state.selectedStyle == style) {
                return;
              }
              home.openResult(style, bytes);
            },
          ),
          BlocListener<ResponseCubit, ResponsePageState>(
            listener: (context, state) {
              if (state.saveMessage != null && state.saveSuccess != null) {
                final msg = switch (state.saveMessage) {
                  'imageSavedToGallery' => l.imageSavedToGallery,
                  'failedToSaveImage' => l.failedToSaveImage,
                  _ => state.saveMessage!,
                };
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(msg)));
                context.read<ResponseCubit>().clearSaveMessages();
              }
              if (state.shareMessage != null && state.shareSuccess != null) {
                if (state.shareMessage == 'shareImageFailed') {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(l.shareImageFailed)));
                }
                context.read<ResponseCubit>().clearShareMessages();
              }
            },
          ),
        ],
        child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _close();
          },
          child: Scaffold(
            backgroundColor: V2.screenBg,
            body: BlocBuilder<HomeCubit, HomePageState>(
              builder: (context, state) {
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    if (state.resultShown)
                      _resultView(context, state)
                    else if (_generatingStyles)
                      _styleFlow(context, state)
                    else
                      _captureReview(context, state),
                    if (state.savingCollection)
                      const ColoredBox(
                        color: Color(0x99000000),
                        child: Center(
                          child: CircularProgressIndicator(color: V2.accent),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// Post-capture review (Figma node 1:775): photo on top, a dark panel below
  /// with the style carousel and the "Create Avatar Styles" button.
  Widget _captureReview(BuildContext context, HomePageState state) {
    final l = AppLocalizations.of(context)!;
    // Photo is full-bleed (identical box to the generating state) so pressing
    // "Create Avatar Styles" doesn't reframe/zoom the photo; the panel overlays
    // the bottom.
    return Stack(
      fit: StackFit.expand,
      children: [
        _CaptureImage(state: state),
        V2CloseButton(onTap: _close),
        Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            width: double.infinity,
            color: const Color(0xFF0F141A),
            padding: EdgeInsets.fromLTRB(
              0,
              20,
              0,
              MediaQuery.of(context).padding.bottom + 16,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _StylePlaceholderRow(),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: _PrimaryButton(
                    label: l.createAvatarStyles,
                    onPressed: () => _startStyleBatch(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Opens the result for [style] using its already-generated fast-preview
  /// bytes.
  void _selectResult(BuildContext context, String style) {
    final cubit = context.read<HomeCubit>();
    final bytes = context.read<StyleBatchCubit>().state.displayBytes[style];
    if (bytes == null) return;

    // Re-tapping the avatar already on screen is a no-op.
    if (cubit.state.resultShown && cubit.state.selectedStyle == style) return;

    getIt<AvatarAnalytics>().log('style_selected', {'style': style});
    cubit.openResult(style, bytes);
  }

  /// Finished single-result: the generated warrior over its archetype backdrop,
  /// with the style carousel, a save-to-gallery button and Battle.
  Widget _resultView(BuildContext context, HomePageState state) {
    return BlocBuilder<StyleBatchCubit, StyleBatchState>(
      builder: (context, batch) {
        // This list keeps growing in the background after the first result
        // opens, so each newly generated fighter becomes selectable at once.
        final styles = batch.displayStyles;
        return Stack(
          fit: StackFit.expand,
          children: [
            Column(
              children: [
                Expanded(
                  child: _ResultImage(
                    bytes: state.fastPreviewBytes,
                    loading: state.fastLoading,
                    style: state.selectedStyle,
                  ),
                ),
                Container(
                  width: double.infinity,
                  color: const Color(0xFF0F141A),
                  padding: EdgeInsets.fromLTRB(
                    0,
                    16,
                    0,
                    MediaQuery.of(context).padding.bottom + 12,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (batch.isGenerating)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                          child: _BatchProgress(batch: batch),
                        ),
                      if (!batch.isGenerating) _retryFailed(context, batch),
                      if (!batch.isGenerating)
                        _SpecialAbilityInfo(style: state.selectedStyle),
                      if (styles.isNotEmpty)
                        _ResultSelectedCarousel(
                          styles: styles,
                          done: batch.displayBytes,
                          selected: state.selectedStyle,
                          onSelect: (s) => _selectResult(context, s),
                        ),
                      const SizedBox(height: 16),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 52,
                              height: 52,
                              child: Material(
                                color: V2.cardBorder,
                                borderRadius: BorderRadius.circular(16),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(16),
                                  onTap: () => _saveToGallery(context),
                                  child: const Icon(
                                    Icons.download_rounded,
                                    color: Colors.white,
                                    size: 24,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: SizedBox(
                                height: 52,
                                child: ElevatedButton(
                                  onPressed: _startBattle,
                                  style: CombatStyle.primaryButton(),
                                  child: const Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      CombatGlyph(
                                        icon: Icons.sports_mma,
                                        color: CombatStyle.ink,
                                        size: 22,
                                      ),
                                      SizedBox(width: 12),
                                      Text('BATTLE'),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Positioned(
              top: MediaQuery.paddingOf(context).top + 12,
              right: 12,
              child: TextButton.icon(
                onPressed: batch.isGenerating
                    ? null
                    : () async {
                        final home = context.read<HomeCubit>();
                        final generator = context.read<StyleBatchCubit>();
                        final style = home.state.selectedStyle;
                        var photo = home.state.photo;
                        photo ??= await Navigator.of(context).push<XFile>(
                          MaterialPageRoute(
                            builder: (_) =>
                                const CameraCapturePage(returnPhotoOnly: true),
                          ),
                        );
                        if (photo == null || !context.mounted) return;
                        await generator.regenerateOne(photo, style);
                        if (!context.mounted) return;
                        if (generator.state.failed.contains(style)) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Avatar yenilenemedi. Mevcut görselin korundu.',
                              ),
                            ),
                          );
                          return;
                        }
                        final bytes = generator.state.done[style];
                        if (bytes != null) home.openResult(style, bytes);
                      },
                icon: const Icon(Icons.add_a_photo_outlined),
                label: const Text('Seçiliyi yenile'),
              ),
            ),
            _warriorLabel(state),
          ],
        );
      },
    );
  }

  /// Pill naming the warrior style on screen. The carousel below is image-only,
  Widget _retryFailed(BuildContext context, StyleBatchState batch) {
    if (batch.isGenerating || batch.failed.isEmpty) {
      return const SizedBox.shrink();
    }
    return TextButton(
      onPressed: () {
        final photo = context.read<HomeCubit>().state.photo;
        if (photo != null) context.read<StyleBatchCubit>().retryFailed(photo);
      },
      child: Text(
        '${batch.failed.length} stil üretilemedi · Başarısızları yeniden dene',
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.orangeAccent),
      ),
    );
  }

  /// so without this there's no way to tell a viking from a crusader at a
  /// glance.
  Widget _warriorLabel(HomePageState state) {
    // REFERENCE MODEL (temporary) — labelled loudly rather than left
    // blank, so a screenshot of the baseline can never be mistaken for a
    // generated avatar.
    final label = HomeCubit.warriorArchetypeLabels[state.selectedStyle];
    if (label == null) return const SizedBox.shrink();
    return Positioned(
      top: MediaQuery.of(context).padding.top + 14,
      left: 16,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.sports_kabaddi, size: 15, color: Colors.white),
            const SizedBox(width: 6),
            Text(label, style: V2.button(size: 13, color: Colors.white)),
          ],
        ),
      ),
    );
  }

  /// Opens the first successful result immediately. The same batch cubit stays
  /// alive and fills the remaining carousel entries in the background.
  Widget _styleFlow(BuildContext context, HomePageState state) {
    return BlocBuilder<StyleBatchCubit, StyleBatchState>(
      builder: (context, batch) {
        final firstStyle = batch.firstReadyStyle;
        if (firstStyle != null &&
            !state.resultShown &&
            !_closing &&
            !_openingFirstResult) {
          _openingFirstResult = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!context.mounted || _closing) return;
            final cubit = context.read<HomeCubit>();
            // photo == null means the session was cleared (user closed the
            // page) — re-opening a result now would leak a stale
            // resultShown=true into the NEXT capture (the "black second
            // photo" bug).
            if (cubit.state.resultShown || cubit.state.photo == null) return;
            cubit.openResult(firstStyle, batch.done[firstStyle]!);
          });
        }
        // The callback above changes HomeCubit on the next frame. Until then,
        // keep showing the live generation view without flashing the photo.
        return _styleBatchView(context, state, batch);
      },
    );
  }

  /// Generation state (Figma nodes 1:1068 / 1:1102): the freshly generated
  /// avatar fills the backdrop while a compact progress block and a live bottom
  /// slider sit at the bottom. Each avatar is appended to the slider in
  /// real-time as the fast API completes it — no pull-up to discover.
  Widget _styleBatchView(
    BuildContext context,
    HomePageState state,
    StyleBatchState batch,
  ) {
    // Show each freshly generated avatar in the backdrop as it arrives, so the
    // wait feels alive; falls back to the captured photo until the first one is
    // ready.
    final latest = batch.done.isNotEmpty ? batch.done.values.last : null;
    // Generated styles in canonical order for the live slider, with the
    // REFERENCE MODEL (temporary) baseline pinned on the end — it's ready
    // from the first frame, so it shows up before any real style does.
    final readyStyles = batch.displayStyles;
    return Stack(
      fit: StackFit.expand,
      children: [
        Column(
          children: [
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 450),
                layoutBuilder: (currentChild, previousChildren) => Stack(
                  fit: StackFit.expand,
                  children: [...previousChildren, ?currentChild],
                ),
                child: latest != null
                    ? Padding(
                        key: ValueKey(batch.done.length),
                        padding: const EdgeInsets.fromLTRB(48, 90, 48, 16),
                        child: Image.memory(
                          latest,
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.none,
                          gaplessPlayback: true,
                        ),
                      )
                    : _CaptureImage(state: state, key: const ValueKey('photo')),
              ),
            ),
            Container(
              width: double.infinity,
              color: const Color(0xFF0F141A),
              padding: EdgeInsets.fromLTRB(
                20,
                18,
                20,
                MediaQuery.of(context).padding.bottom + 16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _BatchProgress(batch: batch),
                  _retryFailed(context, batch),
                  const SizedBox(height: 16),
                  _LiveStyleSlider(
                    styles: readyStyles,
                    done: batch.displayBytes,
                  ),
                ],
              ),
            ),
          ],
        ),
        V2CloseButton(onTap: _close),
      ],
    );
  }

  void _handleHomeError(BuildContext context, HomePageState state) {
    final l = AppLocalizations.of(context)!;
    switch (state.errorMessage) {
      case 'uploadTimeout':
        _snack(context, l.uploadTimeout);
        break;
      default:
        _snack(context, l.uploadFail);
        break;
    }
  }

  void _snack(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red,
        duration: const Duration(seconds: 4),
      ),
    );
  }
}

/// Full-bleed result image: the transparent sprite over its archetype backdrop.
/// Shows a spinner while a regeneration is in flight.
class _ResultImage extends StatelessWidget {
  final Uint8List? bytes;
  final bool loading;
  final String style;
  const _ResultImage({
    required this.bytes,
    required this.loading,
    required this.style,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(decoration: BoxDecoration(gradient: backdropFor(style))),
        if (bytes != null)
          // Padding so the whole fighter is on screen — feet included — and
          // FilterQuality.none because the default smooths on upscale, which
          // is exactly what turns pixel art back into a blur.
          Padding(
            padding: const EdgeInsets.fromLTRB(48, 90, 48, 16),
            child: Image.memory(
              bytes!,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.none,
              gaplessPlayback: true,
            ),
          ),
        if (loading)
          Container(
            color: Colors.black.withValues(alpha: 0.3),
            alignment: Alignment.center,
            child: const SizedBox(
              width: 38,
              height: 38,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: V2.accent,
              ),
            ),
          ),
      ],
    );
  }
}

/// Compact progress block for the generation screen. The first result usually
/// arrives quickly and is opened immediately; the timer sets that expectation
/// without pretending the remote queue has an exact completion time.
class _BatchProgress extends StatefulWidget {
  final StyleBatchState batch;
  const _BatchProgress({required this.batch});

  @override
  State<_BatchProgress> createState() => _BatchProgressState();
}

class _BatchProgressState extends State<_BatchProgress> {
  Timer? _timer;
  int _elapsedSeconds = 0;

  @override
  void didUpdateWidget(covariant _BatchProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.batch.completed != widget.batch.completed) {
      _elapsedSeconds = 0;
    }
  }

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsedSeconds++);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final batch = widget.batch;
    final progress = batch.total == 0 ? 0.0 : batch.completed / batch.total;
    final tr = Localizations.localeOf(context).languageCode == 'tr';
    final estimate = batch.estimateSeconds;
    final secondsLeft = estimate == null ? null : estimate - _elapsedSeconds;
    final displayedSeconds = secondsLeft == null
        ? _elapsedSeconds
        : secondsLeft.clamp(0, estimate!);
    final timeLabel = tr ? '$displayedSeconds sn' : '${displayedSeconds}s';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            SvgPicture.asset(
              'assets/v2/create/styles_star.svg',
              width: 28,
              height: 22,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                l.generatingAvatarStyles,
                style: V2.heading(size: 18),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          tr
              ? '${batch.done.length} savaşçı hazır · ${batch.total - batch.completed} hazırlanacak. Süre sıradaki savaşçı içindir.'
              : '${batch.done.length} fighters ready · ${batch.total - batch.completed} remaining. Time is for the next fighter.',
          style: V2.body(size: 13, color: Colors.white70),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Icon(Icons.timer_outlined, size: 16, color: V2.accent),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                timeLabel,
                style: V2.button(size: 12, color: V2.accent),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 10,
                  backgroundColor: const Color(0xFF242C36),
                  valueColor: const AlwaysStoppedAnimation(V2.accent),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              l.stylesCount(batch.completed, batch.total),
              style: V2.button(size: 14, color: V2.accent),
            ),
          ],
        ),
      ],
    );
  }
}

/// Live bottom slider that grows as each fast-preview avatar arrives. Avatars
/// scale in and the list auto-scrolls to the newest one.
class _LiveStyleSlider extends StatefulWidget {
  final List<String> styles;
  final Map<String, Uint8List> done;

  const _LiveStyleSlider({required this.styles, required this.done});

  @override
  State<_LiveStyleSlider> createState() => _LiveStyleSliderState();
}

class _LiveStyleSliderState extends State<_LiveStyleSlider> {
  final ScrollController _controller = ScrollController();

  @override
  void didUpdateWidget(covariant _LiveStyleSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.styles.length != oldWidget.styles.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_controller.hasClients) return;
        _controller.animateTo(
          _controller.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final styles = widget.styles;
    if (styles.isEmpty) {
      return SizedBox(
        height: 64,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            AppLocalizations.of(context)!.analyzing,
            style: V2.body(size: 13, color: Colors.white54),
          ),
        ),
      );
    }
    return SizedBox(
      height: 64,
      child: ListView.separated(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        itemCount: styles.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          return _SliderThumb(
            key: ValueKey(styles[i]),
            bytes: widget.done[styles[i]]!,
          );
        },
      ),
    );
  }
}

/// A single circular thumbnail in the live slider, with a scale-in entry.
class _SliderThumb extends StatefulWidget {
  final Uint8List bytes;
  const _SliderThumb({super.key, required this.bytes});

  @override
  State<_SliderThumb> createState() => _SliderThumbState();
}

class _SliderThumbState extends State<_SliderThumb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
  )..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: CurvedAnimation(parent: _controller, curve: Curves.easeOutBack),
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFFB7B7B7), width: 1),
        ),
        child: ClipOval(
          child: Image.memory(
            widget.bytes,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.none,
            gaplessPlayback: true,
          ),
        ),
      ),
    );
  }
}

/// Result carousel where the selected style is enlarged with a white ring and
/// auto-centred (Figma node 1:867).
class _SpecialAbilityInfo extends StatelessWidget {
  const _SpecialAbilityInfo({required this.style});

  final String style;

  @override
  Widget build(BuildContext context) {
    final ability = abilityForStyle(style);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: Semantics(
        label:
            'Özel saldırı: ${ability.label}. ${ability.description} Blok sonrası: ${ability.guardBonus}',
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF1D2830),
            border: Border.all(color: CombatStyle.gold.withValues(alpha: .55)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              const Icon(Icons.bolt_rounded, color: CombatStyle.gold, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'ÖZEL SALDIRI · ${ability.label}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: CombatStyle.gold,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        letterSpacing: .7,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${ability.description} Blok sonrası: ${ability.guardBonus}',
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: CombatStyle.ivory,
                        fontSize: 12,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ResultSelectedCarousel extends StatefulWidget {
  final List<String> styles;
  final Map<String, Uint8List> done;
  final String selected;
  final ValueChanged<String> onSelect;

  const _ResultSelectedCarousel({
    required this.styles,
    required this.done,
    required this.selected,
    required this.onSelect,
  });

  @override
  State<_ResultSelectedCarousel> createState() =>
      _ResultSelectedCarouselState();
}

class _ResultSelectedCarouselState extends State<_ResultSelectedCarousel> {
  final ScrollController _controller = ScrollController();
  final Map<String, GlobalKey> _keys = {};
  String? _lastCentered;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_lastCentered == widget.selected) return;
      final ctx = _keys[widget.selected]?.currentContext;
      if (ctx == null) return;
      _lastCentered = widget.selected;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.5,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    });

    return SizedBox(
      height: 84,
      child: ListView.separated(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: widget.styles.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, i) {
          final style = widget.styles[i];
          final sel = style == widget.selected;
          final bytes = widget.done[style]!;
          final double size = sel ? 72 : 50;
          final key = _keys.putIfAbsent(style, () => GlobalKey());
          return Center(
            child: GestureDetector(
              key: key,
              onTap: () => widget.onSelect(style),
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: sel ? Colors.white : const Color(0xFFB7B7B7),
                    width: sel ? 2.5 : 1,
                  ),
                ),
                child: ClipOval(
                  child: Image.memory(
                    bytes,
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.none,
                    gaplessPlayback: true,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The captured/selected photo with live fast-preview overlay (pre-generation).
class _CaptureImage extends StatelessWidget {
  final HomePageState state;
  const _CaptureImage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final fast = state.fastPreviewBytes;
    Widget img;
    if (fast != null) {
      img = Image.memory(
        fast,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.none,
        gaplessPlayback: true,
      );
    } else if (state.photo != null) {
      img = Image.file(File(state.photo!.path), fit: BoxFit.contain);
    } else {
      img = const ColoredBox(color: Colors.black);
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        img,
        if (state.fastLoading)
          Container(
            color: Colors.black.withValues(alpha: 0.25),
            alignment: Alignment.center,
            child: const SizedBox(
              width: 38,
              height: 38,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: V2.accent,
              ),
            ),
          ),
      ],
    );
  }
}

/// Pre-generation style row (Figma node 1:775): blurred, non-interactive style
/// thumbnails flanking an empty white ring in the centre. The only active
/// control on this screen is the "Create Avatar Styles" button.
class _StylePlaceholderRow extends StatelessWidget {
  const _StylePlaceholderRow();

  @override
  Widget build(BuildContext context) {
    final styles = HomeCubit.availableStyles;
    final left = styles.take(2).toList();
    final right = styles.skip(2).take(2).toList();
    return SizedBox(
      height: 84,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (final s in left) ...[
            _blurredThumb(s),
            const SizedBox(width: 14),
          ],
          // Empty centre ring (no style selected yet).
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2.5),
            ),
          ),
          for (final s in right) ...[
            const SizedBox(width: 14),
            _blurredThumb(s),
          ],
        ],
      ),
    );
  }

  Widget _blurredThumb(String style) {
    final assetName = HomeCubit.styleToAssetName[style]!;
    return Container(
      width: 50,
      height: 50,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFFB7B7B7), width: 1),
      ),
      child: ClipOval(
        child: ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: 1.2, sigmaY: 1.2),
          child: Image.asset(
            'assets/homepage/styles/$assetName.png',
            fit: BoxFit.cover,
          ),
        ),
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  const _PrimaryButton({required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: ElevatedButton(
        onPressed: onPressed,
        style: V2.primaryButtonStyle(),
        child: Text(label, style: V2.button(size: 17)),
      ),
    );
  }
}
