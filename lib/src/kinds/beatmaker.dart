import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:studio_core/app/services/audio.dart';
import 'package:studio_core/core/rng.dart';
import 'package:studio_core/core/strings.dart';

import '../core.dart';
import '../studio_chrome.dart';
import '../texts.dart';
import 'beatmaker_texts.dart';

// ---------------------------------------------------------------- Beat Yapıcı

/// Izgara izleri: ses örneği ve metin anahtarı (muzik-motoru davul pedleri).
const List<(String, String)> kBeatTracks = [
  ('dr_kick', 'kick'),
  ('dr_snare', 'snare'),
  ('dr_hat', 'hihat'),
  ('dr_open', 'openHat'),
  ('dr_clap', 'clap'),
  ('dr_tom1', 'tomHigh'),
  ('dr_tom2', 'tomLow'),
  ('dr_rim', 'rim'),
];

const int kBeatSteps = 16;

String bk(String lang, String key, [Map<String, Object> a = const {}]) {
  var s = Strings.pick(kBeatTexts[key]!, lang);
  a.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
  return s;
}

/// Bir kalıp: iz başına 16 adımlık bit maskesi.
class BeatPattern {
  final List<int> rows;
  final int bpm;
  final bool swing;
  const BeatPattern(this.rows, this.bpm, {this.swing = false});

  bool on(int t, int s) => (rows[t] >> s) & 1 == 1;
  int get hits => rows.fold(0, (a, r) => a + _pop(r));

  BeatPattern toggle(int t, int s) {
    final r = List.of(rows);
    r[t] ^= 1 << s;
    return BeatPattern(r, bpm, swing: swing);
  }

  BeatPattern withBpm(int b) => BeatPattern(rows, b, swing: swing);
  BeatPattern withSwing(bool v) => BeatPattern(rows, bpm, swing: v);

  /// Paylaşım kodu: "BY1-<bpm>-<s|d>-<iz başına 4 onaltılık>"; ağ yok, panoyla.
  String get code =>
      'BY1-$bpm-${swing ? 's' : 'd'}-${[for (final r in rows) r.toRadixString(16).padLeft(4, '0')].join()}';

  static BeatPattern? parse(String raw) {
    final c = raw.trim();
    final p = c.split('-');
    if (p.length != 4 || p[0] != 'BY1') return null;
    final bpm = int.tryParse(p[1]);
    if (bpm == null || bpm < 60 || bpm > 180) return null;
    if (p[2] != 's' && p[2] != 'd') return null;
    if (p[3].length != kBeatTracks.length * 4) return null;
    final rows = <int>[];
    for (var i = 0; i < kBeatTracks.length; i++) {
      final v = int.tryParse(p[3].substring(i * 4, i * 4 + 4), radix: 16);
      if (v == null) return null;
      rows.add(v);
    }
    return BeatPattern(rows, bpm, swing: p[2] == 's');
  }

  static BeatPattern empty([int bpm = 100]) => BeatPattern(List.filled(kBeatTracks.length, 0), bpm);
}

int _pop(int v) {
  var c = 0;
  while (v != 0) {
    c += v & 1;
    v >>= 1;
  }
  return c;
}

int _mask(Iterable<int> steps) => steps.fold(0, (a, s) => a | (1 << s));

