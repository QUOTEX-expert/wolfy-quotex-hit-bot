import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:wolfy_quotex_hit_bot/domain/indicators.dart';
import 'package:wolfy_quotex_hit_bot/domain/market.dart';
import 'package:wolfy_quotex_hit_bot/domain/signals.dart';

void main() {
  group('TechnicalIndicators', () {
    test('requires enough candles to calculate the 200-period trend', () {
      expect(TechnicalIndicators.calculate(_candles(209)), isNull);
      expect(TechnicalIndicators.calculate(_candles(210)), isNotNull);
    });

    test('returns bounded RSI values and ordered Bollinger bands', () {
      final report = TechnicalIndicators.calculate(_candles(260))!;
      expect(report.rsi, inInclusiveRange(0, 100));
      expect(report.stochasticRsi, inInclusiveRange(0, 100));
      expect(report.bollingerLower, lessThan(report.bollingerUpper));
      expect(report.atr, greaterThan(0));
      expect(report.adx, inInclusiveRange(0, 100));
    });
  });

  group('SignalEngine', () {
    test('does not report a backtest result without enough provider candles', () {
      final result = SignalEngine().backtest(_candles(211));
      expect(result.totalSignals, 0);
      expect(result.winRate, isNull);
    });
  });
}

List<Candle> _candles(int count) => List.generate(count, (index) {
      final close = 1.1 + index * 0.00001 + sin(index / 4) * 0.001;
      return Candle(
        time: DateTime.utc(2025, 1, 1).add(Duration(minutes: index)),
        open: close - sin(index) * 0.00015,
        high: close + 0.0003,
        low: close - 0.0003,
        close: close,
        volume: 100,
      );
    });
