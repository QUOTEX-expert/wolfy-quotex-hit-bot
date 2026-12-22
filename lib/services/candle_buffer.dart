import '../domain/market.dart';
import 'finnhub_service.dart';

class CandleBuffer {
  CandleBuffer(this.timeFrame);

  final TimeFrame timeFrame;
  final List<Candle> _candles = [];
  DateTime? _activeBucket;
  List<Candle> get candles => List.unmodifiable(_candles);

  void seed(Iterable<Candle> values) {
    _candles
      ..clear()
      ..addAll(values.toList()..sort((a, b) => a.time.compareTo(b.time)));
    if (_candles.length > 600) _candles.removeRange(0, _candles.length - 600);
    _activeBucket = _candles.isEmpty ? null : _bucket(_candles.last.time);
  }

  bool addTick(MarketTick tick) {
    final bucket = _bucket(tick.time);
    if (_activeBucket != null && bucket.isBefore(_activeBucket!)) return false;
    if (_activeBucket == null) {
      _activeBucket = bucket;
      _candles.add(Candle(time: bucket, open: tick.price, high: tick.price, low: tick.price, close: tick.price, volume: tick.volume));
      return false;
    }
    if (bucket.isAfter(_activeBucket!)) {
      _activeBucket = bucket;
      _candles.add(Candle(time: bucket, open: tick.price, high: tick.price, low: tick.price, close: tick.price, volume: tick.volume));
      if (_candles.length > 600) _candles.removeAt(0);
      return true;
    }
    final last = _candles.last;
    _candles[_candles.length - 1] = Candle(
      time: last.time,
      open: last.open,
      high: tick.price > last.high ? tick.price : last.high,
      low: tick.price < last.low ? tick.price : last.low,
      close: tick.price,
      volume: last.volume + tick.volume,
    );
    return false;
  }

  DateTime _bucket(DateTime time) {
    final width = timeFrame.duration.inMilliseconds;
    final start = time.millisecondsSinceEpoch ~/ width * width;
    return DateTime.fromMillisecondsSinceEpoch(start, isUtc: true);
  }
}
