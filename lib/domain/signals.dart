import 'market.dart';
import 'indicators.dart';

class TradeSetup {
  const TradeSetup({
    required this.direction,
    required this.confirmations,
    required this.trend,
    required this.risk,
  });

  final MarketSignal direction;
  final List<String> confirmations;
  final String trend;
  final RiskLevel risk;

  String get calibrationProfile => '${direction.name}:${confirmations.join('|')}';
}

class CalibrationBin {
  CalibrationBin(this.wins, this.losses);

  int wins;
  int losses;

  int get samples => wins + losses;
  double get hitRate => samples == 0 ? 0 : wins / samples;
}

class BacktestSummary {
  const BacktestSummary({
    required this.totalSignals,
    required this.wins,
    required this.losses,
    required this.byProfile,
  });

  final int totalSignals;
  final int wins;
  final int losses;
  final Map<String, CalibrationBin> byProfile;

  double? get winRate => totalSignals == 0 ? null : wins / totalSignals;
}

class SignalAnalysis {
  const SignalAnalysis({
    required this.signal,
    required this.indicators,
    required this.setup,
    required this.rejectionReason,
  });

  final Signal signal;
  final IndicatorReport? indicators;
  final TradeSetup? setup;
  final String? rejectionReason;
}

class SignalEngine {
  static const minCalibrationSamples = 10;
  static const minCalibratedWinRate = 0.55;

  TradeSetup? findSetup(List<Candle> candles) {
    final report = TechnicalIndicators.calculate(candles);
    if (report == null) return null;
    if (report.trend == 'Sideways') return null;
    if (report.adx < 20) return null;
    if (report.volatility == 'High') return null;
    if (_hasFalseBreakout(candles)) return null;

    final last = candles.last;
    final previous = candles[candles.length - 2];
    final close = last.close;
    final nearResistance = report.resistance - close < report.atr * 0.25;
    final nearSupport = close - report.support < report.atr * 0.25;
    final confirmations = <String>[];

    bool directionConfirmed(bool bullish, bool bearish) => bullish || bearish;
    final bullish = report.trend == 'Bullish';
    final bearish = report.trend == 'Bearish';
    if (directionConfirmed(bullish, bearish)) confirmations.add('EMA trend alignment');
    if ((bullish && report.macd > report.macdSignal) || (bearish && report.macd < report.macdSignal)) {
      confirmations.add('MACD momentum');
    }
    if ((bullish && report.rsi >= 50 && report.rsi < 70) || (bearish && report.rsi <= 50 && report.rsi > 30)) {
      confirmations.add('RSI momentum');
    }
    if ((bullish && report.stochasticRsi < 85) || (bearish && report.stochasticRsi > 15)) {
      confirmations.add('Stochastic RSI');
    }
    if ((bullish && report.cci > 0) || (bearish && report.cci < 0)) confirmations.add('CCI direction');
    if ((bullish && close > (report.bollingerUpper + report.bollingerLower) / 2) ||
        (bearish && close < (report.bollingerUpper + report.bollingerLower) / 2)) {
      confirmations.add('Bollinger position');
    }
    if ((bullish && (last.close > last.open || report.pattern == 'Bullish rejection' || report.pattern == 'Bullish engulfing')) ||
        (bearish && (last.close < last.open || report.pattern == 'Bearish rejection' || report.pattern == 'Bearish engulfing'))) {
      confirmations.add(report.pattern == 'No clear pattern' ? 'Price action' : report.pattern);
    }
    if (confirmations.length < 5) return null;
    if ((bullish && nearResistance) || (bearish && nearSupport)) return null;
    if (last.close == previous.close) return null;

    return TradeSetup(
      direction: bullish ? MarketSignal.buy : MarketSignal.sell,
      confirmations: confirmations,
      trend: report.trend,
      risk: report.adx >= 35 && report.volatility == 'Normal' ? RiskLevel.low : RiskLevel.moderate,
    );
  }

