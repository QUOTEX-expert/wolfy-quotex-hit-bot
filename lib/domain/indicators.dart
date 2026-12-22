import 'dart:math' as math;

import 'market.dart';

class IndicatorReport {
  const IndicatorReport({
    required this.ema9,
    required this.ema21,
    required this.ema50,
    required this.ema200,
    required this.rsi,
    required this.macd,
    required this.macdSignal,
    required this.bollingerUpper,
    required this.bollingerLower,
    required this.stochasticRsi,
    required this.adx,
    required this.cci,
    required this.atr,
    required this.support,
    required this.resistance,
    required this.pattern,
    required this.trend,
    required this.volatility,
  });

  final double ema9;
  final double ema21;
  final double ema50;
  final double ema200;
  final double rsi;
  final double macd;
  final double macdSignal;
  final double bollingerUpper;
  final double bollingerLower;
  final double stochasticRsi;
  final double adx;
  final double cci;
  final double atr;
  final double support;
  final double resistance;
  final String pattern;
  final String trend;
  final String volatility;
}

class TechnicalIndicators {
  static IndicatorReport? calculate(List<Candle> candles) {
    if (candles.length < 210) return null;
    final closes = candles.map((c) => c.close).toList(growable: false);
    final ema9 = _ema(closes, 9);
    final ema21 = _ema(closes, 21);
    final ema50 = _ema(closes, 50);
    final ema200 = _ema(closes, 200);
    final rsi = _rsi(candles, 14);
    final macdSeries = _macdSeries(closes);
    final macdLine = macdSeries.last;
    final macdSignal = _ema(macdSeries, 9);
    final recent = closes.sublist(closes.length - 20);
    final mean = recent.reduce((a, b) => a + b) / recent.length;
    final deviation = _standardDeviation(recent, mean);
    final rsiSeries = _rsiSeries(candles, 14);
    final rsiWindow = rsiSeries.length < 14 ? rsiSeries : rsiSeries.sublist(rsiSeries.length - 14);
    final rsiLow = rsiWindow.reduce((a, b) => a < b ? a : b);
    final rsiHigh = rsiWindow.reduce((a, b) => a > b ? a : b);
    final stochRsi = rsiHigh == rsiLow ? 50 : 100 * (rsiSeries.last - rsiLow) / (rsiHigh - rsiLow);
    final atr = _atr(candles, 14);
    final last = candles.last.close;
    final adx = _adx(candles, 14);
    final cci = _cci(candles, 20);
    final tail = candles.length > 50 ? candles.sublist(candles.length - 50) : candles;
    final support = tail.map((c) => c.low).reduce((a, b) => a < b ? a : b);
    final resistance = tail.map((c) => c.high).reduce((a, b) => a > b ? a : b);
    final slope = ema21 - _ema(closes.sublist(0, closes.length - 5), 21);
    final trend = adx < 18 || (ema9 - ema21).abs() < atr * 0.12
        ? 'Sideways'
        : ema9 > ema21 && ema21 > ema50 && last > ema200 && slope > 0
            ? 'Bullish'
            : ema9 < ema21 && ema21 < ema50 && last < ema200 && slope < 0
                ? 'Bearish'
                : 'Mixed';
    final volatility = atr / last > 0.0025
        ? 'High'
        : atr / last < 0.0004
            ? 'Low'
            : 'Normal';

    return IndicatorReport(
      ema9: ema9,
      ema21: ema21,
      ema50: ema50,
      ema200: ema200,
      rsi: rsi,
      macd: macdLine,
      macdSignal: macdSignal,
      bollingerUpper: mean + 2 * deviation,
      bollingerLower: mean - 2 * deviation,
      stochasticRsi: stochRsi.clamp(0, 100).toDouble(),
      adx: adx,
      cci: cci,
      atr: atr,
      support: support,
      resistance: resistance,
      pattern: _pattern(candles),
      trend: trend,
      volatility: volatility,
    );
  }

  static double _ema(List<double> values, int period) {
    if (values.isEmpty) return 0;
    final alpha = 2 / (period + 1);
    var result = values.first;
    for (final value in values.skip(1)) {
      result = value * alpha + result * (1 - alpha);
    }
    return result;
  }

