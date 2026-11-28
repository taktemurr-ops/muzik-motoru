import 'package:flutter_test/flutter_test.dart';
import 'package:muzik_motoru/src/rhythm.dart';

/// QA (28.11): ritim pencereleri piyasadaki örneklerle uyumlu (osu! OD5:
/// ±50/±100/±150 ms; DDR Great ±92, Good ±142) ve tutarlı.
void main() {
  test('pencereler sıralı, kolay bölüm daha geniş, alıştırma en geniş', () {
    final hard = JudgeWindow.forLevel(10);
    final easy = JudgeWindow.forLevel(1);
    final prac = JudgeWindow.forLevel(10, practice: true);
    for (final w in [hard, easy, prac]) {
      expect(w.perfect < w.great && w.great < w.good, isTrue);
      expect(earlyMissMs(w), greaterThan(w.good));
    }
    expect(hard.perfect, inInclusiveRange(30, 60));
    expect(hard.good, inInclusiveRange(120, 180));
    expect(easy.good, greaterThan(hard.good));
    expect(prac.good, greaterThan(easy.good));
  });

  test('değerlendirme ve isabet sayacı', () {
    final w = JudgeWindow.forLevel(10);
    expect(w.judge(0), Judge.perfect);
    expect(w.judge(-w.perfect), Judge.perfect);
    expect(w.judge(w.great - 1), Judge.great);
    expect(w.judge(-(w.good - 1)), Judge.good);
    expect(w.judge(w.good + 1), Judge.miss);
    final t = Tally()
      ..add(Judge.perfect)
      ..add(Judge.great)
      ..add(Judge.good)
      ..add(Judge.miss);
    expect(t.total, 4);
    expect(t.hits, 3);
    expect(t.accuracy, closeTo((1 + 0.85 + 0.6) / 4, 1e-9));
    expect(t.combo, 0);
    expect(t.best, 3);
    // Yalnız "iyi" vuruşlarla (boş basma) %70 eşiği geçilmez.
    final g = Tally();
    for (var i = 0; i < 20; i++) {
      g.add(Judge.good);
    }
    expect(g.accuracy, lessThan(0.7));
  });
}