/// Prosedürel kalıp üretimi: tür iskeleti + tohumlu süslemeler. Telifli
/// hiçbir kayıt/ezgi kullanılmaz; kalıplar yalnız adım dizileridir.
BeatPattern beatGenerate(SeededRandom r, int d) {
  // Tür iskeletleri (kick, snare, hat...).
  final genre = r.nextInt(5);
  final rows = List<int>.filled(kBeatTracks.length, 0);
  switch (genre) {
    case 0: // dörtlük (house)
      rows[0] = _mask([0, 4, 8, 12]);
      rows[3] = _mask([2, 6, 10, 14]);
      rows[4] = _mask([4, 12]);
    case 1: // geri vuruşlu (pop/rock)
      rows[0] = _mask([0, 6, 8]);
      rows[1] = _mask([4, 12]);
      rows[2] = _mask([0, 2, 4, 6, 8, 10, 12, 14]);
    case 2: // yarım tempo (hip-hop)
      rows[0] = _mask([0, 3, 10]);
      rows[1] = _mask([8]);
      rows[2] = _mask([0, 2, 4, 6, 8, 10, 12, 14]);
    case 3: // düyek esintisi (8/8 içinde)
      rows[6] = _mask([0, 10]);
      rows[5] = _mask([4, 6, 12]);
      rows[7] = _mask([2, 8, 14]);
    default: // kırık ritim
      rows[0] = _mask([0, 7, 10]);
      rows[1] = _mask([4, 12]);
      rows[2] = _mask([0, 2, 5, 8, 10, 13]);
  }
  // Zorluk: süs vuruşları ve iz sayısı.
  final extra = d ~/ 2;
  for (var k = 0; k < extra; k++) {
    final t = r.nextInt(d >= 6 ? kBeatTracks.length : 5);
    rows[t] |= 1 << r.nextInt(kBeatSteps);
  }
  if (d <= 2) {
    // İlk bölümler: en çok iki iz.
    var kept = 0;
    for (var t = 0; t < rows.length; t++) {
      if (rows[t] != 0 && kept++ >= 2) rows[t] = 0;
    }
  }
  final bpm = 84 + r.nextInt(5) * 8 + d * 2;
  return BeatPattern(rows, bpm, swing: d >= 7 && r.nextInt(3) == 0);
}

/// Bölüm: dinlenen hedef kalıp ızgarada kurulur.
class BeatTarget extends MPuzzle {
  final BeatPattern target;

  /// Başlangıçta açık verilen adımlar (ilk bölümlerde yardım).
  final BeatPattern given;
  const BeatTarget(this.target, this.given);

  @override
  Set<String> get samples => {for (final t in kBeatTracks) t.$1};
}

class BeatMakerKind extends MuzikKind {
  @override
  String get id => 'beat-yapici';
  const BeatMakerKind();

  @override
  MPuzzle? make(int d, SeededRandom r, {bool short = false}) {
    final t = beatGenerate(r, d);
    if (t.hits < 3) return null;
    // Yardım: kolay bölümlerde vuruşların bir kısmı açık.
    final keep = d <= 3 ? 0.5 : (d <= 6 ? 0.25 : 0.0);
    final g = List<int>.filled(kBeatTracks.length, 0);
    for (var i = 0; i < kBeatTracks.length; i++) {
      for (var s = 0; s < kBeatSteps; s++) {
        if (t.on(i, s) && r.nextDouble() < keep) g[i] |= 1 << s;
      }
    }
    return BeatTarget(t, BeatPattern(g, t.bpm, swing: t.swing));
  }

  @override
  bool check(MPuzzle p) => p is BeatTarget && p.target.hits >= 3 && p.target.hits <= 60;

  @override
  Widget build(MuzikPlay play) => BeatMakerView(play: play);
}

/// Eşleşme oranı: doğru vuruş / (hedef ∪ çalınan).
double beatMatch(BeatPattern a, BeatPattern b) {
  var inter = 0, uni = 0;
  for (var t = 0; t < kBeatTracks.length; t++) {
    inter += _pop(a.rows[t] & b.rows[t]);
    uni += _pop(a.rows[t] | b.rows[t]);
  }
  return uni == 0 ? 1 : inter / uni;
}

class BeatMakerView extends StatefulWidget {
  final MuzikPlay play;
  const BeatMakerView({super.key, required this.play});

  /// Testlerde zamanlayıcıyı kapatmak için (adımlar elle ilerletilir).
  static bool autoplay = true;

  @override
  State<BeatMakerView> createState() => _BeatMakerViewState();
}

class _BeatMakerViewState extends State<BeatMakerView> {
  late final BeatTarget lv = widget.play.puzzle as BeatTarget;
  late BeatPattern mine = lv.given;
  bool free = false;
  BeatPattern studio = BeatPattern.empty();

  /// null: durgun; 'target' hedefi, 'mine' kendi ızgarasını çalıyor.
  String? playing;
  int step = -1;
  Timer? _timer;
  int listens = 0;
  int checks = 0;
  String note = '';
  final _clock = Stopwatch()..start();

