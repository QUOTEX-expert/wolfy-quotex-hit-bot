import 'package:flutter/material.dart';

import '../domain/market.dart';

class PriceChart extends StatelessWidget {
  const PriceChart({super.key, required this.candles});
  final List<Candle> candles;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 210,
        width: double.infinity,
        child: candles.length < 2
            ? const _ChartEmpty()
            : CustomPaint(painter: _CandleChartPainter(candles)),
      );
}

class _ChartEmpty extends StatelessWidget {
  const _ChartEmpty();

  @override
  Widget build(BuildContext context) => Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(color: const Color(0xFF101612), borderRadius: BorderRadius.circular(14)),
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.show_chart_rounded, color: Color(0xFF57645A), size: 30),
            SizedBox(height: 8),
            Text('Waiting for verified market candles', style: TextStyle(color: Color(0xFF7D897F), fontSize: 12)),
          ],
        ),
      );
}

class _CandleChartPainter extends CustomPainter {
  _CandleChartPainter(this.candles);
  final List<Candle> candles;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 8.0;
    const top = 8.0;
    const right = 52.0;
    const bottom = 18.0;
    final chartWidth = size.width - left - right;
    final chartHeight = size.height - top - bottom;
    final visible = candles.length > 45 ? candles.sublist(candles.length - 45) : candles;
    var low = visible.map((c) => c.low).reduce((a, b) => a < b ? a : b);
    var high = visible.map((c) => c.high).reduce((a, b) => a > b ? a : b);
    final padding = (high - low) * 0.08;
    low -= padding;
    high += padding;
    final range = high == low ? 1.0 : high - low;
    double y(double price) => top + chartHeight * (high - price) / range;

    final grid = Paint()
      ..color = const Color(0xFF263029)
      ..strokeWidth = 1;
    final text = TextPainter(textDirection: TextDirection.ltr);
    for (var i = 0; i <= 4; i++) {
      final gridY = top + chartHeight * i / 4;
      canvas.drawLine(Offset(left, gridY), Offset(size.width - right + 4, gridY), grid);
      final value = high - range * i / 4;
      text.text = TextSpan(text: value.toStringAsFixed(_precision(value)), style: const TextStyle(color: Color(0xFF89958C), fontSize: 8));
      text.layout(maxWidth: right - 4);
      text.paint(canvas, Offset(size.width - right + 8, gridY - 5));
    }

    final step = chartWidth / visible.length;
    final bodyWidth = (step * 0.54).clamp(2.0, 9.0).toDouble();
    for (var i = 0; i < visible.length; i++) {
      final candle = visible[i];
      final x = left + step * (i + 0.5);
      final rising = candle.close >= candle.open;
      final color = rising ? const Color(0xFFB9F34A) : const Color(0xFFFF6F72);
      final paint = Paint()
        ..color = color
        ..strokeWidth = 1;
      canvas.drawLine(Offset(x, y(candle.high)), Offset(x, y(candle.low)), paint);
      final topY = y(rising ? candle.close : candle.open);
      final bottomY = y(rising ? candle.open : candle.close);
      final rect = Rect.fromLTRB(x - bodyWidth / 2, topY, x + bodyWidth / 2, (bottomY - topY).abs() < 1 ? topY + 1 : bottomY);
      canvas.drawRect(rect, paint);
    }
  }

  int _precision(double price) => price.abs() < 10 ? 5 : 2;

  @override
  bool shouldRepaint(covariant _CandleChartPainter oldDelegate) => !identical(candles, oldDelegate.candles);
}
