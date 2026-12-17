import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Cuts a generated sprite's flat backdrop away into real transparency.
///
/// The model can't produce an alpha channel, so generation asks for a flat
/// chroma-key green background and it gets removed here.
///
/// **This does not assume the background is actually green.** It used to,
/// and that assumption broke the moment the extra battle poses started
/// being generated from the chosen avatar instead of the photo: those came
/// back on a light grey backdrop (measured: ~(133,129,118)), the green test
/// matched nothing, and the fight showed a grey rectangle around the
/// fighter every time a punch frame flashed up. Asking the prompt for green
/// more loudly is not a fix — whether a diffusion model honours a
/// background instruction is a probability, and this function runs on every
/// generated image in the app.
///
/// So the backdrop is identified by what it IS rather than by what colour
/// it was supposed to be: a flat region the same colour as the frame's
/// border. That description holds for a green screen, a white one, a grey
/// one, and whatever else the model decides to produce.
Uint8List cutChromaKey(Uint8List source) => _processSprite(source);

// Keep pixels decoded through cutout and framing, then encode only once.
Uint8List _processSprite(Uint8List source, {bool frameSubject = false}) {
  final decoded = img.decodeImage(source);
  if (decoded == null) return source;

  final out = decoded.convert(numChannels: 4);
  final w = out.width;
  final h = out.height;
  if (w < 4 || h < 4) {
    return frameSubject ? _encodeFramed(out) : source;
  }

  // Already cut — hand it straight back.
  //
  // The backend can now do this work itself (apps/avatar_battle/cutout.py),
  // which is both faster and more reliable than doing it here. But the
  // switch is a flag that gets turned on while older builds are still
  // installed, so this function has to cope with receiving an image that
  // needs no cutting at all.
  //
  // Doing nothing is not merely polite here, it is required: the border
  // sampling below reads the RGB sitting UNDER fully transparent pixels,
  // which is undefined data, and cutting from it could eat parts of the
  // character. A corner that is already transparent is the signal, and it
  // costs four pixel reads.
  final alreadyCut =
      out.getPixel(0, 0).a < 8 &&
      out.getPixel(w - 1, 0).a < 8 &&
      out.getPixel(0, h - 1).a < 8 &&
      out.getPixel(w - 1, h - 1).a < 8;
  if (alreadyCut) {
    return frameSubject ? _encodeFramed(out) : source;
  }

  // Backdrop colour, taken as the median of several border samples. Every
  // composition the generator is asked for leaves margin on all sides, so
  // the border is background; sampling several points and taking the
  // median survives one that catches a wisp of hair or a vignette.
  final samples = <List<int>>[];
  for (final p in [
    [1, 1],
    [w - 2, 1],
    [1, h - 2],
    [w - 2, h - 2],
    [w ~/ 2, 1],
    [w ~/ 2, h - 2],
    [1, h ~/ 2],
    [w - 2, h ~/ 2],
  ]) {
    final px = out.getPixel(p[0], p[1]);
    samples.add([px.r.toInt(), px.g.toInt(), px.b.toInt()]);
  }
  int median(int channel) {
    final v = samples.map((s) => s[channel]).toList()..sort();
    return v[v.length ~/ 2];
  }

  final bgR = median(0);
  final bgG = median(1);
  final bgB = median(2);

  // How far a pixel may sit from the backdrop colour and still be cut
  // outright.
  //
  // Deliberately TIGHT. The first version of this used 58 and ate the
  // character: a grey backdrop and grey-blue armour are only ~33 units
  // apart in this metric, so a generous threshold deletes the fighter
  // along with the background. The backdrop is flat by construction, so
  // it doesn't need generosity — it needs just enough room for
  // compression noise and the texture the LoRA paints into it.
  const double solid = 24;

  // Feather band beyond [solid]: pixels this close to the backdrop are
  // faded rather than cut, so the silhouette doesn't come out with a
  // hard, jagged edge.
  const double feather = 10;

  // An enclosed backdrop-coloured region this size or smaller is cut too;
  // anything larger is left alone. See the second pass below for why this
  // cap exists and how it was chosen.
  final maxEnclosedArea = (w * h * 0.06).round();

  double distanceSq(int r, int g, int b) {
    final dr = (r - bgR).toDouble();
    final dg = (g - bgG).toDouble();
    final db = (b - bgB).toDouble();
    // Weighted toward green because a green screen's spill is the case
    // that has to be cut hardest. On a neutral backdrop all three channels
    // move together, so the weighting costs nothing there.
    return (dr * dr * 0.9 + dg * dg * 1.3 + db * db * 0.8) / 3;
  }

  final solidSq = solid * solid;
  final outerSq = (solid + feather) * (solid + feather);

  // Which pixels are close enough to the backdrop to be candidates, worked
  // out once up front. Both passes below ask this question repeatedly and
  // `getPixel` is the expensive part of this whole function, so paying for
  // one sweep here is cheaper than paying per lookup.
  final near = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final px = out.getPixel(x, y);
      if (distanceSq(px.r.toInt(), px.g.toInt(), px.b.toInt()) <= outerSq) {
        near[y * w + x] = 1;
      }
    }
  }

  // Applies the cut to one pixel: fully transparent inside `solid`, faded
  // through the feather band, with the colour pulled away from the backdrop
  // so a green screen leaves no green rim.
  //
  // Returns true when the pixel was cut outright, which is also the signal
  // that the fill may keep spreading through it — a feathered pixel is the
  // edge of the silhouette, and spreading past it would push the cut in
  // under the character.
  bool cutPixel(int x, int y) {
    final px = out.getPixel(x, y);
    final d = distanceSq(px.r.toInt(), px.g.toInt(), px.b.toInt());

    if (d > solidSq) {
      final t = ((d - solidSq) / (outerSq - solidSq)).clamp(0.0, 1.0);
      px.a = (t * 255).round();
      px.r = (px.r + (px.r - bgR) * 0.35 * (1 - t)).round().clamp(0, 255);
      px.g = (px.g + (px.g - bgG) * 0.35 * (1 - t)).round().clamp(0, 255);
      px.b = (px.b + (px.b - bgB) * 0.35 * (1 - t)).round().clamp(0, 255);
      return false;
    }

    px.a = 0;
    return true;
  }

  // Four-way, not eight: diagonal spread leaks through single-pixel gaps
  // in a thin silhouette (a sword, a strand of hair) and eats whatever is
  // behind it.
  List<int> neighbours(int i) {
    final x = i % w;
    final y = i ~/ w;
    return [
      if (x > 0) i - 1,
      if (x < w - 1) i + 1,
      if (y > 0) i - w,
      if (y < h - 1) i + w,
    ];
  }

  // 0 = untouched, 1 = reached by the border fill, 2 = examined by the
  // enclosed-region pass.
  final visited = Uint8List(w * h);

  // ---------------------------------------------------------------------
  // Pass 1 — flood fill inward from the border.
  //
  // This is the bulk of the backdrop and it is removed unconditionally.
  // ---------------------------------------------------------------------
  final queue = Queue<int>();

  void seed(int x, int y) {
    final i = y * w + x;
    if (visited[i] != 0 || near[i] == 0) return;
    visited[i] = 1;
    queue.add(i);
  }

  for (var x = 0; x < w; x++) {
    seed(x, 0);
    seed(x, h - 1);
  }
  for (var y = 0; y < h; y++) {
    seed(0, y);
    seed(w - 1, y);
  }

  while (queue.isNotEmpty) {
    final i = queue.removeFirst();
    if (!cutPixel(i % w, i ~/ w)) continue;
    for (final n in neighbours(i)) {
      if (visited[n] != 0 || near[n] == 0) continue;
      visited[n] = 1;
      queue.add(n);
    }
  }

  // ---------------------------------------------------------------------
  // Pass 2 — enclosed backdrop-coloured islands.
  //
  // Pass 1 alone leaves behind every patch of backdrop that isn't
  // connected to the frame edge, and on a real sprite there are always
  // several: the gap between a bent arm and the body, the triangle under
  // a raised elbow, the chroma spill the generator paints into the edge
  // of the hair. Those showed up in the app as bright green blobs stuck
  // to the fighter — the backdrop was gone but the character had green
  // holes in him.
  //
  // Those regions are backdrop, so they get cut. But cutting *every*
  // matching region unconditionally would undo the protection pass 1 gave
  // us for free: a character wearing armour the same colour as the
  // backdrop would lose the armour. Hence the area cap. A green-armoured
  // torso runs to a good tenth of the frame; an arm gap is one or two
  // percent, and a spill patch in the hair is far less. 6% sits with a
  // wide margin on either side of that gap.
  // ---------------------------------------------------------------------
  final region = <int>[];
  final pending = Queue<int>();

  for (var start = 0; start < visited.length; start++) {
    if (visited[start] != 0 || near[start] == 0) continue;

    // Collect the whole connected island first — the decision to cut is
    // about its total size, so nothing can be written until it is known.
    region.clear();
    visited[start] = 2;
    pending.add(start);
    while (pending.isNotEmpty) {
      final i = pending.removeFirst();
      region.add(i);
      for (final n in neighbours(i)) {
        if (visited[n] != 0 || near[n] == 0) continue;
        visited[n] = 2;
        pending.add(n);
      }
    }

    if (region.length > maxEnclosedArea) continue;
    for (final i in region) {
      cutPixel(i % w, i ~/ w);
    }
  }

  // ---------------------------------------------------------------------
  // Pass 3 — spill.
  //
  // The two passes above only ever ask how close a pixel is to the backdrop
  // colour, and that misses the thing people actually notice: the FRINGE.
  // Every pixel along the silhouette is a blend of the character and the
  // screen behind it — half hair, half backdrop — and a blend sits nowhere
  // near the backdrop colour, so no threshold catches it. It stays fully
  // opaque and it is unmistakably tinted. On a fur collar or a head of
  // hair, where the edge runs for thousands of pixels, that reads as a
  // coloured outline traced around the fighter, with confetti caught
  // between the strands.
  //
  // The old green-dominance cut never showed this, because it deleted every
  // green-dominant pixel in the frame and the fringe went with it. That is
  // also why it deleted green armour.
  //
  // The correction is the standard one: pull the backdrop's hue back out of
  // the pixel without touching its brightness, and do it ONLY within a few
  // pixels of an edge that was actually cut. Restricting it to that band is
  // what makes it safe — a ranger's green cloak in the middle of the
  // silhouette is never reached, whatever colour the backdrop happened to
  // be. Measured on a rendered test sprite with antialiased hair strands: 8
  // pixels of band takes 997 tinted pixels to 0 and leaves the interior of
  // a same-coloured garment byte-identical.
  // ---------------------------------------------------------------------

  // Which channels the backdrop is made of. Green screen -> {g}; a magenta
  // one -> {r, b}. Written this way so the cut does not have to know which
  // colour the prompt asked for, and keeps working if that changes.
  final bgMax = math.max(bgR, math.max(bgG, bgB));
  final bgMin = math.min(bgR, math.min(bgG, bgB));
  final bgMid = (bgMax + bgMin) / 2;
  final keyChannels = <int>[
    if (bgR > bgMid) 0,
    if (bgG > bgMid) 1,
    if (bgB > bgMid) 2,
  ];

  // A backdrop with no colour to it — white, black, flat grey — cannot
  // spill a hue onto anything, and there is nothing to correct.
  if (bgMax - bgMin > 40 && keyChannels.isNotEmpty && keyChannels.length < 3) {
    // Radius of the band around a cut edge, in pixels. Antialiasing is one
    // or two pixels wide whatever the image size, so this is generous; it
    // is scaled with width only so the behaviour holds if the generated
    // size changes.
    final bandRadius = math.max(4, (w / 96).round());

    // What fraction of the tint survives. Not zero: flattening the key
    // channels exactly onto the others gives the edge a hard, cut-out look,
    // and a trace keeps it reading as shading.
    const double spillKeep = 0.15;

    // ...but never more than this many levels of it, whatever the fraction
    // works out to. Without the ceiling a pixel that is very nearly pure
    // backdrop keeps 15% of a lead of 255 — still 38 levels of visible
    // colour, and those are exactly the pixels sitting in the feathered edge
    // where the tint shows against the arena.
    const double spillCeiling = 12;

    // Distance, in pixels, from the nearest fully cut pixel — grown
    // outwards from the transparency the passes above produced and stopped
    // at [bandRadius], so this stays a narrow sweep along the silhouette
    // rather than a walk over the whole image.
    final band = Uint8List(w * h);
    final frontier = Queue<int>();
    for (var i = 0; i < w * h; i++) {
      if (out.getPixel(i % w, i ~/ w).a <= 0) {
        band[i] = 1;
        frontier.add(i);
      }
    }
    while (frontier.isNotEmpty) {
      final i = frontier.removeFirst();
      final d = band[i];
      if (d > bandRadius) continue;
      for (final n in neighbours(i)) {
        if (band[n] != 0) continue;
        band[n] = d + 1;
        frontier.add(n);
      }
    }

    for (var i = 0; i < w * h; i++) {
      if (band[i] < 2) continue; // 0 = out of band, 1 = already transparent
      final px = out.getPixel(i % w, i ~/ w);
      if (px.a <= 0) continue;

      final v = [px.r.toInt(), px.g.toInt(), px.b.toInt()];
      var keyLevel = 255;
      var restLevel = 0;
      for (var c = 0; c < 3; c++) {
        if (keyChannels.contains(c)) {
          keyLevel = math.min(keyLevel, v[c]);
        } else {
          restLevel = math.max(restLevel, v[c]);
        }
      }

      final lead = keyLevel - restLevel;
      if (lead <= 0) continue;

      final corrected = (restLevel + math.min(lead * spillKeep, spillCeiling))
          .round()
          .clamp(0, 255);
      for (final c in keyChannels) {
        v[c] = math.min(v[c], corrected);
      }
      px.r = v[0];
      px.g = v[1];
      px.b = v[2];
    }
  }

  // level 3 rather than the default 6: this runs once per generated image,
  // four times per battle, on the phone, and the pure-Dart deflate is the
  // slowest step in the whole cut. The result is a few percent larger and
  // nobody ever sees it on disk.
  return frameSubject
      ? _encodeFramed(out)
      : Uint8List.fromList(img.encodePng(out, level: 3));
}

