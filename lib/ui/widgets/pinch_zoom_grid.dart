import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Smooth Google-Photos-style pinch-to-zoom grid (2 to 10 columns).
///
/// Uses raw pointer tracking in [Listener] so the inner [GridView] scroll
/// recognizer can NEVER steal a 2-finger pinch gesture.
class PinchZoomGrid extends StatefulWidget {
  const PinchZoomGrid({
    super.key,
    required this.columns,
    required this.onColumnsChanged,
    required this.child,
    this.onPinchingChanged,
    this.minColumns = 2,
    this.maxColumns = 10,
  });

  final int columns;
  final ValueChanged<int> onColumnsChanged;
  final ValueChanged<bool>? onPinchingChanged;
  final Widget child;
  final int minColumns;
  final int maxColumns;

  @override
  State<PinchZoomGrid> createState() => _PinchZoomGridState();
}

class _PinchZoomGridState extends State<PinchZoomGrid>
    with SingleTickerProviderStateMixin {
  final _pointers = <int, Offset>{};
  double? _startDistance;
  int _startColumns = 4;
  int _lastEmittedColumns = 4;
  double _visualScale = 1.0;
  var _isPinching = false;

  late final AnimationController _settleController;
  Animation<double>? _settleAnim;

  @override
  void initState() {
    super.initState();
    _lastEmittedColumns = widget.columns;
    _settleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 160),
    )..addListener(() {
        if (_settleAnim != null && mounted) {
          setState(() => _visualScale = _settleAnim!.value);
        }
      });
  }

  @override
  void didUpdateWidget(covariant PinchZoomGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isPinching) {
      _lastEmittedColumns = widget.columns;
    }
  }

  @override
  void dispose() {
    _settleController.dispose();
    super.dispose();
  }

  double _currentTwoFingerDistance() {
    final pts = _pointers.values.take(2).toList();
    return (pts[0] - pts[1]).distance;
  }

  void _setPinching(bool value) {
    if (_isPinching == value) return;
    _isPinching = value;
    widget.onPinchingChanged?.call(value);
  }

  void _onPointerDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.position;
    if (_pointers.length == 2) {
      _settleController.stop();
      _startDistance = _currentTwoFingerDistance().clamp(24.0, double.infinity);
      _startColumns = widget.columns;
      _lastEmittedColumns = widget.columns;
      _setPinching(true);
    }
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.position;
    if (!_isPinching || _pointers.length < 2 || _startDistance == null) return;

    final dist = _currentTwoFingerDistance();
    final scale = (dist / _startDistance!).clamp(0.2, 5.0);

    // Continuous column target: spreading fingers (scale > 1) -> fewer columns.
    final exactCols = (_startColumns / scale).clamp(
      widget.minColumns.toDouble(),
      widget.maxColumns.toDouble(),
    );
    final snapped = exactCols.round().clamp(
      widget.minColumns,
      widget.maxColumns,
    );

    if (snapped != _lastEmittedColumns) {
      _lastEmittedColumns = snapped;
      HapticFeedback.selectionClick();
      widget.onColumnsChanged(snapped);
    }

    // Subtle live visual scale between column snaps for fluid feedback.
    final residual = (snapped / exactCols).clamp(0.92, 1.08);
    if ((residual - _visualScale).abs() > 0.002) {
      setState(() => _visualScale = residual);
    }
  }

  void _onPointerEnd(int pointer) {
    _pointers.remove(pointer);
    if (_pointers.length < 2 && _isPinching) {
      _startDistance = null;
      _setPinching(false);
      if ((_visualScale - 1.0).abs() > 0.002) {
        _settleAnim = Tween<double>(begin: _visualScale, end: 1.0).animate(
          CurvedAnimation(parent: _settleController, curve: Curves.easeOut),
        );
        _settleController.forward(from: 0);
      } else {
        setState(() => _visualScale = 1.0);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: (e) => _onPointerEnd(e.pointer),
      onPointerCancel: (e) => _onPointerEnd(e.pointer),
      child: Transform.scale(
        scale: _visualScale,
        child: widget.child,
      ),
    );
  }
}
