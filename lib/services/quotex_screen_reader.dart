import 'package:flutter/services.dart';

enum ScreenCaptureState { stopped, requestingPermission, waitingForChart, reading, error }

class ScreenReadout {
  const ScreenReadout({
    required this.visibleText,
    required this.priceCandidates,
    required this.chartContextFound,
    required this.capturedAt,
  });

  final String visibleText;
  final List<String> priceCandidates;
  final bool chartContextFound;
  final DateTime capturedAt;

  factory ScreenReadout.fromMap(Map<Object?, Object?> map) => ScreenReadout(
        visibleText: map['visibleText'] as String? ?? '',
        priceCandidates: (map['priceCandidates'] as List<Object?>? ?? const []).whereType<String>().toList(),
        chartContextFound: map['chartContextFound'] as bool? ?? false,
        capturedAt: DateTime.fromMillisecondsSinceEpoch(map['capturedAt'] as int, isUtc: true),
      );
}

class QuotexScreenReader {
  static const _methods = MethodChannel('com.wolfyquotex/screen_capture');
  static const _events = EventChannel('com.wolfyquotex/screen_readouts');

  Stream<ScreenReadout> get readouts => _events.receiveBroadcastStream().whereType<Map<Object?, Object?>>().map(ScreenReadout.fromMap);

  Future<bool> start() async => await _methods.invokeMethod<bool>('start') ?? false;

  Future<void> stop() => _methods.invokeMethod<void>('stop');

  Future<void> dispose() => stop();
}