/// Cut the backdrop, then centre what is left in a frame of its own.
///
/// The generator is asked for a generous band of empty background around the
/// figure — that margin is what stops it cropping the feet — so the raw cut
/// leaves a fighter floating somewhere in a mostly empty frame, and every
/// tile that shows it makes the character small and off-centre. Cropping to
/// the subject is what the old head-onto-sprite composite used to do on the
/// way past; it still has to happen, it just has nothing to do with
/// compositing any more.
///
/// Two guards, because a crop driven by the cut inherits the cut's failures:
/// if almost nothing survived the cut the crop would be a speck, and if
/// almost everything did then the backdrop was never found and there is
/// nothing to crop. Either way the uncropped image is the safer answer.
Uint8List cutAndFrameSubject(Uint8List source) =>
    _processSprite(source, frameSubject: true);

Uint8List _encodeFramed(img.Image cut) {
  final framed = _frameDecoded(cut);
  return Uint8List.fromList(img.encodePng(framed, level: 3));
}

img.Image _frameDecoded(img.Image cut) {
  // Preserve the uncleaned cut for the existing crop-safety fallbacks.
  final image = img.Image.from(cut);

  _dropKeyResidue(image);
  _clearFaintPixels(image);
  _erodeEdge(image, 2);

  final trimmed = img.trim(image, mode: img.TrimMode.transparent);
  if (trimmed.width == 0 || trimmed.height == 0) return cut;

  final subject = trimmed.width * trimmed.height;
  final whole = image.width * image.height;
  if (subject < whole * 0.02 || subject > whole * 0.995) return cut;

  return _centreInPortrait(trimmed);
}

