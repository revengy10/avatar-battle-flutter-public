import 'dart:async';
import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:injectable/injectable.dart';
import 'package:avatarx/repository/photo_repository.dart';
import 'package:avatarx/services/analytics/avatar_analytics.dart';
import 'package:avatarx/models/photo_response.dart';

import '../bloc/bloc_state.dart';

// Registered as a singleton so the app-level instance (provided in main.dart)
// is the SAME one returned by getIt<HomeCubit>() elsewhere (signOut /
// auth-expired resets). A factory would hand those callers a throwaway copy and
// the live state would never reset.
@lazySingleton
class HomeCubit extends Cubit<HomePageState> {
  final PhotoRepository _repository;
  final ImagePicker _imagePicker;
  final AvatarAnalytics _analytics;

  CancelToken? _fastCancelToken;
  int _fastRequestId = 0;

  /// Battle poses already generated this session, keyed by style.
  ///
  /// Fighting with one avatar, going back and fighting with a second used
  /// to be the same three generations all over again; going back to the
  /// FIRST one, a third set. Nothing was reused, and each round trip is
  /// 30-45 seconds a piece against a backend that takes one request at a
  /// time. Re-entering a fight with an avatar already prepared is now
  /// instant, which is also what makes trying several of the twelve
  /// bearable at all.

  // ---------------------------------------------------------------------------
  // Warrior styles
  //
  // A "style" here is a warrior archetype, not an art style. What separates two
  // results is the armour, not the rendering.
  //
  // That distinction is why every archetype runs on ONE base LoRA. Sending a
  // different LoRA per archetype produced the "this one looks like a Van Gogh,
  // that one looks like a drawing" spread: `avatarx-lora` *is* the art style,
  // and it outweighs anything the instruction prompt asks for.
  //
  /// Shared backend rendering style for all full-body gallery fighters.
  static const String baseLora = 'Pixel';