  SignalAnalysis analyze({
    required Asset asset,
    required TimeFrame timeFrame,
    required List<Candle> candles,
    required Map<String, CalibrationBin> calibration,
    DateTime? now,
  }) {
    final generatedAt = now ?? DateTime.now().toUtc();
    final report = TechnicalIndicators.calculate(candles);
    final setup = findSetup(candles);
    final bin = setup == null ? null : calibration[setup.calibrationProfile];
    final calibrated = bin != null && bin.samples >= minCalibrationSamples;
    final calibratedRate = bin?.hitRate;
    final canTrade = setup != null &&
        calibrated &&
        calibratedRate != null &&
        calibratedRate >= minCalibratedWinRate;
    final reason = setup == null
        ? _rejectionReason(candles, report)
        : !calibrated
            ? 'Calibration pending: ${bin?.samples ?? 0}/$minCalibrationSamples resolved outcomes for this confirmation profile.'
            : (calibratedRate ?? 0) < minCalibratedWinRate
                ? 'Backtest calibration below the 55% research threshold.'
                : 'Multi-indicator setup; calibration uses ${bin?.samples ?? 0} backtest/forward outcomes.';
    final direction = canTrade && setup != null ? setup.direction : MarketSignal.wait;
    final formatted = Signal(
      asset: asset.symbol,
      timeFrame: timeFrame.label,
      direction: direction,
      entryTiming: canTrade ? EntryTiming.nextCandle : EntryTiming.none,
      entryPrice: canTrade ? candles.last.close : null,
      expiry: timeFrame.duration,
      confidence: canTrade ? calibratedRate! * 100 : null,
      trend: report?.trend ?? 'Insufficient data',
      confirmations: setup?.confirmations ?? const [],
      risk: canTrade && setup != null ? setup.risk : RiskLevel.unavailable,
      generatedAt: generatedAt,
      reason: reason,
      calibrationSamples: calibrated ? bin!.samples : 0,
    );
    return SignalAnalysis(signal: formatted, indicators: report, setup: setup, rejectionReason: canTrade ? null : reason);
  }

  BacktestSummary backtest(List<Candle> candles, {int expiryBars = 1}) {
    final bins = <String, CalibrationBin>{};
    var wins = 0;
    var losses = 0;
    if (candles.length < 211 + expiryBars) {
      return BacktestSummary(totalSignals: 0, wins: 0, losses: 0, byProfile: bins);
    }
    for (var index = 210; index + expiryBars < candles.length; index++) {
      final setup = findSetup(candles.sublist(0, index + 1));
      if (setup == null) continue;
      final entry = candles[index + 1].open;
      final exit = candles[index + expiryBars].close;
      final won = setup.direction == MarketSignal.buy ? exit > entry : exit < entry;
      final bin = bins.putIfAbsent(setup.calibrationProfile, () => CalibrationBin(0, 0));
      if (won) {
        wins++;
        bin.wins++;
      } else {
        losses++;
        bin.losses++;
      }
    }
    return BacktestSummary(totalSignals: wins + losses, wins: wins, losses: losses, byProfile: bins);
  }

  bool _hasFalseBreakout(List<Candle> candles) {
    final range = candles.sublist(candles.length - 21, candles.length - 1);
    final priorHigh = range.map((c) => c.high).reduce((a, b) => a > b ? a : b);
    final priorLow = range.map((c) => c.low).reduce((a, b) => a < b ? a : b);
    final current = candles.last;
    final upperWick = current.high - (current.open > current.close ? current.open : current.close);
    final lowerWick = (current.open < current.close ? current.open : current.close) - current.low;
    final body = (current.close - current.open).abs();
    return (current.high > priorHigh && current.close < priorHigh && upperWick > body) ||
        (current.low < priorLow && current.close > priorLow && lowerWick > body);
  }

  String _rejectionReason(List<Candle> candles, IndicatorReport? report) {
    if (report == null) return 'Waiting for at least 210 completed, real market candles.';
    if (report.trend == 'Sideways') return 'Sideways market detected; entries are filtered.';
    if (report.adx < 20) return 'Trend strength is too weak (ADX below 20).';
    if (report.volatility == 'High') return 'Volatility is unusually high; setup rejected.';
    if (_hasFalseBreakout(candles)) return 'Possible false breakout detected; setup rejected.';
    return 'No setup with enough independent indicator confirmations.';
  }
}
