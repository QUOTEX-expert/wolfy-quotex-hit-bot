import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/market.dart';
import '../domain/signals.dart';
import '../services/candle_buffer.dart';
import '../services/finnhub_service.dart';
import '../services/local_store.dart';
import 'brand.dart';
import 'price_chart.dart';

const _lime = Color(0xFFB9F34A);
const _surface = Color(0xFF141A15);
const _muted = Color(0xFF87938A);

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _service = FinnhubService();
  final _store = LocalStore();
  final _engine = SignalEngine();
  final Map<String, CandleBuffer> _buffers = {};
  final Map<String, BacktestSummary> _backtests = {};
  final Map<String, BacktestSummary> _performance = {};
  final Map<String, Map<String, CalibrationBin>> _liveCalibration = {};
  final Map<String, _PendingOutcome> _pendingOutcomes = {};
  final Map<String, DateTime> _lastActionAt = {};
  final Map<String, double> _prices = {};
  final Map<String, DateTime> _lastTickAt = {};
  final Map<String, String> _dataErrors = {};
  final Map<String, SignalAnalysis> _analyses = {};
  final List<Signal> _history = [];
  Asset _selectedAsset = Asset.all.first;
  TimeFrame _timeFrame = TimeFrame.minute1;
  ConnectionUpdate _connection = const ConnectionUpdate(MarketConnectionState.disconnected);
  SignalAnalysis? _selectedAnalysis;
  StreamSubscription<MarketTick>? _tickSubscription;
  StreamSubscription<ConnectionUpdate>? _connectionSubscription;
  String? _token;
  String? _loadError;
  bool _loadingHistory = false;
  bool _soundAlerts = true;
  bool _hapticAlerts = true;

  @override
  void initState() {
    super.initState();
    for (final asset in Asset.all) {
      _buffers[asset.finnhubSymbol] = CandleBuffer(_timeFrame);
      _liveCalibration[asset.finnhubSymbol] = {};
    }
    _tickSubscription = _service.ticks.listen(_onTick);
    _connectionSubscription = _service.connection.listen((update) {
      if (mounted) setState(() => _connection = update);
    });
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    try {
      final values = await Future.wait([_store.readToken(), _store.readHistory()]);
      if (!mounted) return;
      setState(() {
        _token = values[0] as String?;
        _history
          ..clear()
          ..addAll(values[1] as List<Signal>);
      });
      final token = _token;
      if (token == null || token.isEmpty) return;
      await _loadWatchlistHistory(token);
      await _service.connect(token, Asset.all);
    } catch (error) {
      if (mounted) setState(() => _loadError = 'Startup error: $error');
    }
  }

  Future<void> _loadWatchlistHistory(String token) async {
    if (!mounted) return;
    setState(() {
      _loadingHistory = _timeFrame.hasProviderHistory;
      _loadError = null;
      _dataErrors.clear();
      _backtests.clear();
      for (final asset in Asset.all) {
        _buffers[asset.finnhubSymbol] = CandleBuffer(_timeFrame);
      }
    });
    if (!_timeFrame.hasProviderHistory) {
      if (mounted) setState(() => _loadingHistory = false);
      return;
    }

    await Future.wait(Asset.all.map((asset) async {
      try {
        final candles = await _service.loadCandles(asset: asset, timeFrame: _timeFrame, token: token);
        final buffer = _buffers[asset.finnhubSymbol]!;
        final analysisCandles = candles.length > 600 ? candles.sublist(candles.length - 600) : candles;
        buffer.seed(analysisCandles);
        final completedCandles = analysisCandles.length < 2
            ? const <Candle>[]
            : analysisCandles.sublist(0, analysisCandles.length - 1);
        final summary = _engine.backtest(completedCandles);
        _performance['${asset.symbol} • ${_timeFrame.label}'] = summary;
        if (mounted) {
          setState(() {
            _backtests[asset.finnhubSymbol] = summary;
            _liveCalibration[asset.finnhubSymbol] = {
              for (final entry in summary.byProfile.entries)
                entry.key: CalibrationBin(entry.value.wins, entry.value.losses),
            };
            if (candles.isEmpty) {
              _dataErrors[asset.finnhubSymbol] = 'Provider returned no candles for this market.';
            } else {
              _dataErrors.remove(asset.finnhubSymbol);
            }
          });
        }
      } catch (error) {
        if (mounted) {
          setState(() => _dataErrors[asset.finnhubSymbol] = _friendlyError(error));
        }
      }
    }));
    if (mounted) setState(() => _loadingHistory = false);
  }

  String _friendlyError(Object error) {
    if (error is SocketException) return 'Network unavailable. Check your connection.';
    if (error is HttpException || error is FormatException) return error.toString();
    return 'Could not load provider data: $error';
  }

  void _onTick(MarketTick tick) {
    if (!mounted) return;
    final buffer = _buffers[tick.symbol];
    if (buffer == null) return;
    if (_loadingHistory) {
      setState(() {
        _prices[tick.symbol] = tick.price;
        _lastTickAt[tick.symbol] = tick.time;
      });
      return;
    }
    final closed = buffer.addTick(tick);
    setState(() {
      _prices[tick.symbol] = tick.price;
      _lastTickAt[tick.symbol] = tick.time;
    });
    if (closed) unawaited(_onCandleClosed(tick, buffer));
  }

  Future<void> _onCandleClosed(MarketTick openingTick, CandleBuffer buffer) async {
    final asset = Asset.all.firstWhere((item) => item.finnhubSymbol == openingTick.symbol);
    final allCandles = buffer.candles;
    if (allCandles.length < 2) return;
    final candles = allCandles.sublist(0, allCandles.length - 1);
    final previous = candles.last;

    final pending = _pendingOutcomes.remove(asset.finnhubSymbol);
    if (pending != null) {
      final won = pending.direction == MarketSignal.buy
          ? previous.close > pending.entryPrice
          : previous.close < pending.entryPrice;
      final bins = _liveCalibration[asset.finnhubSymbol]!;
      final bin = bins.putIfAbsent(pending.profile, () => CalibrationBin(0, 0));
      if (won) {
        bin.wins++;
      } else {
        bin.losses++;
      }
    }

    final setup = _engine.findSetup(candles);
    if (setup != null) {
      _pendingOutcomes[asset.finnhubSymbol] = _PendingOutcome(
        direction: setup.direction,
        profile: setup.calibrationProfile,
        entryPrice: openingTick.price,
      );
    }
    final analysis = _engine.analyze(
      asset: asset,
      timeFrame: _timeFrame,
      candles: candles,
      calibration: _liveCalibration[asset.finnhubSymbol]!,
      now: openingTick.time,
    );
    var signal = analysis.signal;
    final lastAction = _lastActionAt[asset.finnhubSymbol];
    if (signal.direction != MarketSignal.wait &&
        lastAction != null &&
        openingTick.time.difference(lastAction) < _timeFrame.duration * 2) {
      signal = _copyAsWait(signal, 'Signal cooldown active; waiting for another independent setup.');
    } else if (signal.direction != MarketSignal.wait) {
      _lastActionAt[asset.finnhubSymbol] = openingTick.time;
      signal = _copyWithEntry(signal, openingTick.price);
      if (_soundAlerts) unawaited(SystemSound.play(SystemSoundType.alert));
      if (_hapticAlerts) unawaited(HapticFeedback.mediumImpact());
    }
    final updated = SignalAnalysis(
      signal: signal,
      indicators: analysis.indicators,
      setup: analysis.setup,
      rejectionReason: signal.direction == MarketSignal.wait ? signal.reason : null,
    );
    if (!mounted) return;
    setState(() {
      _analyses[asset.finnhubSymbol] = updated;
      if (asset.finnhubSymbol == _selectedAsset.finnhubSymbol) _selectedAnalysis = updated;
    });
    await _store.saveSignal(signal);
    if (mounted) {
      setState(() {
        _history
          ..clear()
          ..addAll([signal, ..._history].take(250));
      });
    }
  }

  Signal _copyAsWait(Signal source, String reason) => Signal(
        asset: source.asset,
        timeFrame: source.timeFrame,
        direction: MarketSignal.wait,
        entryTiming: EntryTiming.none,
        entryPrice: null,
        expiry: source.expiry,
        confidence: null,
        trend: source.trend,
        confirmations: source.confirmations,
        risk: RiskLevel.unavailable,
        generatedAt: source.generatedAt,
        reason: reason,
        calibrationSamples: source.calibrationSamples,
      );

  Signal _copyWithEntry(Signal source, double price) => Signal(
        asset: source.asset,
        timeFrame: source.timeFrame,
        direction: source.direction,
        entryTiming: EntryTiming.nextCandle,
        entryPrice: price,
        expiry: source.expiry,
        confidence: source.confidence,
        trend: source.trend,
        confirmations: source.confirmations,
        risk: source.risk,
        generatedAt: source.generatedAt,
        reason: source.reason,
        calibrationSamples: source.calibrationSamples,
      );

  Future<void> _changeTimeFrame(TimeFrame? value) async {
    if (value == null || value == _timeFrame) return;
    setState(() {
      _timeFrame = value;
      _selectedAnalysis = null;
      _analyses.clear();
      _pendingOutcomes.clear();
      _lastActionAt.clear();
      for (final asset in Asset.all) {
        _buffers[asset.finnhubSymbol] = CandleBuffer(value);
        _liveCalibration[asset.finnhubSymbol] = {};
      }
    });
    final token = _token;
    if (token != null && token.isNotEmpty) await _loadWatchlistHistory(token);
  }

  void _chooseAsset(Asset? value) {
    if (value == null) return;
    setState(() {
      _selectedAsset = value;
      _selectedAnalysis = _analyses[value.finnhubSymbol];
    });
  }

  Future<void> _openTokenDialog() async {
    final controller = TextEditingController(text: _token);
    final enteredToken = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _surface,
        title: const Text('Connect Finnhub'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Enter your Finnhub API token. It is stored in Android secure storage and is never bundled with the app.', style: TextStyle(color: _muted, height: 1.4)),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              obscureText: true,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'API token', hintText: 'Paste token'),
            ),
            const SizedBox(height: 10),
            const Text('Finnhub market access varies by plan. Unsupported symbols or resolutions stay unavailable; no sample prices are shown.', style: TextStyle(color: _muted, fontSize: 11, height: 1.4)),
          ],
        ),
        actions: [
          if (_token != null)
            TextButton(
              onPressed: () => Navigator.pop(context, '__disconnect__'),
              child: const Text('Disconnect'),
            ),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('Save & Connect')),
        ],
      ),
    );
    controller.dispose();
    if (enteredToken == null) return;
    try {
      if (enteredToken == '__disconnect__') {
        await _service.disconnect();
        await _store.clearToken();
        if (mounted) setState(() => _token = null);
      } else if (enteredToken.isEmpty) {
        if (mounted) setState(() => _loadError = 'Enter a Finnhub API token or choose Disconnect.');
      } else if (enteredToken.trim().isNotEmpty) {
        final token = enteredToken.trim();
        await _store.saveToken(token);
        if (mounted) setState(() => _token = token);
        await _service.connect(token, Asset.all);
        await _loadWatchlistHistory(token);
      }
    } catch (error) {
      if (mounted) setState(() => _loadError = 'Could not connect: $error');
    }
  }

  @override
  void dispose() {
    unawaited(_tickSubscription?.cancel());
    unawaited(_connectionSubscription?.cancel());
    unawaited(_service.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 1000;
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1440),
                  child: Column(
                    children: [
                      _topBar(),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: EdgeInsets.symmetric(horizontal: wide ? 28 : 16, vertical: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _hero(),
                              const SizedBox(height: 16),
                              if (_loadError != null) _errorBanner(_loadError!),
                              if (wide) _wideDashboard() else _narrowDashboard(),
                              const SizedBox(height: 16),
                              _watchlist(),
                              const SizedBox(height: 16),
                              _performancePanel(),
                              const SizedBox(height: 16),
                              _historyPanel(),
                              const SizedBox(height: 14),
                              const _Disclaimer(),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );

  Widget _topBar() => Container(
        height: 72,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: const BoxDecoration(
          color: Color(0xFF0D120E),
          border: Border(bottom: BorderSide(color: Color(0xFF1C251E))),
        ),
        child: Row(
          children: [
            const WolfyMark(),
            const SizedBox(width: 12),
            const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('WOLFY', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, letterSpacing: 2)),
                Text('QUOTEX HIT BOT', style: TextStyle(color: _muted, fontWeight: FontWeight.w600, fontSize: 9, letterSpacing: 1.8)),
              ],
            ),
            const Spacer(),
            _ConnectionPill(update: _connection),
            const SizedBox(width: 10),
            IconButton(
              onPressed: () {
                setState(() => _soundAlerts = !_soundAlerts);
                if (_soundAlerts) unawaited(SystemSound.play(SystemSoundType.alert));
              },
              tooltip: _soundAlerts ? 'Sound alerts on' : 'Sound alerts off',
              icon: Icon(_soundAlerts ? Icons.volume_up_rounded : Icons.volume_off_rounded, color: _soundAlerts ? _lime : _muted),
            ),
            IconButton(
              onPressed: () {
                setState(() => _hapticAlerts = !_hapticAlerts);
                if (_hapticAlerts) unawaited(HapticFeedback.selectionClick());
              },
              tooltip: _hapticAlerts ? 'Vibration alerts on' : 'Vibration alerts off',
              icon: Icon(_hapticAlerts ? Icons.vibration_rounded : Icons.smartphone_rounded, color: _hapticAlerts ? _lime : _muted),
            ),
            IconButton(
              onPressed: _openTokenDialog,
              tooltip: _token == null ? 'Add Finnhub API token' : 'Market data settings',
              icon: Icon(_token == null ? Icons.key_rounded : Icons.key_off_rounded, color: _token == null ? _muted : _lime),
            ),
          ],
        ),
      );

  Widget _hero() => Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Market intelligence, not guesswork.', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
                SizedBox(height: 4),
                Text('Independent analysis • Signals require verified data and local calibration', style: TextStyle(color: _muted, fontSize: 11)),
              ],
            ),
          ),
          if (_loadingHistory) const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: _lime)),
        ],
      );

  Widget _wideDashboard() => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 7,
            child: Column(
              children: [
                _marketCard(),
                const SizedBox(height: 16),
                _indicatorPanel(),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(flex: 5, child: _signalCard()),
        ],
      );

  Widget _narrowDashboard() => Column(
        children: [
          _marketCard(),
          const SizedBox(height: 16),
          _signalCard(),
          const SizedBox(height: 16),
          _indicatorPanel(),
        ],
      );

  Widget _marketCard() {
    final price = _prices[_selectedAsset.finnhubSymbol];
    final buffer = _buffers[_selectedAsset.finnhubSymbol];
    final backtest = _backtests[_selectedAsset.finnhubSymbol];
    final backtestWinRate = backtest?.winRate;
    final stale = _lastTickAt[_selectedAsset.finnhubSymbol];
    return _Panel(
      title: 'LIVE MARKET',
      trailing: Text(_sessionLabel(_selectedAsset), style: const TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w700)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<Asset>(
                  initialValue: _selectedAsset,
                  decoration: const InputDecoration(labelText: 'ASSET', isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 11)),
                  dropdownColor: _surface,
                  items: Asset.all.map((asset) => DropdownMenuItem(value: asset, child: Text(asset.symbol))).toList(),
                  onChanged: _chooseAsset,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<TimeFrame>(
                  initialValue: _timeFrame,
                  decoration: const InputDecoration(labelText: 'TIMEFRAME', isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 11)),
                  dropdownColor: _surface,
                  items: TimeFrame.values.map((frame) => DropdownMenuItem(value: frame, child: Text(frame.label))).toList(),
                  onChanged: _changeTimeFrame,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(price == null ? '—' : price.toStringAsFixed(_selectedAsset.precision), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -1)),
                    const SizedBox(height: 4),
                    Text(
                      _priceStatus(stale),
                      style: TextStyle(color: _connection.state == MarketConnectionState.connected && stale != null ? _lime : _muted, fontSize: 10, fontWeight: FontWeight.w600, letterSpacing: 0.5),
                    ),
                  ],
                ),
              ),
              _metric('TREND', _selectedAnalysis?.signal.trend ?? _trendFromBacktest(buffer), _trendColor(_selectedAnalysis?.signal.trend ?? _trendFromBacktest(buffer))),
              const SizedBox(width: 16),
              _metric('BACKTEST', backtestWinRate == null ? '—' : '${(backtestWinRate * 100).toStringAsFixed(1)}%', _lime),
            ],
          ),
          const SizedBox(height: 14),
          PriceChart(candles: buffer?.candles ?? const []),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  _timeFrame.hasProviderHistory
                      ? '${buffer?.candles.length ?? 0} provider candles • ${backtest?.totalSignals ?? 0} historical setups'
                      : 'Tick-built candles only • historical ${_timeFrame.label} candles unavailable',
                  style: const TextStyle(color: _muted, fontSize: 10),
                ),
              ),
              if (_dataErrors[_selectedAsset.finnhubSymbol] != null)
                Tooltip(message: _dataErrors[_selectedAsset.finnhubSymbol]!, child: const Icon(Icons.warning_amber_rounded, color: Color(0xFFFFC857), size: 17)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _signalCard() {
    final analysis = _selectedAnalysis;
    final signal = analysis?.signal;
    final wait = signal == null || signal.direction == MarketSignal.wait;
    final signalColor = signal?.direction == MarketSignal.buy
        ? _lime
        : signal?.direction == MarketSignal.sell
            ? const Color(0xFFFF6F72)
            : const Color(0xFFFFC857);
    return _Panel(
      title: 'WOLFY SIGNAL',
      trailing: Text(wait ? 'FILTERED' : 'CALIBRATED', style: TextStyle(color: signalColor, fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 1)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: signalColor.withOpacity(0.07),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: signalColor.withOpacity(0.25)),
            ),
            child: Row(
              children: [
                Icon(
                  wait
                      ? Icons.hourglass_bottom_rounded
                      : signal.direction == MarketSignal.buy
                          ? Icons.north_east_rounded
                          : Icons.south_east_rounded,
                  color: signalColor,
                  size: 30,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(wait ? 'WAIT / SKIP' : signal.direction.name.toUpperCase(), style: TextStyle(color: signalColor, fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 0.5)),
                      const SizedBox(height: 3),
                      Text(wait ? 'No qualified entry now' : 'NEXT CANDLE ENTRY • manual only', style: const TextStyle(color: _muted, fontSize: 10, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
                if (signal?.confidence != null)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('${signal!.confidence!.toStringAsFixed(1)}%', style: TextStyle(color: signalColor, fontSize: 19, fontWeight: FontWeight.w800)),
                      const Text('BACKTEST HIT RATE', style: TextStyle(color: _muted, fontSize: 8, letterSpacing: 0.4)),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: _detail('ENTRY PRICE', signal?.entryPrice == null ? '—' : signal!.entryPrice!.toStringAsFixed(_selectedAsset.precision))),
              Expanded(child: _detail('SUGGESTED EXPIRY', signal == null ? _timeFrame.label : signal.expiry.inSeconds < 60 ? '${signal.expiry.inSeconds}s' : '${signal.expiry.inMinutes}m')),
              Expanded(child: _detail('RISK', _riskText(signal?.risk ?? RiskLevel.unavailable))),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _detail('TREND', signal?.trend ?? '—')),
              Expanded(child: _detail('CALIBRATION N', '${signal?.calibrationSamples ?? 0}')),
              Expanded(child: _detail('GENERATED', signal == null ? '—' : _formatTime(signal.generatedAt.toLocal()))),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            signal?.reason ?? (_token == null ? 'Connect Finnhub to receive live data. No sample or placeholder prices are used.' : 'Waiting for a completed live candle and calibrated setup.'),
            style: const TextStyle(color: _muted, fontSize: 11, height: 1.45),
          ),
          if (_token == null) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _openTokenDialog,
                icon: const Icon(Icons.link_rounded),
                label: const Text('CONNECT LIVE DATA'),
              ),
            ),
          ],
          if (signal != null && signal.confirmations.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text('CONFIRMATIONS', style: TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w700, letterSpacing: 1)),
            const SizedBox(height: 7),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: signal.confirmations.map((item) => _Tag(text: item)).toList(),
            ),
          ],
          const SizedBox(height: 14),
          const Text('Confidence is historical hit rate for this confirmation profile, not a guaranteed win probability.', style: TextStyle(color: Color(0xFF6D786F), fontSize: 9, height: 1.4)),
        ],
      ),
    );
  }

  Widget _indicatorPanel() {
    final report = _selectedAnalysis?.indicators;
    return _Panel(
      title: 'TECHNICAL READOUT',
      trailing: Text(report?.pattern ?? 'AWAITING DATA', style: const TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w700)),
      child: Wrap(
        spacing: 0,
        runSpacing: 0,
        children: [
          _indicator('EMA 9 / 21', report == null ? '—' : '${report.ema9.toStringAsFixed(_selectedAsset.precision)} / ${report.ema21.toStringAsFixed(_selectedAsset.precision)}'),
          _indicator('EMA 50 / 200', report == null ? '—' : '${report.ema50.toStringAsFixed(_selectedAsset.precision)} / ${report.ema200.toStringAsFixed(_selectedAsset.precision)}'),
          _indicator('RSI (14)', report?.rsi.toStringAsFixed(1) ?? '—'),
          _indicator('MACD', report?.macd.toStringAsFixed(5) ?? '—'),
          _indicator('BOLLINGER', report == null ? '—' : '${report.bollingerLower.toStringAsFixed(_selectedAsset.precision)}–${report.bollingerUpper.toStringAsFixed(_selectedAsset.precision)}'),
          _indicator('STOCH RSI', report?.stochasticRsi.toStringAsFixed(1) ?? '—'),
          _indicator('ADX / CCI', report == null ? '—' : '${report.adx.toStringAsFixed(1)} / ${report.cci.toStringAsFixed(1)}'),
          _indicator('ATR', report?.atr.toStringAsFixed(_selectedAsset.precision) ?? '—'),
          _indicator('S / R', report == null ? '—' : '${report.support.toStringAsFixed(_selectedAsset.precision)} / ${report.resistance.toStringAsFixed(_selectedAsset.precision)}'),
          _indicator('VOLATILITY', report?.volatility ?? '—'),
        ],
      ),
    );
  }

  Widget _watchlist() {
    final setups = <SignalAnalysis>[];
    for (final asset in Asset.all) {
      final analysis = _analyses[asset.finnhubSymbol];
      if (analysis != null && analysis.signal.direction != MarketSignal.wait) setups.add(analysis);
    }
    setups.sort((a, b) => (b.signal.confidence ?? 0).compareTo(a.signal.confidence ?? 0));
    final strongest = setups.isEmpty ? null : setups.first;
    return _Panel(
      title: 'MULTI-MARKET SCANNER',
      trailing: Text('${Asset.all.length} ASSETS • AUTO SCAN', style: const TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w700, letterSpacing: 0.5)),
      child: Column(
        children: [
          if (strongest != null)
            InkWell(
              onTap: () => _chooseAsset(Asset.all.firstWhere((asset) => asset.symbol == strongest.signal.asset)),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: const Color(0xFF20291F),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _lime.withOpacity(0.2)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.bolt_rounded, color: _lime, size: 17),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'STRONGEST SETUP  •  ${strongest.signal.asset}  ${strongest.signal.direction.name.toUpperCase()}',
                        style: const TextStyle(color: _lime, fontSize: 10, fontWeight: FontWeight.w800),
                      ),
                    ),
                    Text('${strongest.signal.confidence!.toStringAsFixed(1)}%', style: const TextStyle(color: _lime, fontWeight: FontWeight.w800, fontSize: 11)),
                  ],
                ),
              ),
            ),
          for (final asset in Asset.all)
            _WatchRow(
              asset: asset,
              price: _prices[asset.finnhubSymbol],
              signal: _analyses[asset.finnhubSymbol]?.signal,
              error: _dataErrors[asset.finnhubSymbol],
              selected: asset == _selectedAsset,
              onTap: () => _chooseAsset(asset),
            ),
          if (setups.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('No calibrated setups at this time. Unavailable or uncalibrated markets are excluded from the scanner.', style: TextStyle(color: _muted, fontSize: 10)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _historyPanel() {
    final signals = _history.take(8).toList();
    final wins = _history.where((s) => s.direction == MarketSignal.buy).length;
    final sells = _history.where((s) => s.direction == MarketSignal.sell).length;
    return _Panel(
      title: 'SIGNAL HISTORY',
      trailing: Text('${_history.length} SAVED • $wins BUY / $sells SELL', style: const TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w700)),
      child: signals.isEmpty
          ? const Text('Signals will appear here only after live candles are received and the setup passes calibration.', style: TextStyle(color: _muted, fontSize: 11))
          : Column(
              children: signals.map((signal) {
                final color = signal.direction == MarketSignal.buy ? _lime : signal.direction == MarketSignal.sell ? const Color(0xFFFF6F72) : const Color(0xFFFFC857);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Row(
                    children: [
                      Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                      const SizedBox(width: 10),
                      SizedBox(width: 72, child: Text(signal.asset, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 11))),
                      SizedBox(width: 55, child: Text(signal.direction.name.toUpperCase(), style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w800))),
                      Expanded(child: Text('${signal.timeFrame} • ${signal.reason}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _muted, fontSize: 10))),
                      Text(_formatTime(signal.generatedAt.toLocal()), style: const TextStyle(color: _muted, fontSize: 9)),
                    ],
                  ),
                );
              }).toList(),
            ),
    );
  }

  Widget _performancePanel() {
    final summaries = _performance.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final total = summaries.fold<int>(0, (sum, item) => sum + item.value.totalSignals);
    final wins = summaries.fold<int>(0, (sum, item) => sum + item.value.wins);
    final losses = summaries.fold<int>(0, (sum, item) => sum + item.value.losses);
    final rate = total == 0 ? null : 100 * wins / total;
    return _Panel(
      title: 'BACKTEST & PERFORMANCE',
      trailing: const Text('HISTORICAL DATA ONLY', style: TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w700)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 30,
            runSpacing: 12,
            children: [
              _metric('TOTAL SETUPS', '$total', _lime),
              _metric('WINS', '$wins', _lime),
              _metric('LOSSES', '$losses', const Color(0xFFFF6F72)),
              _metric('WIN RATE', rate == null ? '—' : '${rate.toStringAsFixed(1)}%', _lime),
            ],
          ),
          const SizedBox(height: 15),
          const Text('RESULTS BY ASSET / TIMEFRAME • STRATEGY: MULTI-INDICATOR CONFIRMATION', style: TextStyle(color: _muted, fontSize: 8, letterSpacing: 0.4, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          if (summaries.isEmpty)
            const Text('No provider history has been backtested yet.', style: TextStyle(color: _muted, fontSize: 10))
          else
            for (final item in summaries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(child: Text(item.key, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600))),
                    Text('${item.value.totalSignals} setups • ${item.value.wins}W / ${item.value.losses}L', style: const TextStyle(color: _muted, fontSize: 9)),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 44,
                      child: Text(
                        item.value.winRate == null ? '—' : '${(item.value.winRate! * 100).toStringAsFixed(0)}%',
                        textAlign: TextAlign.right,
                        style: const TextStyle(color: _lime, fontSize: 9, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
          const SizedBox(height: 8),
          const Text('Counts are calculated from returned Finnhub candles, using next-bar-open entry and one-bar expiry assumptions. They are not live trading results.', style: TextStyle(color: Color(0xFF6D786F), fontSize: 9, height: 1.4)),
        ],
      ),
    );
  }

  Widget _metric(String label, String value, Color color) => Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(label, style: const TextStyle(color: _muted, fontSize: 8, letterSpacing: 0.8, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(value, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800)),
        ],
      );

  Widget _detail(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: _muted, fontSize: 8, letterSpacing: 0.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
        ],
      );

  Widget _indicator(String label, String value) => SizedBox(
        width: 160,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 14, right: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(color: _muted, fontSize: 8, fontWeight: FontWeight.w700, letterSpacing: 0.5)),
              const SizedBox(height: 5),
              Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      );

  Widget _errorBanner(String message) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: const Color(0xFF381C1D), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFF633334))),
        child: Text(message, style: const TextStyle(color: Color(0xFFFFB5B7), fontSize: 11)),
      );

  String _priceStatus(DateTime? tickTime) {
    if (tickTime == null) return 'Waiting for live tick';
    final recent = DateTime.now().toUtc().difference(tickTime).inMilliseconds.abs() <= const Duration(minutes: 1).inMilliseconds;
    final label = _connection.state == MarketConnectionState.connected && recent ? 'LIVE' : 'LAST TICK';
    return '$label • ${_formatTime(tickTime.toLocal())}';
  }

  String _trendFromBacktest(CandleBuffer? buffer) {
    if (buffer == null || buffer.candles.length < 210) return '—';
    return _engine.findSetup(buffer.candles)?.trend ?? 'Mixed';
  }

  String _sessionLabel(Asset asset) {
    if (asset.kind == AssetKind.crypto) return 'CRYPTO • 24/7';
    final now = DateTime.now().toUtc();
    if (now.weekday == DateTime.saturday || now.weekday == DateTime.sunday) return 'FOREX • CLOSED';
    final hour = now.hour;
    if (hour >= 12 && hour < 16) return 'LONDON / NY OVERLAP';
    if (hour >= 7 && hour < 16) return 'LONDON SESSION';
    if (hour >= 12 && hour < 21) return 'NEW YORK SESSION';
    if (hour >= 0 && hour < 9) return 'ASIA SESSION';
    return 'QUIET SESSION';
  }
}