  /// Archetype -> worn gear, injected into `avatarx-instruction`.
  ///
  /// Full-body gear: the gallery sprite is framed head to feet, so legs and
  /// boots are visible and worth naming. Held weapons are still left out — the
  /// model places them unpredictably and a stray arm ruins the silhouette.
  ///
  /// Materials and wear are named explicitly ("riveted", "scuffed") because
  /// naming a material is what makes the model render a surface instead of a
  /// flat colour block.
  static const Map<String, String> warriorArchetypes = {
    'knight':
        // Two rounds of this. "Plate armour with pauldrons and a
        // breastplate" left the upper arms and thighs bare — a bare arm
        // reads as heroic to the model unless something says otherwise.
        // Naming each piece (pauldron, arm harness, cuisse, knee cop) did
        // not fix it either: those are words about armour, not about
        // coverage, and the gaps between the named pieces stayed open. What
        // works is describing the RUN of it — shoulder to fingertips, hip
        // to foot — and then stating where skin is allowed to appear at
        // all, which is a thing the model can check its own drawing
        // against.
        'full steel plate over chainmail, with steel covering the whole arm '
        'from shoulder to fingertips and the whole leg from hip to foot, an '
        'engraved breastplate and a mail skirt — the only bare skin anywhere '
        'on this fighter is the face and the neck',
    // One entry per fighter in the roster, and nothing else. Eleven legacy
    // archetypes used to sit under these; their only readers were the pose
    // generator and the angle test page, both of which went with Flame.
    //
    // 'knight_red' (Crimson Knight) was retired here: it was the silver
    // knight in a red tabard, and next to it in the picker the two read as
    // the same fighter twice. Its sprite sheets, clips and controller are
    // still in the Unity project, so bringing it back is one row in each of
    // these maps.
    'martial_hero':
        // Read off the ready-made sprite frame by frame rather than
        // guessed, because the generated fighter and the one in the battle
        // scene are supposed to be the same character. The idle frame is a
        // high-angle view, which is why it takes a moment to parse: wide
        // flat hat brim at the top in near-black plum (69,36,50), a crimson
        // cape across the shoulders (206,32,56), a pale warm-grey robe
        // below it (190,172,179) with sleeves running all the way to the
        // wrists, and very dark brown hakama (51,26,25) falling loose over
        // covered feet.
        //
        // The hat sits BACK off the forehead and the hair is named as
        // showing beneath it. Both are load-bearing: an earlier "a red
        // headband" came back as a bald scalp with a band around it,
        // because the model drew the headwear and skipped the hair — and
        // the hair is half of why the face was recognisable.
        'a wide flat-brimmed dark plum straw hat worn tilted back off the '
        'forehead with his own hair showing beneath it and the whole face '
        'uncovered, a crimson red cape hanging from the shoulders, a pale '
        'warm-grey robe whose wide sleeves cover both arms down to the '
        'wrists, loose dark brown hakama trousers, and dark cloth boots '
        'bound with leather cord to just below the knee',
    // The three below were read off their own idle frames, the same way the
    // martial artist's was: the generated picture and the fighter in the
    // scene are meant to be the same character, so the description follows
    // the sprite rather than the archetype's name.
    // Read off their own idle frames, like the three before them.
    'warrior':
        'steel pauldrons and arm guards edged in gold over a grey cuirass, a '
        'deep burgundy tabard falling to the knees, gold knee plates and '
        'steel greaves over dark boots',
    'adventurer':
        // "dark green breeches" came back as pale blue-grey trousers with
        // dashed seams running down both legs and across the crotch -- the
        // model drew stitching, which at this pixel size is a dotted line
        // through the middle of the largest flat area on the fighter.
        // "Breeches" is an unusual enough word that the colour drifted with
        // it, so both are answered at once: a plainer noun, a colour with a
        // second word holding it down, and one flat colour stated where the
        // seams were appearing.
        'a red scarf below the chin, a brown '
        'leather jerkin over a pale grey shirt with light sleeves, dark '
        'olive-green trousers in one flat colour with no seams or stitching, '
        'and tall brown boots',
    'bringer_of_death':
        // The sprite's face is a skull under the hood, which this picture
        // cannot copy -- the face is the whole point of it. So the hood is
        // pushed back and the face stays human, and everything that makes
        // the character read as a reaper is carried by the robe instead.
        'a deep-purple robe with an intact torso, two fitted sleeves and a '
        'lightly worn hem, dark forearm and shin wraps, and a folded cowl low '
        'around the shoulders, with the entire head and face in open view and '
        'natural skin tones clearly separated from the dark cloth',
    'huntress':
        'a fitted olive-green leather tunic over a dark undershirt, brown '
        'leather bracers, a narrow utility belt, dark fitted trousers and '
        'knee-high brown boots, with the whole face uncovered',
    'samurai':
        'a sleeveless white haori over a dark navy gi, a muted red waist '
        'sash, loose navy hakama trousers ending cleanly above the ankles, '
        'dark forearm wraps, and two matching solid charcoal calf-high boots '
        'with warm brown soles and continuous outlines, with the whole face '
        'uncovered',
    'fantasy_warrior':
        'a white fur collar over a clean slate-blue tunic with lighter blue '
        'shoulder panels and long dark-blue sleeves joined continuously from '
        'shoulder to wrist, a plain wide brown belt, fitted oxblood trousers '
        'tucked into tall dark boots, and one blue-grey cape hanging entirely '
        'behind the torso and both arms',
    'medieval_king':
        'a crimson tunic with gold trim under a white fur mantle across the '
        'shoulders, a heavy gold chain of office at the collar, a gold crown, '
        'crossed leather belts, tall dark boots, and a broad deep-blue cape '
        'falling all the way to the ankles',
    'evil_wizard':
        // The sprite wears its hood up and the face is a shadow. This one
        // says HOOD DOWN, because the prompt above refuses to cover a face
        // and a contradiction that big is worth resolving where the costume
        // is described rather than leaving the two clauses to fight.
        // Rewritten from the sprite itself rather than from the idea of a
        // wizard. Measured off its idle frame: the robe is a desaturated
        // plum (41,7,47) falling past the feet, the collar is amber gold
        // (205,122,38) cut into points over the shoulders with a band of the
        // same gold running down the front, and there is no belt, no fur and
        // no layered sleeve anywhere on it — those were mine, and the "broad
        // shouldered grown man" was a patch for a problem the real costume
        // does not have. A collar with structure in it gives the figure
        // shoulders without anyone having to say the word.
        'one continuous dark-plum robe reaching the boots, two matching sleeves '
        'joined at the shoulders, a gold collar and one gold front trim, '
        'with a collar at the neck and the entire photographed hairstyle visible',
  };