/// Erase what is left of the chroma backdrop after the main cut has run.
///
/// The cut spreads from the border through pixels close to the backdrop
/// colour, so it takes the backdrop and stops. It does not take a patch the
/// generator DREW in a near-backdrop colour — asked for no ground, it kept
/// drawing a green smear under the fighter's boots in the same key green a
/// few shades darker, which failed the colour test, kept its alpha, and
/// shipped as a puddle. It also dragged the crop box out with it, which is
/// why that fighter sat off-centre in its tile.
///
/// Seed and grow, in that order, and both halves are load-bearing:
///
/// SEED — pixels that can only be key green: bright, and far more green than
/// red or blue. The ratios matter more than the brightness. A first version
/// tested green-dominance alone and took the tint out of a pair of glasses
/// lenses (measured at 46,101,75) leaving holes in the face; that colour is
/// only 1.35x greener than its blue, while the puddle runs past 3x.
///
/// GROW — from those seeds through any green-dominant neighbour, however
/// dark. This is what the previous version got wrong in the other direction:
/// it spread inward from the transparency instead, and the model had drawn a
/// dark outline AROUND the puddle, so the fill hit the outline and stopped
/// with the puddle untouched. Growing outward from inside the patch reaches
/// its own outline from behind. Growth cannot leak into the figure because
/// armour, skin, cloth and leather are never green-dominant, and it cannot
/// start inside the figure because nothing there is key green.
void _dropKeyResidue(img.Image image) {
  final w = image.width;
  final h = image.height;
  final seen = Uint8List(w * h);
  final queue = Queue<int>();

  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final px = image.getPixel(x, y);
      if (px.a == 0) continue;
      if (px.g > 90 && px.g > px.r * 1.4 && px.g > px.b * 1.6) {
        final index = y * w + x;
        seen[index] = 1;
        px.setRgba(0, 0, 0, 0);
        queue.add(index);
      }
    }
  }

  const stepX = [1, -1, 0, 0];
  const stepY = [0, 0, 1, -1];

  while (queue.isNotEmpty) {
    final index = queue.removeFirst();
    final x = index % w;
    final y = index ~/ w;

    for (var step = 0; step < 4; step++) {
      final nx = x + stepX[step];
      final ny = y + stepY[step];
      if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;

      final neighbour = ny * w + nx;
      if (seen[neighbour] == 1) continue;
      seen[neighbour] = 1;

      final px = image.getPixel(nx, ny);
      if (px.a == 0) continue;
      if (px.g <= px.r * 1.1 || px.g <= px.b * 1.1) continue;

      px.setRgba(0, 0, 0, 0);
      queue.add(neighbour);
    }
  }
}