  static List<double> _macdSeries(List<double> values) {
    final shortAlpha = 2 / 13;
    final longAlpha = 2 / 27;
    var shortEma = values.first;
    var longEma = values.first;
    final result = <double>[];
    for (final value in values) {
      shortEma = value * shortAlpha + shortEma * (1 - shortAlpha);
      longEma = value * longAlpha + longEma * (1 - longAlpha);
      result.add(shortEma - longEma);
    }
    return result;
  }

  static double _rsi(List<Candle> candles, int period) => _rsiSeries(candles, period).last;

  static List<double> _rsiSeries(List<Candle> candles, int period) {
    var gain = 0.0;
    var loss = 0.0;
    for (var i = 1; i <= period; i++) {
      final change = candles[i].close - candles[i - 1].close;
      if (change > 0) {
        gain += change;
      } else {
        loss -= change;
      }
    }
    gain /= period;
    loss /= period;
    final result = <double>[];
    double value() => loss == 0 ? 100 : 100 - 100 / (1 + gain / loss);
    result.add(value());
    for (var i = period + 1; i < candles.length; i++) {
      final change = candles[i].close - candles[i - 1].close;
      gain = (gain * (period - 1) + (change > 0 ? change : 0)) / period;
      loss = (loss * (period - 1) + (change < 0 ? -change : 0)) / period;
      result.add(value());
    }
    return result;
  }

  static double _atr(List<Candle> candles, int period) {
    final values = <double>[];
    for (var i = candles.length - period; i < candles.length; i++) {
      final current = candles[i];
      final previous = candles[i - 1].close;
      values.add([
        current.high - current.low,
        (current.high - previous).abs(),
        (current.low - previous).abs(),
      ].reduce((a, b) => a > b ? a : b));
    }
    return values.reduce((a, b) => a + b) / values.length;
  }

  static double _adx(List<Candle> candles, int period) {
    final dxValues = <double>[];
    final firstEnd = candles.length - period;
    for (var end = firstEnd; end < candles.length; end++) {
      var plus = 0.0;
      var minus = 0.0;
      var tr = 0.0;
      for (var i = end - period + 1; i <= end; i++) {
        final current = candles[i];
        final previous = candles[i - 1];
        final up = current.high - previous.high;
        final down = previous.low - current.low;
        if (up > down && up > 0) plus += up;
        if (down > up && down > 0) minus += down;
        tr += [
          current.high - current.low,
          (current.high - previous.close).abs(),
          (current.low - previous.close).abs(),
        ].reduce((a, b) => a > b ? a : b);
      }
      if (tr == 0) {
        dxValues.add(0);
        continue;
      }
      final plusDi = 100 * plus / tr;
      final minusDi = 100 * minus / tr;
      dxValues.add(plusDi + minusDi == 0 ? 0 : 100 * (plusDi - minusDi).abs() / (plusDi + minusDi));
    }
    return dxValues.reduce((a, b) => a + b) / dxValues.length;
  }

  static double _cci(List<Candle> candles, int period) {
    final tail = candles.sublist(candles.length - period);
    final typical = tail.map((c) => (c.high + c.low + c.close) / 3).toList();
    final mean = typical.reduce((a, b) => a + b) / period;
    final deviation = typical.map((v) => (v - mean).abs()).reduce((a, b) => a + b) / period;
    return deviation == 0 ? 0 : (typical.last - mean) / (0.015 * deviation);
  }

  static double _standardDeviation(List<double> values, double mean) {
    final variance = values.map((v) => (v - mean) * (v - mean)).reduce((a, b) => a + b) / values.length;
    return math.sqrt(variance);
  }

  static String _pattern(List<Candle> candles) {
    final previous = candles[candles.length - 2];
    final current = candles.last;
    final previousDown = previous.close < previous.open;
    final previousUp = previous.close > previous.open;
    final currentUp = current.close > current.open;
    final currentDown = current.close < current.open;
    if (previousDown && currentUp && current.open <= previous.close && current.close >= previous.open) {
      return 'Bullish engulfing';
    }
    if (previousUp && currentDown && current.open >= previous.close && current.close <= previous.open) {
      return 'Bearish engulfing';
    }
    final body = (current.close - current.open).abs();
    final lowerWick = (current.open < current.close ? current.open : current.close) - current.low;
    final upperWick = current.high - (current.open > current.close ? current.open : current.close);
    if (body > 0 && lowerWick > body * 2 && upperWick < body) return 'Bullish rejection';
    if (body > 0 && upperWick > body * 2 && lowerWick < body) return 'Bearish rejection';
    return 'No clear pattern';
  }
}