  /// Archetype -> what the fighter carries.
  ///
  /// Separate from [warriorArchetypes] because gear and weapons fail
  /// differently. Gear is worn and the model gets it right; a held object is
  /// where a diffusion model bends a blade or leaves it floating beside the
  /// hand.
  ///
  /// Kept to one short phrase each, and that is the fix rather than a
  /// detail. Staging the weapon precisely ("held point-down in the near
  /// hand, a round steel shield strapped to the far arm") produced swords
  /// growing out of forearms — the model spent its attention on the
  /// choreography and stopped drawing the person. Name the object, let it
  /// pose the object.
  ///
  /// These match what the ready-made battle sprite carries, since the point
  /// of naming them is that the picture and the fighter read as the same
  /// character.
  static const Map<String, String> warriorWeapons = {
    // "sheathed in a scabbard at the belt" was too vague and came back as
    // two disconnected pieces: a hilt floating at one hip and a blade tip
    // poking out of the other. Describing the scabbard as one whole object
    // with a stated angle is what the martial artist's katana already had,
    // and that one has never come out broken.
    // REVERTED to the approved wording. Lengthening the scabbard and
    // upgrading the shield turned the sword into a baldric strap slung
    // across the chest with a blade appearing on the far side of the body.
    // Two small additions, both proven elsewhere in this map. "No hand on
    // it" is what stopped the martial artist reaching for his katana, and
    // the near arm was reaching for this hilt the same way -- fingers
    // half-closed on nothing, elbow bent into the chest. And the shield is
    // told which way it faces, because a round shield drawn from behind
    // reads as an inside-out plate.
    'knight':
        'one round shield strapped flat to the left forearm and one longsword '
        'fully enclosed in a plain leather scabbard at the left hip',
    'warrior':
        'one round steel shield strapped flat to the left forearm, with its '
        'decorated front facing outward',
    'adventurer':
        // On the back, but described so it cannot come apart: the king's
        // greatsword failed there because the hilt and the tip surfaced on
        // opposite sides of the torso. Saying only the hilt shows keeps it
        // one object with one visible end.
        'one sword secured inside a scabbard across the back, with its gold '
        'hilt showing above the left shoulder',
    'bringer_of_death':
        'one full-size scythe as tall as the fighter held upright beside the body in the left hand, '
        'fingers wrapped around its straight wooden handle, one crescent blade '
        'fixed directly onto the handle tip with a visible metal joint, blade spanning shoulder width',
    'fantasy_warrior':
        // The count words work and they are all that is kept. Spelling out
        // where the spare blades must not appear worked too, and cost more
        // than it was worth: this fighter and the warlock had the longest
        // weapon clauses in the roster and they were the two that came back
        // flat-eyed and coarser than the rest. Length is paid for out of the
        // render, every time, and the face pays first.
        'one curved sabre fully enclosed in its scabbard at the left hip',
    'medieval_king':
        // Fourth attempt, and the first three failed three different ways
        // while the count word said "single" every time. Two hands on the
        // grip gave a sword held by nobody. One named hand with the other
        // "empty at his side" -- the shape that fixed the warlock's second
        // staff -- gave a sword in EACH hand, mirrored.
        //
        // So the shape is not what saves the warlock and the reaper. What
        // saves them is that a staff topped with a violet flame and a
        // long-handled scythe are objects with no mirror image: drawing a
        // second one would be conspicuous. A plain sword has one, and a
        // symmetrical stance invites it -- which is why the count word keeps
        // losing the argument.
        //
        // Every sheathed weapon in this map works and none has ever come
        // back doubled, so the king gets the wording the silver knight has
        // been using unchanged since it was approved. A scabbard is one
        // object with one visible end, and no hand near it.
        'one broad sword fully enclosed in a gold-mounted scabbard at the '
        'left hip, angled down and back',
    'evil_wizard':
        // The second staff kept appearing because the free hand had nowhere
        // to be: the prompt asks for a fighting stance with both arms
        // visible, so the model raised both, and a raised empty hand next to
        // a raised staff is one short step from two staves. The sprite
        // answers it -- its own free hand hangs DOWN at the side, and a hand
        // that is somewhere specific is a hand that stays empty.
        //
        // The head is a flame with a red core on the sprite, not a crystal;
        // the crystal was mine.
        'a violet magical flame with a red core hovering directly above the '
        'open right palm, with the left hand relaxed',
    'martial_hero':
        // "and both fists raised in a guard" grew a third arm. The stance
        // is already described in the prompt, so this said the pose twice
        // — and a sheathed sword next to a raised-fists instruction is
        // read as a hand on the hilt PLUS two fists. Naming the object and
        // saying no one is holding it leaves the pose to the one place
        // that owns it.
        'one katana fully enclosed in a black scabbard at the waist',
    'huntress':
        'one short hunting spear held upright in her left hand, with its '
        'wooden shaft and firmly attached metal head forming one unbroken '
        'straight silhouette entirely along the left side of her body',
    'samurai':
        'one katana fully enclosed in a black scabbard at the left '
        'hip, with one visible hilt; scabbard and hilt share one continuous axis, both hands empty, no second sword',
  };

