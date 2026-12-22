import 'package:flutter_test/flutter_test.dart';
import 'package:wolfy_quotex_hit_bot/services/quotex_screen_reader.dart';

void main() {
  test('maps local OCR readouts without inventing a trading signal', () {
    final capturedAt = DateTime.utc(2026, 1, 1);
    final readout = ScreenReadout.fromMap({
      'visibleText': 'EUR/USD OTC\n1.08452',
      'priceCandidates': ['1.08452'],
      'chartContextFound': true,
      'capturedAt': capturedAt.millisecondsSinceEpoch,
    });

    expect(readout.visibleText, contains('EUR/USD'));
    expect(readout.priceCandidates, ['1.08452']);
    expect(readout.chartContextFound, isTrue);
    expect(readout.capturedAt, capturedAt);
  });

  test('uses safe defaults for incomplete screen data', () {
    final readout = ScreenReadout.fromMap({'capturedAt': 0});

    expect(readout.visibleText, isEmpty);
    expect(readout.priceCandidates, isEmpty);
    expect(readout.chartContextFound, isFalse);
    expect(readout.capturedAt.millisecondsSinceEpoch, 0);
  });
}
