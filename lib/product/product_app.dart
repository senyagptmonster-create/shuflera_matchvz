import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/brand.dart';
import '../app/store.dart';
import '../app/theme.dart';

/// Breathing coach. One circle that grows and shrinks — you follow it with
/// your breath and never read a number.
class ProductApp extends StatefulWidget {
  const ProductApp({super.key});

  @override
  State<ProductApp> createState() => _ProductAppState();
}

class _Pattern {
  final String id;
  final String name;
  final String note;
  final int inhale;
  final int hold;
  final int exhale;
  final int holdOut;

  const _Pattern(
    this.id,
    this.name,
    this.note,
    this.inhale,
    this.hold,
    this.exhale,
    this.holdOut,
  );

  int get cycle => inhale + hold + exhale + holdOut;
}

const _patterns = <_Pattern>[
  _Pattern('box', 'Box', 'Even on all four sides', 4, 4, 4, 4),
  _Pattern('calm', '4-7-8', 'Long exhale to settle down', 4, 7, 8, 0),
  _Pattern('focus', 'Coherent', 'Five and five, steady', 5, 0, 5, 0),
  _Pattern('reset', 'Long Exhale', 'Twice out what you took in', 4, 0, 8, 0),
];

enum _Phase { inhale, hold, exhale, holdOut }