  /// Display labels for the archetypes.
  // TODO: move these into app_localizations before this ships.
  static const Map<String, String> warriorArchetypeLabels = {
    'knight': 'Silver Knight',
    'martial_hero': 'Martial Hero',
    'fantasy_warrior': 'Wandering Blade',
    'medieval_king': 'Warrior King',
    'evil_wizard': 'Arcane Warlock',
    'warrior': 'Shieldmaiden',
    'adventurer': 'Nomad',
    'bringer_of_death': 'Reaper',
    'huntress': 'Huntress',
    'samurai': 'Samurai',
    'fire_worm': 'Inferno Worm',
  };

  /// The LoRA name the backend should receive. Every archetype uses the same
  /// one — see [baseLora]. The parameter is kept so callers read naturally and
  /// so per-archetype tuning can come back without touching call sites.
  static String baseStyleFor(String style) => baseLora;

  /// Describe the photographed person before the equipment so costume colours
  /// apply to clothing while the source supplies the face and hair.
  static String warriorPromptFor(String style) {
    final gear = style == 'martial_hero'
        ? 'pale grey robe, brown hakama, crimson cape, plum hat hanging behind the shoulders'
        : warriorArchetypes[style] ?? warriorArchetypes['knight']!;
    final weapon = warriorWeapons[style] ?? warriorWeapons['knight']!;
    return "Costume edit of the supplied photo. Keep this person's own head: "
        'same face shape, jaw, nose, eyes, iris colour, age, skin, hair colour, '
        'cut and hairline. Preserve their expression and gender presentation. '
        'Dress them for battle. Strong stance, boots planted. '
        '$gear. $weapon. Two arms, two anatomically clear hands; relaxed fingers, solid connected equipment, no floating parts. '
        'Full-body hand-pixelled sprite, torso angled right, face toward viewer. '
        'Fine pixel clusters on the face, larger clusters on cloth, soft midtones and '
        'thin local-colour outlines. Flat #00FF00 background.';
  }

  // Styles to flag with a "NEW" badge in the grid.
  static const List<String> newStyles = [
    'warrior',
    'adventurer',
    'bringer_of_death',
    'huntress',
    'samurai',
  ];

  /// The roster, in the order the grid shows it.
  ///
  /// These are FIGHTER MODELS, not art styles: each key names a ready-made
  /// animated character the app ships. One key, one picture, one opponent in
  /// the battle scene. It replaced a list of twelve archetypes that all mapped
  /// onto the same two sprites.
  static const List<String> availableStyles = [
    'knight',
    'martial_hero',
    'fantasy_warrior',
    'medieval_king',
    'evil_wizard',
    'warrior',
    'adventurer',
    'bringer_of_death',
    'huntress',
    'samurai',
  ];