/// Zero anything barely opaque, so the crop box is the figure and nothing
/// else.
///
/// The cut leaves a rim of nearly-transparent pixels where the backdrop met
/// the hair and the shield, and a few isolated specks further out. They are
/// invisible on screen and they still count as content: `trim` keeps any
/// pixel with an alpha above zero, so the crop box was being set by a halo
/// rather than by the fighter. Each fighter had a different halo, so each
/// one came out a different size and sat off-centre in its tile — the
/// Silver Knight worst of all.
void _clearFaintPixels(img.Image image) {
  for (final px in image) {
    if (px.a > 0 && px.a < 40) px.setRgba(0, 0, 0, 0);
  }
}

/// Shave [depth] pixels off the outside of whatever survived the cut.
///
/// The cut ends at the last pixel that was mostly backdrop, which leaves the
/// row that was half backdrop and half fighter still standing. Against the
/// dark app background that row reads as a pale outline tracing the whole
/// silhouette — measured at (91,93,97) on a fighter whose own outline is
/// nearly black — and it is why some avatars looked like they had a jagged
/// second contour around them while others looked clean.
///
/// Why some and not others: the generator does not always honour the green
/// backdrop. When it returns a neutral grey one instead, [cutChromaKey]
/// still finds and removes it — it identifies the backdrop by flood-filling
/// from the border rather than by colour — but the blended rim it leaves is
/// grey, and grey is exactly the colour that shows up against a dark UI. The
/// green version of the same rim was invisible, so the fault looked like two
/// different generators when it was one cut behaving the same way twice.
///
/// Erosion rather than another colour test, because there is no colour to
/// test against: the rim is whatever the backdrop happened to be that time.
/// Two pixels is nothing here — the source is 768px wide and one drawn pixel
/// of the art is six or seven of them.
void _erodeEdge(img.Image image, int depth) {
  final w = image.width;
  final h = image.height;

  for (var pass = 0; pass < depth; pass++) {
    final doomed = <int>[];

    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (image.getPixel(x, y).a == 0) continue;
        final exposed =
            x == 0 ||
            y == 0 ||
            x == w - 1 ||
            y == h - 1 ||
            image.getPixel(x - 1, y).a == 0 ||
            image.getPixel(x + 1, y).a == 0 ||
            image.getPixel(x, y - 1).a == 0 ||
            image.getPixel(x, y + 1).a == 0;
        if (exposed) doomed.add(y * w + x);
      }
    }

    // Collected first, cleared after: clearing as we go would let this pass
    // eat into the pixel behind the one it just removed, and two passes would
    // take a dozen.
    for (final index in doomed) {
      image.getPixel(index % w, index ~/ w).setRgba(0, 0, 0, 0);
    }
  }
}

