import 'dart:async';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:onebridge_mobile/services/native_bridge.dart';
import 'package:onebridge_mobile/theme/onebridge_theme.dart';
import 'package:onebridge_mobile/widgets/onebridge_loaders.dart';

/// Live pairing lifecycle states rendered in the status area of [PairingScannerScreen].
enum PairingScanState {
  idle,
  detected,
  success,
  invalidQr,
  networkError,
  expiredCode,
  alreadyPaired,
}

/// Outcome returned by [PairingScannerScreen.onSubmitPairing].
class PairingAttemptResult {
  final PairingScanState status;
  final String? detail;

  const PairingAttemptResult._(this.status, [this.detail]);

  const PairingAttemptResult.success([String? detail])
      : this._(PairingScanState.success, detail);

  const PairingAttemptResult.invalidQr([String? detail])
      : this._(PairingScanState.invalidQr, detail);

  const PairingAttemptResult.networkError([String? detail])
      : this._(PairingScanState.networkError, detail);

  const PairingAttemptResult.expiredCode([String? detail])
      : this._(PairingScanState.expiredCode, detail);

  const PairingAttemptResult.alreadyPaired([String? detail])
      : this._(PairingScanState.alreadyPaired, detail);
}

/// Focused full-screen QR scanner and manual pairing code screen for OneBridge.
class PairingScannerScreen extends StatefulWidget {
  final BeruNativeBridgeService? nativeBridge;

  /// When provided, scanned QR payloads and manual codes are submitted directly
  /// while this screen displays connection progress, error states, or success
  /// before navigating back. When omitted, the raw scanned payload is popped.
  final Future<PairingAttemptResult> Function(String payload)? onSubmitPairing;

  /// Test/preview override replacing [MobileScanner].
  final Widget? scannerOverride;

  /// Test builder receiving the scan callback so tests can simulate QR reads.
  final Widget Function(Future<void> Function(String raw) onSimulatedDetect)?
      scannerBuilder;

  /// Optional test override to bypass native runtime camera permission queries.
  final bool? initialCameraPermissionGranted;

  /// Delay before navigating back after a successful pairing confirmation.
  final Duration successAutoPopDelay;

  /// Computes the active QR scan frame rectangle inside [stageSize], ensuring
  /// visual brackets and [MobileScanner.scanWindow] share exact coordinates
  /// with minimal wasted preview area around the frame.
  static Rect computeScanWindowRect(Size stageSize) {
    final windowSide = (stageSize.shortestSide * 0.88).clamp(192.0, 286.0);
    return Rect.fromCenter(
      center: Offset(stageSize.width / 2, stageSize.height / 2),
      width: windowSide,
      height: windowSide,
    );
  }

  /// Opacity for the dimmed matte scrim outside the active QR scan cutout.
  static double scanScrimOpacity({required bool isDark}) =>
      isDark ? 0.86 : 0.82;

  const PairingScannerScreen({
    super.key,
    this.nativeBridge,
    this.onSubmitPairing,
    this.scannerOverride,
    this.scannerBuilder,
    this.initialCameraPermissionGranted,
    this.successAutoPopDelay = const Duration(milliseconds: 950),
  });

  @override
  State<PairingScannerScreen> createState() => _PairingScannerScreenState();
}

class _PairingScannerScreenState extends State<PairingScannerScreen> {
  MobileScannerController? _controller;
  final TextEditingController _codeController = TextEditingController();

  late final BeruNativeBridgeService _bridge;
  bool _checkingPermission = true;
  bool _cameraGranted = false;
  bool _torchOn = false;
  bool _manualMode = false;
  bool _busy = false;
  PairingScanState _scanState = PairingScanState.idle;
  String? _statusDetail;
  Timer? _autoPopTimer;

  bool get _hasTestScanner =>
      widget.scannerOverride != null || widget.scannerBuilder != null;

  @override
  void initState() {
    super.initState();
    _bridge = widget.nativeBridge ?? BeruNativeBridgeService();
    _initCameraPermissionOnOpen();
  }

  Future<void> _initCameraPermissionOnOpen() async {
    if (widget.initialCameraPermissionGranted != null) {
      _applyPermissionResult(widget.initialCameraPermissionGranted!);
      return;
    }
    if (_hasTestScanner) {
      _applyPermissionResult(true);
      return;
    }
    final granted = await _bridge.requestCameraPermission();
    _applyPermissionResult(granted);
  }

  void _applyPermissionResult(bool granted) {
    if (!mounted) return;
    if (granted && !_hasTestScanner && _controller == null) {
      _controller = MobileScannerController(
        formats: const [BarcodeFormat.qrCode],
      );
    }
    setState(() {
      _checkingPermission = false;
      _cameraGranted = granted;
    });
  }