  /// Thumbnail asset per style, used only by the blurred pre-generation row.
  /// Purely decorative — it has no effect on what gets generated. The legacy
  /// entries are kept so nothing that still looks up an old style key hits a
  /// null.
  static const Map<String, String> styleToAssetName = {
    'knight_red': 'oil_painting',
    'martial_hero': 'chinese_ink',
    'knight': 'oil_painting',
    'fantasy_warrior': 'oil_painting',
    'medieval_king': 'oil_painting',
    'evil_wizard': 'van_gogh',
    'warrior': 'oil_painting',
    'adventurer': 'oil_painting',
    'bringer_of_death': 'van_gogh',
    'huntress': 'oil_painting',
    'samurai': 'chinese_ink',
    'viking': 'A. Cartoon',
    'spartan': 'Vector',
    'barbarian': 'Jojo',
    'ninja': 'Pixel',
    'gladiator': 'Poly',
    'ranger': 'Irasutoya',
    'battlemage': 'van_gogh',
    'cyber': '3d_chibi',
    'pirate': 'clay_toy',
    'crusader': 'paper_cutting',
    // Legacy AvatarX styles — no longer generated, kept for safe lookups.
    'Chinese_Ink': 'chinese_ink',
    'Clay_Toy': 'clay_toy',
    '3D_Chibi': '3d_chibi',
    'American_Cartoon': 'A. Cartoon',
    'Irasutoya': 'Irasutoya',
    'Jojo': 'Jojo',
    'LEGO': 'Lego',
    'Origami': 'Origami',
    'Oil_Painting': 'oil_painting',
    'Paper_Cutting': 'paper_cutting',
    'Pixel': 'Pixel',
    'Poly': 'Poly',
    'Rick_Morty': 'rick_morty',
    'Vector': 'Vector',
    'Van_Gogh': 'van_gogh',
    'MS_Paint': 'ms_paint',
  };

  HomeCubit(this._repository, this._imagePicker, this._analytics)
    : super(HomePageState());

  Future<void> pickImage(ImageSource source) async {
    final image = await _imagePicker.pickImage(
      source: source,
      preferredCameraDevice: CameraDevice.front,
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 85,
      requestFullMetadata: false,
    );

    if (image != null) {
      _fastCancelToken?.cancel();
      _fastCancelToken = null;
      emit(
        state.copyWith(
          photo: image,
          clearResponse: true,
          clearFastPreview: true,
          fastLoading: false,
          error: false,
          loading: false,
          processingStage: null,
          resultShown: false,
        ),
      );
    }
  }

  /// Sets a photo captured directly via the camera package (Create flow entry).
  void setCapturedPhoto(XFile image) {
    _fastCancelToken?.cancel();
    _fastCancelToken = null;
    emit(
      state.copyWith(
        photo: image,
        clearResponse: true,
        clearFastPreview: true,
        fastLoading: false,
        error: false,
        loading: false,
        processingStage: null,
        // A fresh capture always starts at the capture-review step. Without
        // this, a stale resultShown=true (e.g. re-armed during the previous
        // page's teardown) opens the new session as an empty black result.
        resultShown: false,
      ),
    );
  }

  Future<void> selectStyle(String style, {bool clearResponse = true}) async {
    emit(state.copyWith(selectedStyle: style, clearResponse: clearResponse));

    if (state.photo != null &&
        !state.loading &&
        state.fastPreviewStyle != style) {
      unawaited(_generateFastPreview(style));
    }
  }

