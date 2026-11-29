import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzik_motoru/muzik_motoru.dart';
import 'package:muzik_motoru/src/kinds/beatmaker.dart';
import 'package:muzik_motoru/src/kinds/beatmaker_texts.dart';
import 'package:studio_core/app/game_api.dart';
import 'package:studio_core/core/game_rules.dart';
import 'package:studio_core/core/level_plan.dart';
import 'package:studio_core/core/rng.dart';

PlayContext _ctx(GeneratedLevel gl, String lang, List<RoundResult> out) => PlayContext(
      spec: gl.spec,
      generated: gl,
      resume: const {},
      pieceColors: const [Color(0xFF3E6FB0), Color(0xFFC8553D)],
      background: const [Color(0xFF203040), Color(0xFF304050)],
      colorBlind: false,
      reducedMotion: false,
      leftHanded: false,
      lang: lang,
      t: (k, [p = const {}]) => k,
      finish: out.add,
      saveResume: (_) {},
      requestHint: () async => true,
      requestBooster: () async => true,
      requestContinue: () async => false,
      sfx: (_) {},
    );

void main() {
  setUp(() => BeatMakerView.autoplay = false);

  test('metinler 33 dilde', () {
    for (final e in kBeatTexts.entries) {
      expect(e.value.length, 33, reason: e.key);
    }
    expect(kBeatTexts['bk_match']!.every((s) => s.contains('{n}')), isTrue);
  });

  test('kalıp kodu gidiş-dönüş; bozuk kod reddedilir', () {
    final r = SeededRandom(9);
    for (var d = 1; d <= 10; d++) {
      final p = beatGenerate(r, d);
      final back = BeatPattern.parse(p.code)!;
      expect(back.code, p.code);
      expect(back.rows, p.rows);
      expect(beatMatch(p, back), 1.0);
    }
    expect(BeatPattern.parse('BY1-999-d-0000'), isNull);
    expect(BeatPattern.parse('merhaba'), isNull);
    expect(BeatPattern.parse('BY1-100-x-${'0' * 32}'), isNull);
  });

  test('bölümler üretilir; ilk bölümler az izli, yardımlı', () {
    final rules = muzikRulesFor('oyun-beat-yapici', 'beat-yapici');
    final planner = LevelPlanner(gameId: rules.gameId, optionalMechanics: const []);
    for (final n in const [1, 2, 3, 5, 10, 500, 50000]) {
      final gl = rules.build(planner.spec(n));
      expect(gl.validation.ok, isTrue, reason: '$n');
      final t = gl.puzzle.puzzle as BeatTarget;
      if (n <= 2) expect(t.target.rows.where((x) => x != 0).length, lessThanOrEqualTo(2));
      // Verilen adımlar hedefin alt kümesi.
      for (var i = 0; i < kBeatTracks.length; i++) {
        expect(t.given.rows[i] & ~t.target.rows[i], 0);
      }
    }
  });

  for (final lang in const ['tr', 'ar', 'ja']) {
    for (final size in const [Size(393, 852), Size(1280, 800)]) {
      testWidgets('ızgara ($lang ${size.width.toInt()}): hedef kurulur, kontrol edilir, kazanılır', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final rules = muzikRulesFor('oyun-beat-yapici', 'beat-yapici');
        final gl = rules.build(LevelPlanner(gameId: rules.gameId, optionalMechanics: const []).spec(5));
        final t = gl.puzzle.puzzle as BeatTarget;
        final out = <RoundResult>[];
        await tester.pumpWidget(MaterialApp(
          home: Directionality(
            textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
            child: Scaffold(body: MuzikStage(ctx: _ctx(gl, lang, out), rules: rules)),
          ),
        ));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('listen')));
        await tester.pump();
        // Yanlış bir hücre + kontrol: eşleşme iletisi.
        var wrong = (-1, -1);
        for (var i = 0; i < kBeatTracks.length && wrong.$1 < 0; i++) {
          for (var s = 0; s < kBeatSteps; s++) {
            if (!t.target.on(i, s)) {
              wrong = (i, s);
              break;
            }
          }
        }
        await tester.ensureVisible(find.byKey(ValueKey('c${wrong.$1}-${wrong.$2}')));
        await tester.tap(find.byKey(ValueKey('c${wrong.$1}-${wrong.$2}')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('check')));
        await tester.pump();
        expect(out, isEmpty);
        await tester.tap(find.byKey(ValueKey('c${wrong.$1}-${wrong.$2}')));
        for (var i = 0; i < kBeatTracks.length; i++) {
          for (var s = 0; s < kBeatSteps; s++) {
            if (t.target.on(i, s) && !t.given.on(i, s)) {
              final f = find.byKey(ValueKey('c$i-$s'));
              await tester.ensureVisible(f);
              await tester.tap(f);
            }
          }
        }
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('check')));
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        expect(out.single.won, isTrue);
      });
    }
  }

  testWidgets('serbest stüdyo: üret, kopyala, yapıştır, bozuk kod uyarısı', (tester) async {
    String? clip;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clip = (call.arguments as Map)['text'] as String?;
      if (call.method == 'Clipboard.getData') return {'text': clip};
      return null;
    });
    final rules = muzikRulesFor('oyun-beat-yapici', 'beat-yapici');
    final gl = rules.build(LevelPlanner(gameId: rules.gameId, optionalMechanics: const []).spec(3));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MuzikStage(ctx: _ctx(gl, 'tr', []), rules: rules))));
    await tester.pump();
    await tester.tap(find.text(kBeatTexts['bk_free']!.first));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.casino));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.ios_share));
    await tester.pump();
    expect(clip, startsWith('BY1-'));
    final code = clip!;
    await tester.tap(find.byIcon(Icons.delete_sweep));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.content_paste));
    await tester.pump();
    expect(find.text(kBeatTexts['bk_bad']!.first), findsNothing);
    clip = 'yanlış';
    await tester.tap(find.byIcon(Icons.content_paste));
    await tester.pump();
    expect(find.text(kBeatTexts['bk_bad']!.first), findsOneWidget);
    // Rastgele ritimde tempo iki ya da üç basamaklı olabilir.
    expect(code, matches(RegExp(r'^BY1-\d{2,3}-[sd]-[0-9a-f]{32}$')));
  });
}