  Future<void> _retryCameraPermission() async {
    setState(() => _checkingPermission = true);
    final granted = await _bridge.requestCameraPermission();
    _applyPermissionResult(granted);
  }

  @override
  void dispose() {
    _autoPopTimer?.cancel();
    _controller?.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _handlePayload(String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || _busy || _scanState == PairingScanState.success) {
      return;
    }

    if (widget.onSubmitPairing == null) {
      _busy = true;
      setState(() {
        _scanState = PairingScanState.detected;
        _statusDetail = null;
      });
      if (mounted) {
        Navigator.of(context).pop(trimmed);
      }
      return;
    }

    setState(() {
      _busy = true;
      _scanState = PairingScanState.detected;
      _statusDetail = null;
    });

    PairingAttemptResult result;
    try {
      result = await widget.onSubmitPairing!(trimmed);
    } catch (_) {
      result = const PairingAttemptResult.networkError();
    }

    if (!mounted) return;

    setState(() {
      _busy = false;
      _scanState = result.status;
      _statusDetail = result.detail;
    });

    if (result.status == PairingScanState.success) {
      _autoPopTimer?.cancel();
      _autoPopTimer = Timer(widget.successAutoPopDelay, () {
        if (mounted) {
          Navigator.of(context).maybePop(true);
        }
      });
    }
  }

  void _resetToIdle() {
    if (_busy) return;
    setState(() {
      _scanState = PairingScanState.idle;
      _statusDetail = null;
    });
  }

  void _toggleManualMode() {
    if (_busy) return;
    setState(() {
      _manualMode = !_manualMode;
      if (_scanState != PairingScanState.success) {
        _scanState = PairingScanState.idle;
        _statusDetail = null;
      }
    });
  }

  void _submitManualCode() {
    final code = _codeController.text.trim().toUpperCase();
    if (code.isEmpty) return;
    _handlePayload(code);
  }

  Color _frameAccentColor(BeruPalette palette) {
    switch (_scanState) {
      case PairingScanState.detected:
      case PairingScanState.success:
      case PairingScanState.alreadyPaired:
        return palette.sage;
      case PairingScanState.invalidQr:
      case PairingScanState.networkError:
      case PairingScanState.expiredCode:
        return palette.terracotta;
      case PairingScanState.idle:
        return palette.accent;
    }
  }

  String _statusHeadline() {
    switch (_scanState) {
      case PairingScanState.idle:
        return 'Looking for QR code…';
      case PairingScanState.detected:
        return 'QR detected – connecting…';
      case PairingScanState.success:
        return 'Paired successfully';
      case PairingScanState.invalidQr:
        return 'Invalid QR';
      case PairingScanState.networkError:
        return 'Network error';
      case PairingScanState.expiredCode:
        return 'Code expired – generate a new one on PC';
      case PairingScanState.alreadyPaired:
        return 'Already paired';
    }
  }

  bool get _isErrorState =>
      _scanState == PairingScanState.invalidQr ||
      _scanState == PairingScanState.networkError ||
      _scanState == PairingScanState.expiredCode;