  Future<void> _generateFastPreview(String style) async {
    final photo = state.photo;
    if (photo == null) return;

    _fastCancelToken?.cancel();
    final cancelToken = CancelToken();
    _fastCancelToken = cancelToken;
    final requestId = ++_fastRequestId;

    _analytics.log('avatar_generation_started', {'style': style});
    emit(state.copyWith(fastLoading: true));

    try {
      final bytes = await _repository.generateFastPreview(
        photo,
        style: baseStyleFor(style),
        instruction: _instructionFor(style),
        cancelToken: cancelToken,
        frameSubject: true,
      );
      if (requestId != _fastRequestId) return;
      _analytics.log('avatar_generation_completed', {'style': style});
      emit(
        state.copyWith(
          fastPreviewBytes: bytes,
          fastPreviewStyle: style,
          fastLoading: false,
        ),
      );
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) return;
      if (requestId != _fastRequestId) return;
      _analytics.log('avatar_generation_failed', {'style': style});
      developer.log(
        'fast preview failed: status=${e.response?.statusCode} '
        'body=${e.response?.data}',
        name: 'HomeCubit',
        error: e,
      );
      // Silent failure: keep showing the original photo, no error banner.
      // 401s are handled centrally by the Dio interceptor (snackbar + nav).
      emit(state.copyWith(fastLoading: false));
    } catch (e) {
      if (requestId != _fastRequestId) return;
      _analytics.log('avatar_generation_failed', {'style': style});
      emit(state.copyWith(fastLoading: false));
    }
  }

  /// Full instruction for [style]: the archetype's prompt plus the user's
  /// free-text instruction and any selected quick-adjustments. All parts are
  /// English phrases, as the backend expects.
  String _instructionFor(String style) {
    final parts = <String>[warriorPromptFor(style)];

    if (state.instruction != null && state.instruction!.isNotEmpty) {
      parts.add(state.instruction!);
    }

    return parts.join(' ');
  }

  void openResult(String style, Uint8List bytes) {
    emit(
      state.copyWith(
        selectedStyle: style,
        fastPreviewBytes: bytes,
        fastPreviewStyle: style,
        fastLoading: false,
        resultShown: true,
        clearResponse: true,
        error: false,
      ),
    );
  }

  /// Re-runs the fast generation for the current result style with the latest
  /// instruction / quick-adjustments (customize + quick-adjust flows).

  void closeResult() {
    emit(state.copyWith(resultShown: false));
  }

  /// Persists the current result avatar to the user's Collections.
  /// Returns true on success.
  Future<bool> addToCollections() async {
    final bytes = state.fastPreviewBytes;
    if (bytes == null) return false;
    emit(state.copyWith(savingCollection: true));
    try {
      await _repository.saveGeneratedAvatar(bytes, name: state.selectedStyle);
      emit(state.copyWith(savingCollection: false));
      return true;
    } catch (e) {
      emit(state.copyWith(savingCollection: false));
      return false;
    }
  }

  void updateSliderPosition(double position) {
    emit(state.copyWith(sliderPosition: position));
  }

  void setResponse(PhotoResponse response) {
    emit(state.copyWith(response: response));
  }

  /// Full-quality generation of the currently selected warrior. Unlike the
  /// batch, this goes through the slow endpoint (larger output, full step
  /// count) — it's the only real lever on image quality that lives on this
  /// side of the API.
  Future<void> uploadPhoto() async {
    if (state.photo == null || state.loading) return;

    // The full-quality flow uses the original photo and replaces the preview;
    // cancel any in-flight fast generation so its bytes can't land on top of
    // the high-quality result.
    _fastCancelToken?.cancel();
    _fastCancelToken = null;

    emit(
      state.copyWith(
        loading: true,
        error: false,
        processingStage: 'processing',
        clearFastPreview: true,
        fastLoading: false,
      ),
    );

    try {
      final response = await _repository.uploadPhoto(
        state.photo!,
        selectedStyle: baseStyleFor(state.selectedStyle),
        instruction: _instructionFor(state.selectedStyle),
        onProgressUpdate: (stage) {
          emit(state.copyWith(processingStage: stage));
        },
      );

      emit(
        state.copyWith(
          response: response,
          loading: false,
          error: false,
          processingStage: null,
        ),
      );
    } on DioException catch (e) {
      final isTimeout =
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.sendTimeout ||
          e.type == DioExceptionType.receiveTimeout;
      emit(
        state.copyWith(
          loading: false,
          error: true,
          errorMessage: isTimeout ? 'uploadTimeout' : 'uploadFail',
          processingStage: null,
        ),
      );
    } catch (e) {
      emit(
        state.copyWith(
          loading: false,
          error: true,
          errorMessage: 'uploadFail',
          processingStage: null,
        ),
      );
    }
  }

  void clearPhoto() {
    _fastCancelToken?.cancel();
    _fastCancelToken = null;
    emit(
      state.copyWith(
        clearPhoto: true,
        clearResponse: true,
        clearInstruction: true,
        clearSelectedAdjustments: true,
        clearFastPreview: true,
        fastLoading: false,
        resultShown: false,
        selectedStyle: availableStyles.first,
        error: false,
        loading: false,
        processingStage: null,
      ),
    );
  }

  void clearResponse() {
    emit(
      state.copyWith(
        clearResponse: true,
        clearSelectedAdjustments: true,
        loading: false,
        processingStage: null,
      ),
    );
  }

  void clearError() {
    emit(state.copyWith(error: false, errorMessage: null));
  }

  /// Wipes any user-scoped state. Call on sign-out to prevent the previous
  /// account's photo/response/instruction leaking into the next session.
  void resetForSignOut() {
    _fastCancelToken?.cancel();
    _fastCancelToken = null;
    _fastRequestId = 0;
    emit(HomePageState());
  }
}