  String get lang => widget.play.lang;
  BeatPattern get grid => free ? studio : mine;

  @override
  void initState() {
    super.initState();
    unawaited(widget.play.voice.preload([for (final t in kBeatTracks) t.$1]));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    setState(() {
      playing = null;
      step = -1;
    });
  }

  /// Bir adımın sesleri.
  void tick(BeatPattern p) {
    step = (step + 1) % kBeatSteps;
    for (var t = 0; t < kBeatTracks.length; t++) {
      if (p.on(t, step)) widget.play.sample(kBeatTracks[t].$1, volume: t == 2 ? 0.6 : 1.0);
    }
  }

  void _play(String what) {
    if (playing == what) return _stop();
    _timer?.cancel();
    final p = what == 'target' ? lv.target : grid;
    if (what == 'target') listens++;
    setState(() {
      playing = what;
      step = -1;
    });
    if (!BeatMakerView.autoplay) return;
    final base = 60000 / p.bpm / 4; // on altılık süresi
    var loops = 0;
    void next() {
      if (!mounted || playing != what) return;
      final cur = what == 'target' ? lv.target : grid;
      setState(() => tick(cur));
      if (step == kBeatSteps - 1) loops++;
      if (what == 'target' && loops >= 2) {
        _stop();
        return;
      }
      final swingMs = cur.swing ? (step.isEven ? base * 0.16 : -base * 0.16) : 0.0;
      _timer = Timer(Duration(milliseconds: (base + swingMs).round()), next);
    }

    next();
  }

  void _toggle(int t, int s) {
    HapticFeedback.selectionClick();
    if (!free && lv.given.on(t, s)) return; // verilen adımlar sabit
    setState(() {
      if (free) {
        studio = studio.toggle(t, s);
      } else {
        mine = mine.toggle(t, s);
        note = '';
      }
    });
    if (!grid.on(t, s)) return;
    widget.play.sample(kBeatTracks[t].$1, volume: 0.8);
  }

