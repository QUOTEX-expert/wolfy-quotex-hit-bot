enum AssetKind { forex, crypto }

class Asset {
  const Asset({
    required this.name,
    required this.symbol,
    required this.finnhubSymbol,
    required this.kind,
    required this.precision,
  });

  final String name;
  final String symbol;
  final String finnhubSymbol;
  final AssetKind kind;
  final int precision;

  static const all = <Asset>[
    Asset(name: 'Euro / US Dollar', symbol: 'EUR/USD', finnhubSymbol: 'OANDA:EUR_USD', kind: AssetKind.forex, precision: 5),
    Asset(name: 'British Pound / US Dollar', symbol: 'GBP/USD', finnhubSymbol: 'OANDA:GBP_USD', kind: AssetKind.forex, precision: 5),
    Asset(name: 'US Dollar / Japanese Yen', symbol: 'USD/JPY', finnhubSymbol: 'OANDA:USD_JPY', kind: AssetKind.forex, precision: 3),
    Asset(name: 'Australian Dollar / US Dollar', symbol: 'AUD/USD', finnhubSymbol: 'OANDA:AUD_USD', kind: AssetKind.forex, precision: 5),
    Asset(name: 'US Dollar / Canadian Dollar', symbol: 'USD/CAD', finnhubSymbol: 'OANDA:USD_CAD', kind: AssetKind.forex, precision: 5),
    Asset(name: 'Euro / British Pound', symbol: 'EUR/GBP', finnhubSymbol: 'OANDA:EUR_GBP', kind: AssetKind.forex, precision: 5),
    Asset(name: 'British Pound / Japanese Yen', symbol: 'GBP/JPY', finnhubSymbol: 'OANDA:GBP_JPY', kind: AssetKind.forex, precision: 3),
    Asset(name: 'Bitcoin / US Dollar', symbol: 'BTC/USD', finnhubSymbol: 'COINBASE:BTC-USD', kind: AssetKind.crypto, precision: 2),
    Asset(name: 'Ethereum / US Dollar', symbol: 'ETH/USD', finnhubSymbol: 'COINBASE:ETH-USD', kind: AssetKind.crypto, precision: 2),
  ];
}

enum TimeFrame {
  seconds5('5 sec', Duration(seconds: 5), null),
  seconds15('15 sec', Duration(seconds: 15), null),
  seconds30('30 sec', Duration(seconds: 30), null),
  minute1('1 min', Duration(minutes: 1), '1'),
  minutes5('5 min', Duration(minutes: 5), '5');

  const TimeFrame(this.label, this.duration, this.finnhubResolution);

  final String label;
  final Duration duration;
  final String? finnhubResolution;

  bool get hasProviderHistory => finnhubResolution != null;
}

class Candle {
  const Candle({
    required this.time,
    required this.open,
    required this.high,
    required this.low,
    required this.close,
    this.volume = 0,
  });

  final DateTime time;
  final double open;
  final double high;
  final double low;
  final double close;
  final double volume;

  Map<String, Object?> toJson() => {
        't': time.millisecondsSinceEpoch,
        'o': open,
        'h': high,
        'l': low,
        'c': close,
        'v': volume,
      };

  factory Candle.fromJson(Map<String, dynamic> json) => Candle(
        time: DateTime.fromMillisecondsSinceEpoch(json['t'] as int),
        open: (json['o'] as num).toDouble(),
        high: (json['h'] as num).toDouble(),
        low: (json['l'] as num).toDouble(),
        close: (json['c'] as num).toDouble(),
        volume: (json['v'] as num?)?.toDouble() ?? 0,
      );
}

enum MarketSignal { buy, sell, wait }
enum EntryTiming { instant, nextCandle, none }
enum RiskLevel { low, moderate, high, unavailable }

class Signal {
  const Signal({
    required this.asset,
    required this.timeFrame,
    required this.direction,
    required this.entryTiming,
    required this.entryPrice,
    required this.expiry,
    required this.confidence,
    required this.trend,
    required this.confirmations,
    required this.risk,
    required this.generatedAt,
    required this.reason,
    required this.calibrationSamples,
  });

  final String asset;
  final String timeFrame;
  final MarketSignal direction;
  final EntryTiming entryTiming;
  final double? entryPrice;
  final Duration expiry;
  final double? confidence;
  final String trend;
  final List<String> confirmations;
  final RiskLevel risk;
  final DateTime generatedAt;
  final String reason;
  final int calibrationSamples;

  Map<String, Object?> toJson() => {
        'asset': asset,
        'timeFrame': timeFrame,
        'direction': direction.name,
        'entryTiming': entryTiming.name,
        'entryPrice': entryPrice,
        'expirySeconds': expiry.inSeconds,
        'confidence': confidence,
        'trend': trend,
        'confirmations': confirmations,
        'risk': risk.name,
        'generatedAt': generatedAt.toIso8601String(),
        'reason': reason,
        'calibrationSamples': calibrationSamples,
      };

  factory Signal.fromJson(Map<String, dynamic> json) => Signal(
        asset: json['asset'] as String,
        timeFrame: json['timeFrame'] as String,
        direction: MarketSignal.values.byName(json['direction'] as String),
        entryTiming: EntryTiming.values.byName(json['entryTiming'] as String),
        entryPrice: (json['entryPrice'] as num?)?.toDouble(),
        expiry: Duration(seconds: json['expirySeconds'] as int),
        confidence: (json['confidence'] as num?)?.toDouble(),
        trend: json['trend'] as String,
        confirmations: (json['confirmations'] as List).cast<String>(),
        risk: RiskLevel.values.byName(json['risk'] as String),
        generatedAt: DateTime.parse(json['generatedAt'] as String),
        reason: json['reason'] as String,
        calibrationSamples: json['calibrationSamples'] as int,
      );
}