  @override
  Widget build(BuildContext context) {
    final palette = BeruPalette.of(context);
    final hasCode = _codeController.text.trim().isNotEmpty;

    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(
        backgroundColor: palette.canvas,
        foregroundColor: palette.textPrimary,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text(
          'Pair device',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        centerTitle: false,
        actions: [
          if (!_manualMode && _cameraGranted && !_checkingPermission)
            IconButton(
              tooltip: 'Toggle flash',
              onPressed: () async {
                try {
                  await _controller?.toggleTorch();
                } catch (_) {}
                if (mounted) {
                  setState(() => _torchOn = !_torchOn);
                }
              },
              icon: Icon(
                _torchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                color: _torchOn ? palette.accent : palette.textSecondary,
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final viewportHeight = constraints.maxHeight;
            final maxStageWidth = (constraints.maxWidth - 48).clamp(220.0, 316.0);
            final maxStageHeight = (viewportHeight * 0.46).clamp(220.0, 316.0);
            final stageSide = math.min(maxStageWidth, maxStageHeight);

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: viewportHeight - 28,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      children: [
                        if (_manualMode)
                          ConstrainedBox(
                            constraints: BoxConstraints(minHeight: stageSide),
                            child: SizedBox(
                              width: double.infinity,
                              child: _buildManualCodeCard(palette, hasCode),
                            ),
                          )
                        else if (!_cameraGranted && !_checkingPermission)
                          ConstrainedBox(
                            constraints: BoxConstraints(minHeight: stageSide),
                            child: SizedBox(
                              width: double.infinity,
                              child: _buildCameraStage(palette),
                            ),
                          )
                        else
                          Center(
                            child: SizedBox(
                              key: const ValueKey('pairing_camera_stage'),
                              width: stageSide,
                              height: stageSide,
                              child: _buildCameraStage(palette),
                            ),
                          ),
                        const SizedBox(height: 22),
                        Text(
                          _manualMode
                              ? 'Enter pairing code'
                              : 'Scan the QR code on your PC',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 19,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Open OneBridge on your Windows PC and show the pairing QR',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 13.5,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 18),
                        _buildStatusCard(palette),
                        const SizedBox(height: 10),
                        TextButton(
                          onPressed: _busy ? null : _toggleManualMode,
                          child: Text(
                            _manualMode
                                ? 'Scan QR code instead'
                                : 'Enter code instead',
                            style: TextStyle(
                              color: palette.accent,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.wifi_rounded,
                            size: 15,
                            color: palette.textMuted,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Both devices must be on the same Wi-Fi network',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: palette.textMuted,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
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
  }

  Widget _buildCameraStage(BeruPalette palette) {
    final frameColor = _frameAccentColor(palette);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      decoration: BoxDecoration(
        color: palette.isDark ? const Color(0xFF0A0A0A) : const Color(0xFF1C1714),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: _scanState == PairingScanState.idle
              ? palette.border
              : frameColor.withValues(alpha: 0.7),
          width: 1.5,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22.5),
        child: _checkingPermission
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const BeruEmberSpinner(size: 26),
                    const SizedBox(height: 12),
                    Text(
                      'Preparing camera…',
                      style: TextStyle(
                        color: palette.isDark
                            ? palette.textSecondary
                            : const Color(0xFFE7DDD2),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              )
            : (!_cameraGranted
                ? _buildPermissionPromptCard(palette)
                : LayoutBuilder(
                    builder: (context, stageConstraints) {
                      final scanRect = PairingScannerScreen.computeScanWindowRect(
                        stageConstraints.biggest,
                      );
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          if (widget.scannerBuilder != null)
                            widget.scannerBuilder!(_handlePayload)
                          else if (widget.scannerOverride != null)
                            widget.scannerOverride!
                          else
                            MobileScanner(
                              controller: _controller,
                              fit: BoxFit.cover,
                              scanWindow: scanRect,
                              onDetect: (capture) {
                                if (_busy ||
                                    _scanState == PairingScanState.success) {
                                  return;
                                }
                                for (final barcode in capture.barcodes) {
                                  final raw = barcode.rawValue;
                                  if (raw != null && raw.isNotEmpty) {
                                    _handlePayload(raw);
                                    return;
                                  }
                                }
                              },
                            ),
                          IgnorePointer(
                            child: CustomPaint(
                              key: const ValueKey('pairing_scan_overlay'),
                              painter: _ScanFramePainter(
                                scanRect: scanRect,
                                bracketColor: frameColor,
                                scrimColor: Colors.black.withValues(
                                  alpha: PairingScannerScreen.scanScrimOpacity(
                                    isDark: palette.isDark,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (_scanState == PairingScanState.detected)
                            Center(
                              child: Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.62),
                                  shape: BoxShape.circle,
                                ),
                                child: const BeruEmberSpinner(
                                  size: 26,
                                ),
                              ),
                            ),
                          if (_scanState == PairingScanState.success)
                            Center(
                              child: Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.68),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.check_circle_rounded,
                                  size: 40,
                                  color: palette.sage,
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  )),
      ),
    );
  }

  Widget _buildPermissionPromptCard(BeruPalette palette) {
    return Container(
      color: palette.surface,
      padding: const EdgeInsets.all(18),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: palette.elevated,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.camera_alt_outlined,
                color: palette.accent,
                size: 22,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Camera access needed',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Allow camera access to scan the QR code shown on OneBridge Desktop.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 13,
                height: 1.38,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                ElevatedButton(
                  onPressed: _retryCameraPermission,
                  child: const Text('Allow camera'),
                ),
                OutlinedButton(
                  onPressed: _bridge.openAppSettings,
                  child: const Text('Open settings'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildManualCodeCard(BeruPalette palette, bool hasCode) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: palette.border, width: 1.2),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '6-CHARACTER CODE',
            style: TextStyle(
              color: palette.textMuted,
              fontSize: 11,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _codeController,
            autofocus: true,
            enabled: !_busy,
            textAlign: TextAlign.center,
            textCapitalization: TextCapitalization.characters,
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 22,
              letterSpacing: 4,
              fontWeight: FontWeight.w700,
            ),
            decoration: const InputDecoration(
              hintText: 'A1B2C3',
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submitManualCode(),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: (hasCode && !_busy) ? _submitManualCode : null,
              child: _busy
                  ? const BeruEmberSpinner(size: 18)
                  : const Text('Connect'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusCard(BeruPalette palette) {
    final accent = _frameAccentColor(palette);

    Widget leading;
    switch (_scanState) {
      case PairingScanState.idle:
        leading = Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: palette.accent,
            shape: BoxShape.circle,
          ),
        );
      case PairingScanState.detected:
        leading = const BeruEmberSpinner(size: 16);
      case PairingScanState.success:
      case PairingScanState.alreadyPaired:
        leading = Icon(
          Icons.check_circle_rounded,
          size: 18,
          color: palette.sage,
        );
      case PairingScanState.networkError:
        leading = Icon(
          Icons.wifi_off_rounded,
          size: 18,
          color: palette.terracotta,
        );
      case PairingScanState.expiredCode:
        leading = Icon(
          Icons.schedule_rounded,
          size: 18,
          color: palette.terracotta,
        );
      case PairingScanState.invalidQr:
        leading = Icon(
          Icons.error_outline_rounded,
          size: 18,
          color: palette.terracotta,
        );
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: BoxDecoration(
        color: _isErrorState
            ? palette.terracotta.withValues(alpha: 0.08)
            : (_scanState == PairingScanState.success
                ? palette.sage.withValues(alpha: 0.1)
                : palette.surface),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _scanState == PairingScanState.idle
              ? palette.border
              : accent.withValues(alpha: 0.55),
        ),
      ),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _statusHeadline(),
                  style: TextStyle(
                    color: _isErrorState
                        ? palette.terracotta
                        : palette.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (_statusDetail != null && _statusDetail!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    _statusDetail!,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (_isErrorState || _scanState == PairingScanState.alreadyPaired)
            TextButton(
              onPressed: _scanState == PairingScanState.alreadyPaired
                  ? () => Navigator.of(context).maybePop(false)
                  : _resetToIdle,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              ),
              child: Text(
                _scanState == PairingScanState.alreadyPaired
                    ? 'Done'
                    : 'Scan again',
                style: TextStyle(
                  color: palette.accent,
                  fontWeight: FontWeight.w600,
                  fontSize: 12.5,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ScanFramePainter extends CustomPainter {
  final Rect scanRect;
  final Color bracketColor;
  final Color scrimColor;

  const _ScanFramePainter({
    required this.scanRect,
    required this.bracketColor,
    required this.scrimColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final frameRect = scanRect;
    final windowRRect = RRect.fromRectAndRadius(
      frameRect,
      const Radius.circular(18),
    );

    final overlayPath = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(windowRRect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(overlayPath, Paint()..color = scrimColor);

    final borderPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawRRect(windowRRect, borderPaint);

    final bracketPaint = Paint()
      ..color = bracketColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.4
      ..strokeCap = StrokeCap.round;

    const cornerRadius = 18.0;
    const arm = 32.0;

    // Top-left
    canvas.drawPath(
      Path()
        ..moveTo(frameRect.left, frameRect.top + arm)
        ..lineTo(frameRect.left, frameRect.top + cornerRadius)
        ..quadraticBezierTo(frameRect.left, frameRect.top,
            frameRect.left + cornerRadius, frameRect.top)
        ..lineTo(frameRect.left + arm, frameRect.top),
      bracketPaint,
    );

    // Top-right
    canvas.drawPath(
      Path()
        ..moveTo(frameRect.right - arm, frameRect.top)
        ..lineTo(frameRect.right - cornerRadius, frameRect.top)
        ..quadraticBezierTo(frameRect.right, frameRect.top, frameRect.right,
            frameRect.top + cornerRadius)
        ..lineTo(frameRect.right, frameRect.top + arm),
      bracketPaint,
    );

    // Bottom-right
    canvas.drawPath(
      Path()
        ..moveTo(frameRect.right, frameRect.bottom - arm)
        ..lineTo(frameRect.right, frameRect.bottom - cornerRadius)
        ..quadraticBezierTo(frameRect.right, frameRect.bottom,
            frameRect.right - cornerRadius, frameRect.bottom)
        ..lineTo(frameRect.right - arm, frameRect.bottom),
      bracketPaint,
    );

    // Bottom-left
    canvas.drawPath(
      Path()
        ..moveTo(frameRect.left + arm, frameRect.bottom)
        ..lineTo(frameRect.left + cornerRadius, frameRect.bottom)
        ..quadraticBezierTo(frameRect.left, frameRect.bottom, frameRect.left,
            frameRect.bottom - cornerRadius)
        ..lineTo(frameRect.left, frameRect.bottom - arm),
      bracketPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ScanFramePainter oldDelegate) {
    return oldDelegate.scanRect != scanRect ||
        oldDelegate.bracketColor != bracketColor ||
        oldDelegate.scrimColor != scrimColor;
  }
}
