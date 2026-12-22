import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../domain/market.dart';

enum MarketConnectionState { disconnected, connecting, connected, reconnecting, error }

class MarketTick {
  const MarketTick({required this.symbol, required this.price, required this.time, required this.volume});

  final String symbol;
  final double price;
  final DateTime time;
  final double volume;
}

class ConnectionUpdate {
  const ConnectionUpdate(this.state, [this.message]);
  final MarketConnectionState state;
  final String? message;
}

class FinnhubService {
  FinnhubService({HttpClient? httpClient}) : _http = httpClient ?? HttpClient();

  final HttpClient _http;
  final _ticks = StreamController<MarketTick>.broadcast();
  final _connection = StreamController<ConnectionUpdate>.broadcast();
  WebSocket? _socket;
  Timer? _retryTimer;
  String? _token;
  List<Asset> _assets = const [];
  bool _closed = false;
  int _retryCount = 0;

  Stream<MarketTick> get ticks => _ticks.stream;
  Stream<ConnectionUpdate> get connection => _connection.stream;

  Future<List<Candle>> loadCandles({
    required Asset asset,
    required TimeFrame timeFrame,
    required String token,
  }) async {
    final resolution = timeFrame.finnhubResolution;
    if (resolution == null) return const [];
    final now = DateTime.now().toUtc();
    final lookback = timeFrame == TimeFrame.minutes5 ? const Duration(days: 14) : const Duration(days: 3);
    final candleEndpoint = asset.kind == AssetKind.forex ? 'forex' : 'crypto';
    final uri = Uri.https('finnhub.io', '/api/v1/$candleEndpoint/candle', {
      'symbol': asset.finnhubSymbol,
      'resolution': resolution,
      'from': '${now.subtract(lookback).millisecondsSinceEpoch ~/ 1000}',
      'to': '${now.millisecondsSinceEpoch ~/ 1000}',
      'token': token,
    });
    final request = await _http.getUrl(uri).timeout(const Duration(seconds: 15));
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final response = await request.close().timeout(const Duration(seconds: 20));
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('Finnhub returned HTTP ${response.statusCode}. Check token access and provider limits.');
    }
    final data = jsonDecode(body);
    if (data is! Map<String, dynamic>) throw const FormatException('Unexpected Finnhub candle response.');
    if (data['s'] == 'no_data') return const [];
    if (data['s'] != 'ok') {
      final error = data['error'];
      throw FormatException(error is String ? error : 'Finnhub could not provide candles for ${asset.symbol}.');
    }
    final times = data['t'] as List<dynamic>;
    final opens = data['o'] as List<dynamic>;
    final highs = data['h'] as List<dynamic>;
    final lows = data['l'] as List<dynamic>;
    final closes = data['c'] as List<dynamic>;
    final volumes = data['v'] as List<dynamic>;
    final candles = <Candle>[];
    for (var i = 0; i < times.length; i++) {
      candles.add(Candle(
        time: DateTime.fromMillisecondsSinceEpoch((times[i] as num).toInt() * 1000, isUtc: true),
        open: (opens[i] as num).toDouble(),
        high: (highs[i] as num).toDouble(),
        low: (lows[i] as num).toDouble(),
        close: (closes[i] as num).toDouble(),
        volume: (volumes[i] as num).toDouble(),
      ));
    }
    return candles;
  }

  Future<void> connect(String token, List<Asset> assets) async {
    await disconnect();
    _token = token;
    _assets = List.unmodifiable(assets);
    _closed = false;
    _retryCount = 0;
    await _open(isRetry: false);
  }

  Future<void> _open({required bool isRetry}) async {
    final token = _token;
    if (_closed || token == null || token.trim().isEmpty) return;
    _connection.add(ConnectionUpdate(isRetry ? MarketConnectionState.reconnecting : MarketConnectionState.connecting));
    try {
      final socket = await WebSocket.connect(
        Uri.https('ws.finnhub.io', '/', {'token': token}).replace(scheme: 'wss').toString(),
      ).timeout(const Duration(seconds: 15));
      _socket = socket;
      _retryCount = 0;
      for (final asset in _assets) {
        socket.add(jsonEncode({'type': 'subscribe', 'symbol': asset.finnhubSymbol}));
      }
      _connection.add(const ConnectionUpdate(MarketConnectionState.connected));
      socket.listen(
        _onMessage,
        onError: (Object error) {
          _connection.add(ConnectionUpdate(MarketConnectionState.error, 'WebSocket error: $error'));
          _scheduleReconnect();
        },
        onDone: _scheduleReconnect,
        cancelOnError: false,
      );
    } catch (error) {
      _connection.add(ConnectionUpdate(MarketConnectionState.error, 'Could not connect to Finnhub: $error'));
      _scheduleReconnect();
    }
  }

  void _onMessage(dynamic raw) {
    if (raw is! String) return;
    dynamic decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      _connection.add(const ConnectionUpdate(MarketConnectionState.error, 'Finnhub sent an unreadable market-data message.'));
      return;
    }
    if (decoded is! Map<String, dynamic> || decoded['type'] != 'trade') return;
    final trades = decoded['data'];
    if (trades is! List) return;
    for (final item in trades) {
      if (item is! Map<String, dynamic>) continue;
      final symbol = item['s'];
      final price = item['p'];
      final timestamp = item['t'];
      if (symbol is! String || price is! num || timestamp is! num) continue;
      _ticks.add(MarketTick(
        symbol: symbol,
        price: price.toDouble(),
        time: DateTime.fromMillisecondsSinceEpoch(timestamp.toInt(), isUtc: true),
        volume: (item['v'] as num?)?.toDouble() ?? 0,
      ));
    }
  }

  void _scheduleReconnect([Object? error]) {
    if (_closed || _retryTimer?.isActive == true) return;
    _socket = null;
    _retryCount++;
    final seconds = (1 << (_retryCount > 5 ? 5 : _retryCount)).clamp(2, 60).toInt();
    _connection.add(ConnectionUpdate(
      MarketConnectionState.reconnecting,
      error == null ? 'Reconnecting in ${seconds}s.' : 'Connection ended. Reconnecting in ${seconds}s.',
    ));
    _retryTimer = Timer(Duration(seconds: seconds), () {
      _retryTimer = null;
      _open(isRetry: true);
    });
  }

  Future<void> disconnect() async {
    _closed = true;
    _retryTimer?.cancel();
    _retryTimer = null;
    await _socket?.close();
    _socket = null;
    _connection.add(const ConnectionUpdate(MarketConnectionState.disconnected));
  }

  Future<void> dispose() async {
    await disconnect();
    await _ticks.close();
    await _connection.close();
    _http.close(force: true);
  }
}