class _ProductAppState extends State<ProductApp>
    with SingleTickerProviderStateMixin {
  static const _kPattern = 'br_pattern';
  static const _kSessions = 'br_sessions';
  static const _kMinutes = 'br_minutes';

  _Pattern _pattern = _patterns.first;
  int _sessions = 0;
  int _totalSeconds = 0;
  bool _ready = false;

  Timer? _ticker;
  int _elapsed = 0;
  _Phase _phase = _Phase.inhale;
  int _phaseLeft = 0;

  late final AnimationController _breath;

  @override
  void initState() {
    super.initState();
    _breath = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
      lowerBound: 0.35,
      upperBound: 1.0,
      value: 0.35,
    );
    _restore();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _breath.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    final id = await Store.getStringSet(_kPattern);
    final sessions = await Store.getInt(_kSessions);
    final minutes = await Store.getInt(_kMinutes);
    if (!mounted) return;
    setState(() {
      if (id.isNotEmpty) {
        _pattern = _patterns.firstWhere(
          (p) => p.id == id.first,
          orElse: () => _patterns.first,
        );
      }
      _sessions = sessions;
      _totalSeconds = minutes;
      _ready = true;
    });
  }

  bool get _running => _ticker != null;

  void _start() {
    setState(() {
      _elapsed = 0;
      _phase = _Phase.inhale;
      _phaseLeft = _pattern.inhale;
    });
    _driveAnimation();
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    setState(() {});
  }

  Future<void> _stop() async {
    _ticker?.cancel();
    _ticker = null;
    _breath.stop();

    // Засчитываем только осмысленные сессии, случайный тап не считается
    if (_elapsed >= 30) {
      final sessions = _sessions + 1;
      final total = _totalSeconds + _elapsed;
      await Store.setInt(_kSessions, sessions);
      await Store.setInt(_kMinutes, total);
      if (!mounted) return;
      setState(() {
        _sessions = sessions;
        _totalSeconds = total;
      });
    }
    if (mounted) setState(() {});
  }

  void _tick() {
    if (!mounted) return;
    setState(() {
      _elapsed++;
      if (_phaseLeft > 1) {
        _phaseLeft--;
        return;
      }
      _advancePhase();
    });
    HapticFeedback.selectionClick();
    _driveAnimation();
  }

  void _advancePhase() {
    // Фазы нулевой длины пропускаем — иначе счётчик застревает на них
    var next = _phase;
    var guard = 0;
    do {
      next = switch (next) {
        _Phase.inhale => _Phase.hold,
        _Phase.hold => _Phase.exhale,
        _Phase.exhale => _Phase.holdOut,
        _Phase.holdOut => _Phase.inhale,
      };
      guard++;
    } while (_lengthOf(next) == 0 && guard < 8);

    _phase = next;
    _phaseLeft = _lengthOf(next);
  }

  int _lengthOf(_Phase p) => switch (p) {
    _Phase.inhale => _pattern.inhale,
    _Phase.hold => _pattern.hold,
    _Phase.exhale => _pattern.exhale,
    _Phase.holdOut => _pattern.holdOut,
  };

  void _driveAnimation() {
    final seconds = _lengthOf(_phase);
    if (seconds <= 0) return;
    _breath.duration = Duration(seconds: seconds);
    switch (_phase) {
      case _Phase.inhale:
        _breath.forward(from: _breath.value);
      case _Phase.exhale:
        _breath.reverse(from: _breath.value);
      case _Phase.hold:
      case _Phase.holdOut:
        _breath.stop();
    }
  }

  String get _phaseLabel => switch (_phase) {
    _Phase.inhale => 'BREATHE IN',
    _Phase.hold => 'HOLD',
    _Phase.exhale => 'BREATHE OUT',
    _Phase.holdOut => 'HOLD',
  };

  Future<void> _pick(_Pattern p) async {
    if (_running) return;
    setState(() => _pattern = p);
    await Store.setStringSet(_kPattern, {p.id});
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return Scaffold(
        backgroundColor: cBg,
        body: Center(child: CircularProgressIndicator(color: cAccent)),
      );
    }

    return Scaffold(
      backgroundColor: cBg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      kProductTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.display(24),
                    ),
                  ),
                  if (_running)
                    Text(
                      _clock(_elapsed),
                      style: AppTheme.text(
                        14,
                        color: cAlt,
                        weight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _running ? _stop : _start,
                child: Center(
                  child: AnimatedBuilder(
                    animation: _breath,
                    builder: (context, _) => CustomPaint(
                      size: const Size.square(260),
                      painter: _BreathPainter(
                        scale: _breath.value,
                        ring: cAlt,
                        track: AppTheme.border,
                      ),
                      child: SizedBox(
                        width: 260,
                        height: 260,
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _running ? _phaseLabel : 'TAP TO START',
                                style: AppTheme.text(
                                  13,
                                  color: cAlt,
                                  weight: FontWeight.w700,
                                  spacing: 2,
                                ),
                              ),
                              if (_running) ...[
                                const SizedBox(height: 8),
                                Text(
                                  '$_phaseLeft',
                                  style: TextStyle(
                                    fontFamily: kDisplayFont,
                                    fontSize: 54,
                                    height: 1.0,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            _patternRow(),
            _stats(),
          ],
        ),
      ),
    );
  }

  String _clock(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Widget _patternRow() {
    return SizedBox(
      height: 78,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        itemCount: _patterns.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, i) {
          final p = _patterns[i];
          final selected = p.id == _pattern.id;
          return GestureDetector(
            onTap: () => _pick(p),
            child: Container(
              width: 132,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: AppTheme.radiusOf(0.7),
                color: selected
                    ? cAlt.withValues(alpha: 0.16)
                    : Colors.transparent,
                border: Border.all(
                  color: selected ? cAlt : AppTheme.border,
                  width: selected ? 1.6 : 1.1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.text(
                      15,
                      weight: FontWeight.w700,
                      color: selected ? cAlt : AppTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    p.note,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.text(
                      11,
                      color: AppTheme.textMuted,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _stats() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppTheme.border)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _stat('SESSIONS', '$_sessions'),
          _stat('MINUTES', '${_totalSeconds ~/ 60}'),
          _stat('CYCLE', '${_pattern.cycle}s'),
        ],
      ),
    );
  }

  Widget _stat(String label, String value) {
    return Flexible(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                fontFamily: kDisplayFont,
                fontSize: 22,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.text(10, color: AppTheme.textMuted, spacing: 1.4),
          ),
        ],
      ),
    );
  }
}

class _BreathPainter extends CustomPainter {
  final double scale;
  final Color ring;
  final Color track;

  const _BreathPainter({
    required this.scale,
    required this.ring,
    required this.track,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width / 2, size.height / 2);
    final maxRadius = math.min(size.width, size.height) / 2 - 6;

    canvas.drawCircle(
      centre,
      maxRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = track,
    );

    final r = maxRadius * scale;
    canvas.drawCircle(centre, r, Paint()..color = ring.withValues(alpha: 0.16));
    canvas.drawCircle(
      centre,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = ring,
    );
  }

  @override
  bool shouldRepaint(covariant _BreathPainter old) =>
      old.scale != scale || old.ring != ring || old.track != track;
}