/// Put [subject] in the middle of its own frame, at the same size every
/// time.
///
/// Two jobs, and they are the same job: every fighter has to come out
/// centred, and every fighter has to come out the same size as the others.
/// The frame is therefore built around the figure rather than the figure
/// being fitted into a frame — its height sets the canvas height, so the
/// figure is always [_fill] of it and always lands in the middle.
///
/// A wide stance widens the canvas instead of growing it. Growing it would
/// hold the ratio but shrink that fighter against the rest, which is the
/// difference the eye actually catches in a row of tiles.
///
/// The figure is never resized, only padded. Scaling would resample the
/// pixel grid, and the whole look depends on that grid staying exactly as
/// drawn.
img.Image _centreInPortrait(img.Image subject) {
  // How much of the frame's height the fighter fills. Tuned by eye against
  // the picker: 0.91 left a visible band of nothing above the head.
  const fill = 0.96;

  final height = (subject.height / fill).round();
  var width = (height * 3 / 4).round();
  if (subject.width > width * fill) {
    width = (subject.width / fill).round();
  }

  final canvas = img.Image(width: width, height: height, numChannels: 4);
  img.compositeImage(
    canvas,
    subject,
    dstX: ((width - subject.width) / 2).round(),
    dstY: ((height - subject.height) / 2).round(),
  );
  return canvas;
}