  void _check() {
    checks++;
    final m = beatMatch(lv.target, mine);
    if (m >= 0.999) {
      _stop();
      widget.play.sfx(Sfx.win);
      final stars = checks <= 1 && listens <= 3 ? 3 : (checks <= 3 ? 2 : 1);
      widget.play.win(score: 1000 - checks * 80 - listens * 20, stars: stars, seconds: _clock.elapsed.inSeconds, extra: const {'beats_built': 1});
      return;
    }
    widget.play.sfx(Sfx.error);
    setState(() => note = bk(lang, 'bk_match', {'n': (m * 100).round()}));
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: grid.code));
    if (!mounted) return;
    setState(() => note = bk(lang, 'bk_copied'));
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData('text/plain');
    final p = BeatPattern.parse(d?.text ?? '');
    if (!mounted) return;
    setState(() {
      if (p == null) {
        note = bk(lang, 'bk_bad');
      } else {
        studio = p;
        note = '';
      }
    });
  }

  void _generate() {
    final r = SeededRandom(DateTime.now().microsecondsSinceEpoch & 0x7fffffff);
    setState(() => studio = beatGenerate(r, 4 + r.nextInt(6)));
  }

  @override
  Widget build(BuildContext context) {
    final g = grid;
    return Column(children: [
      MBar(
        play: widget.play,
        // Sol alan kısa kalır (araç düğmeleriyle aynı satırda); uzun metin
        // ölçeklenen durum alanında.
        left: '♩${g.bpm}',
        status: free ? bk(lang, 'bk_free') : bk(lang, 'bk_goal'),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
        child: Wrap(spacing: 8, runSpacing: 6, alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, icon: const Icon(Icons.flag), label: Text(bk(lang, 'bk_level'))),
              ButtonSegment(value: true, icon: const Icon(Icons.tune), label: Text(bk(lang, 'bk_free'))),
            ],
            selected: {free},
            onSelectionChanged: (v) {
              _stop();
              setState(() {
                free = v.first;
                note = '';
              });
            },
          ),
          if (!free)
            FilledButton.icon(
              key: const ValueKey('listen'),
              style: FilledButton.styleFrom(backgroundColor: MColors.accent),
              onPressed: () => _play('target'),
              icon: Icon(playing == 'target' ? Icons.stop : Icons.hearing),
              label: Text(bk(lang, 'bk_listen')),
            ),
          FilledButton.icon(
            key: const ValueKey('play'),
            onPressed: () => _play('mine'),
            icon: Icon(playing == 'mine' ? Icons.stop : Icons.play_arrow),
            label: Text(playing == 'mine' ? mt(lang, 'stop') : mt(lang, 'start')),
          ),
        ]),
      ),
      Expanded(
        child: LayoutBuilder(builder: (context, box) {
          const label = 86.0;
          final cw = math.max(14.0, math.min(44.0, (box.maxWidth - label - 20) / kBeatSteps));
          final ch = math.max(26.0, math.min(52.0, (box.maxHeight - 20) / kBeatTracks.length));
          return SingleChildScrollView(
            child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Directionality(
              // Zaman soldan sağa akar (RTL dillerde de).
              textDirection: TextDirection.ltr,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(children: [
                  for (var t = 0; t < kBeatTracks.length; t++)
                    Row(children: [
                      SizedBox(
                        width: label,
                        height: ch,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(mt(lang, kBeatTracks[t].$2),
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
                        ),
                      ),
                      for (var s = 0; s < kBeatSteps; s++)
                        GestureDetector(
                          key: ValueKey('c$t-$s'),
                          onTap: () => _toggle(t, s),
                          child: Container(
                            width: cw,
                            height: ch,
                            padding: EdgeInsets.only(left: s % 4 == 0 && s > 0 ? 4 : 1.5, right: 1.5, top: 2, bottom: 2),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: g.on(t, s)
                                    ? (!free && lv.given.on(t, s) ? MColors.lanes[t % MColors.lanes.length].withValues(alpha: 0.65) : MColors.lanes[t % MColors.lanes.length])
                                    : (s ~/ 4).isEven
                                        ? const Color(0xFF2C3650)
                                        : const Color(0xFF354262),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: s == step ? Colors.white : Colors.transparent, width: 2),
                              ),
                              child: !free && lv.given.on(t, s) ? const Icon(Icons.lock, size: 12, color: Colors.white70) : null,
                            ),
                          ),
                        ),
                    ]),
                ]),
              ),
            ),
          ));
        }),
      ),
      if (note.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(note, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
        ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
          child: Wrap(spacing: 8, runSpacing: 6, alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SizedBox(
              width: 190,
              child: Row(children: [
                const Icon(Icons.speed, color: Colors.white, size: 18),
                Expanded(
                  child: Slider(
                    min: 60,
                    max: 180,
                    divisions: 30,
                    value: g.bpm.toDouble(),
                    onChanged: free ? (v) => setState(() => studio = studio.withBpm(v.round())) : null,
                  ),
                ),
              ]),
            ),
            if (free) ...[
              FilterChip(
                label: Text(bk(lang, 'bk_swing')),
                selected: studio.swing,
                onSelected: (v) => setState(() => studio = studio.withSwing(v)),
              ),
              IconButton(tooltip: bk(lang, 'bk_new'), onPressed: _generate, icon: const Icon(Icons.casino, color: Colors.white)),
              IconButton(tooltip: bk(lang, 'bk_copy'), onPressed: _copy, icon: const Icon(Icons.ios_share, color: Colors.white)),
              IconButton(tooltip: bk(lang, 'bk_paste'), onPressed: _paste, icon: const Icon(Icons.content_paste, color: Colors.white)),
              IconButton(
                tooltip: bk(lang, 'bk_clear'),
                onPressed: () => setState(() => studio = BeatPattern.empty(studio.bpm)),
                icon: const Icon(Icons.delete_sweep, color: Colors.white),
              ),
            ] else
              StudioButton.hot(key: const ValueKey('check'), label: bk(lang, 'bk_check'), icon: Icons.check, onPressed: _check),
          ]),
        ),
      ),
    ]);
  }
}
