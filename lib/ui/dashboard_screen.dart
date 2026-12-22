import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/quotex_screen_reader.dart';
import 'brand.dart';

const _lime = Color(0xFFB9F34A);
const _surface = Color(0xFF141A15);
const _muted = Color(0xFF87938A);

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _reader = QuotexScreenReader();
  StreamSubscription<ScreenReadout>? _subscription;
  ScreenReadout? _latestReadout;
  ScreenCaptureState _state = ScreenCaptureState.stopped;
  String? _message;

  @override
  void initState() {
    super.initState();
    _subscription = _reader.readouts.listen((readout) {
      if (!mounted) {
        return;
      }
      setState(() {
        _latestReadout = readout;
        _state = ScreenCaptureState.reading;
      });
    }, onError: (Object error) {
      if (mounted) {
        setState(() {
          _state = ScreenCaptureState.error;
          _message = 'Screen reading failed: $error';
        });
      }
    });
  }

  Future<void> _start() async {
    setState(() {
      _state = ScreenCaptureState.requestingPermission;
      _message = null;
      _latestReadout = null;
    });
    try {
      final accepted = await _reader.start();
      if (!mounted) return;
      setState(() {
        _state = accepted ? ScreenCaptureState.waitingForChart : ScreenCaptureState.stopped;
        _message = accepted
            ? 'Screen share is active. Switch to Quotex and keep the chart visible.'
            : 'Screen sharing was not approved. No screen content was read.';
      });
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() {
          _state = ScreenCaptureState.error;
          _message = error.message ?? 'Android could not start screen reading.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _state = ScreenCaptureState.error;
          _message = 'Could not start screen reading: $error';
        });
      }
    }
  }

  Future<void> _stop() async {
    try {
      await _reader.stop();
    } catch (error) {
      if (mounted) setState(() => _message = 'Could not stop capture cleanly: $error');
    }
    if (mounted) {
      setState(() {
        _state = ScreenCaptureState.stopped;
        _message = 'Screen reading stopped.';
      });
    }
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    unawaited(_reader.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: Column(
                children: [
                  _topBar(),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(18, 20, 18, 28),
                      children: [
                        const Text('Read what’s on your Quotex chart.', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
                        const SizedBox(height: 6),
                        const Text('User-approved Android screen capture • on-device text recognition • no Quotex account access', style: TextStyle(color: _muted, fontSize: 12, height: 1.4)),
                        const SizedBox(height: 18),
                        _captureCard(),
                        const SizedBox(height: 14),
                        _readoutCard(),
                        const SizedBox(height: 14),
                        _limitationsCard(),
                        const SizedBox(height: 18),
                        const Text(
                          'WOLFY is an independent screen-reading assistant, not affiliated with Quotex. It does not interact with the Quotex app, log in, place orders, or access its internal price feed. Use only on your own device after approving Android’s screen-sharing prompt.',
                          style: TextStyle(color: Color(0xFF69746C), fontSize: 10, height: 1.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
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
                Text('QUOTEX SCREEN READER', style: TextStyle(color: _muted, fontWeight: FontWeight.w600, fontSize: 9, letterSpacing: 1.5)),
              ],
            ),
            const Spacer(),
            _StateBadge(state: _state),
          ],
        ),
      );

  Widget _captureCard() => _Panel(
        title: 'LIVE SCREEN READING',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.privacy_tip_outlined, color: _lime, size: 21),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Android will show its own screen-share consent dialog. While capture is active, the app reads visible text on-screen locally. The image and recognized text are not saved or uploaded.',
                    style: TextStyle(color: _muted, fontSize: 12, height: 1.45),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_state == ScreenCaptureState.reading || _state == ScreenCaptureState.waitingForChart)
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _stop,
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: const Text('STOP SCREEN READING'),
                  style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFFF8588)),
                ),
              )
            else
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _state == ScreenCaptureState.requestingPermission ? null : _start,
                  icon: const Icon(Icons.screen_share_outlined),
                  label: Text(_state == ScreenCaptureState.requestingPermission ? 'WAITING FOR PERMISSION…' : 'START • ANDROID WILL ASK PERMISSION'),
                ),
              ),
            if (_message != null) ...[
              const SizedBox(height: 10),
              Text(_message!, style: const TextStyle(color: _muted, fontSize: 11, height: 1.4)),
            ],
            if (_state == ScreenCaptureState.waitingForChart) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(minHeight: 2, color: _lime, backgroundColor: Color(0xFF263029)),
            ],
          ],
        ),
      );

  Widget _readoutCard() {
    final readout = _latestReadout;
    return _Panel(
      title: 'VISIBLE SCREEN READOUT',
      trailing: Text(readout == null ? 'NO SCREEN DATA' : _formatTime(readout.capturedAt.toLocal()), style: const TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w700)),
      child: readout == null
          ? const Text('Start screen reading, approve Android’s prompt, then switch to the Quotex chart. The recognized visible text will appear here.', style: TextStyle(color: _muted, fontSize: 12, height: 1.5))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(readout.chartContextFound ? Icons.show_chart_rounded : Icons.help_outline_rounded, color: readout.chartContextFound ? _lime : const Color(0xFFFFC857), size: 19),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        readout.chartContextFound ? 'Possible trading/chart screen detected' : 'Chart screen not confirmed',
                        style: TextStyle(color: readout.chartContextFound ? _lime : const Color(0xFFFFC857), fontWeight: FontWeight.w700, fontSize: 12),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (readout.priceCandidates.isNotEmpty) ...[
                  const Text('VISIBLE NUMBER CANDIDATES', style: TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 0.7)),
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: readout.priceCandidates.map((text) => _Tag(text: text)).toList(),
                  ),
                  const SizedBox(height: 13),
                ],
                const Text('ON-SCREEN TEXT (OCR)', style: TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 0.7)),
                const SizedBox(height: 7),
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxHeight: 220),
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(color: const Color(0xFF101612), borderRadius: BorderRadius.circular(10)),
                  child: SingleChildScrollView(child: SelectableText(readout.visibleText.isEmpty ? 'No readable text detected.' : readout.visibleText, style: const TextStyle(color: Color(0xFFD5DDD6), fontSize: 11, height: 1.45))),
                ),
                const SizedBox(height: 13),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(color: const Color(0xFF30291C), borderRadius: BorderRadius.circular(10)),
                  child: const Text(
                    'SIGNAL: WAIT • Visible-text OCR cannot reliably identify candle direction, OTC pricing, or expiry outcome. No BUY/SELL signal or win percentage is inferred from this screen.',
                    style: TextStyle(color: Color(0xFFFFD88A), fontSize: 11, height: 1.45, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _limitationsCard() => _Panel(
        title: 'WHAT THIS MODE CAN / CANNOT DO',
        child: Column(
          children: [
            const _CapabilityRow(icon: Icons.check_circle_outline_rounded, color: _lime, text: 'Read visible text and numeric labels from the shared screen using on-device OCR.'),
            const SizedBox(height: 10),
            const _CapabilityRow(icon: Icons.remove_circle_outline_rounded, color: Color(0xFFFFC857), text: 'OCR may misread prices, OTC labels, chart text, or UI overlays. Verify values yourself.'),
            const SizedBox(height: 10),
            const _CapabilityRow(icon: Icons.block_rounded, color: Color(0xFFFF8588), text: 'No access to hidden Quotex data, account details, exact candles, or trade execution.'),
            const SizedBox(height: 10),
            const _CapabilityRow(icon: Icons.hourglass_empty_rounded, color: _muted, text: 'No directional signal unless candle direction can be validated. Current screen-text mode always returns WAIT.'),
          ],
        ),
      );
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

class _StateBadge extends StatelessWidget {
  const _StateBadge({required this.state});
  final ScreenCaptureState state;

  @override
  Widget build(BuildContext context) {
    final active = state == ScreenCaptureState.reading;
    final color = active ? _lime : state == ScreenCaptureState.error ? const Color(0xFFFF8588) : _muted;
    final label = switch (state) {
      ScreenCaptureState.stopped => 'STOPPED',
      ScreenCaptureState.requestingPermission => 'PERMISSION',
      ScreenCaptureState.waitingForChart => 'WAITING',
      ScreenCaptureState.reading => 'READING',
      ScreenCaptureState.error => 'ERROR',
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(color: color.withOpacity(0.08), borderRadius: BorderRadius.circular(20)),
      child: Row(
        children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(color: color, fontSize: 8, fontWeight: FontWeight.w800, letterSpacing: 0.5)),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(color: const Color(0xFF20291F), borderRadius: BorderRadius.circular(7)),
        child: Text(text, style: const TextStyle(color: Color(0xFFC0CFB6), fontSize: 11, fontWeight: FontWeight.w700)),
      );
}

class _CapabilityRow extends StatelessWidget {
  const _CapabilityRow({required this.icon, required this.color, required this.text});
  final IconData icon;
  final Color color;
  final String text;
  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 17),
          const SizedBox(width: 9),
          Expanded(child: Text(text, style: const TextStyle(color: _muted, fontSize: 11, height: 1.4))),
        ],
      );
}

String _formatTime(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}:${time.second.toString().padLeft(2, '0')}';
