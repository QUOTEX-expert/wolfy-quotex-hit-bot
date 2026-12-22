import 'package:flutter_test/flutter_test.dart';
import 'package:wolfy_quotex_hit_bot/domain/market.dart';
import 'package:wolfy_quotex_hit_bot/services/candle_buffer.dart';
import 'package:wolfy_quotex_hit_bot/services/finnhub_service.dart';

void main() {
  test('aggregates real ticks into a completed five-second candle', () {
    final buffer = CandleBuffer(TimeFrame.seconds5);
    final start = DateTime.utc(2025, 1, 1);

    expect(buffer.addTick(_tick(start, 1.1000)), isFalse);
    expect(buffer.addTick(_tick(start.add(const Duration(seconds: 2)), 1.1004)), isFalse);
    expect(buffer.addTick(_tick(start.add(const Duration(seconds: 5)), 1.1002)), isTrue);

    final completed = buffer.candles.first;
    expect(completed.open, 1.1000);
    expect(completed.high, 1.1004);
    expect(completed.low, 1.1000);
    expect(completed.close, 1.1004);
    expect(buffer.candles.last.open, 1.1002);
  });
}

MarketTick _tick(DateTime time, double price) => MarketTick(
      symbol: 'OANDA:EUR_USD',
      price: price,
      time: time,
      volume: 1,
    );