class _PendingOutcome {
  const _PendingOutcome({required this.direction, required this.profile, required this.entryPrice});
  final MarketSignal direction;
  final String profile;
  final double entryPrice;
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.child, this.trailing});
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: _surface, border: Border.all(color: const Color(0xFF202920)), borderRadius: BorderRadius.circular(16)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: const TextStyle(color: Color(0xFFA8B3AA), fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 1.1))),
                if (trailing != null) trailing!,
              ],
            ),
            const SizedBox(height: 15),
            child,
          ],
        ),
      );
}

class _ConnectionPill extends StatelessWidget {
  const _ConnectionPill({required this.update});
  final ConnectionUpdate update;

  @override
  Widget build(BuildContext context) {
    final active = update.state == MarketConnectionState.connected;
    final color = active ? _lime : update.state == MarketConnectionState.error ? const Color(0xFFFF6F72) : _muted;
    final text = switch (update.state) {
      MarketConnectionState.connected => 'LIVE DATA',
      MarketConnectionState.connecting => 'CONNECTING',
      MarketConnectionState.reconnecting => 'RECONNECTING',
      MarketConnectionState.error => 'DATA ERROR',
      MarketConnectionState.disconnected => 'OFFLINE',
    };
    return Tooltip(
      message: update.message ?? text,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: BoxDecoration(color: color.withOpacity(0.08), borderRadius: BorderRadius.circular(20)),
        child: Row(
          children: [
            Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Text(text, style: TextStyle(color: color, fontSize: 8, fontWeight: FontWeight.w800, letterSpacing: 0.5)),
          ],
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(color: const Color(0xFF20291F), borderRadius: BorderRadius.circular(6)),
        child: Text(text, style: const TextStyle(color: Color(0xFFC0CFB6), fontSize: 9, fontWeight: FontWeight.w600)),
      );
}

class _WatchRow extends StatelessWidget {
  const _WatchRow({required this.asset, required this.price, required this.signal, required this.error, required this.selected, required this.onTap});
  final Asset asset;
  final double? price;
  final Signal? signal;
  final String? error;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = signal?.direction == MarketSignal.buy
        ? _lime
        : signal?.direction == MarketSignal.sell
            ? const Color(0xFFFF6F72)
            : _muted;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF192119) : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          border: const Border(bottom: BorderSide(color: Color(0xFF202920))),
        ),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(asset.symbol, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                  Text(asset.kind == AssetKind.crypto ? 'CRYPTO' : 'FOREX', style: const TextStyle(color: _muted, fontSize: 8)),
                ],
              ),
            ),
            Expanded(flex: 2, child: Text(price?.toStringAsFixed(asset.precision) ?? '—', style: const TextStyle(fontSize: 10, fontFeatures: [FontFeature.tabularFigures()]))),
            Expanded(
              flex: 2,
              child: Text(
                error != null ? 'UNAVAILABLE' : signal?.direction.name.toUpperCase() ?? 'SCANNING',
                style: TextStyle(color: error == null ? color : const Color(0xFFFFC857), fontSize: 8, fontWeight: FontWeight.w800),
              ),
            ),
            SizedBox(
              width: 58,
              child: Text(signal?.confidence == null ? '—' : '${signal!.confidence!.toStringAsFixed(0)}%', textAlign: TextAlign.right, style: const TextStyle(color: _muted, fontSize: 9)),
            ),
          ],
        ),
      ),
    );
  }
}

class _Disclaimer extends StatelessWidget {
  const _Disclaimer();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Text(
          'WOLFY is an independent research assistant and is not affiliated with Quotex. No account access, trade execution, or guaranteed outcomes. Binary options are high risk; past backtest results do not predict future performance. Verify provider access, prices, and local regulations before any manual decision.',
          style: TextStyle(color: Color(0xFF69746C), fontSize: 9, height: 1.5),
        ),
      );
}

String _riskText(RiskLevel? risk) => switch (risk) {
      RiskLevel.low => 'LOW',
      RiskLevel.moderate => 'MODERATE',
      RiskLevel.high => 'HIGH',
      _ => 'N/A',
    };

Color _trendColor(String trend) => trend == 'Bullish' ? _lime : trend == 'Bearish' ? const Color(0xFFFF6F72) : _muted;

String _formatTime(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}:${time.second.toString().padLeft(2, '0')}';
