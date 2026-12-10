import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Dark rounded bottom-sheet QR scanner + manual code fallback for pairing
/// this phone with OneBridge Desktop.
class PairDeviceSheet extends StatefulWidget {
  final Widget? scannerOverride;

  const PairDeviceSheet({super.key, this.scannerOverride});

  @override
  State<PairDeviceSheet> createState() => _PairDeviceSheetState();
}

class _PairDeviceSheetState extends State<PairDeviceSheet> {
  MobileScannerController? _controller;
  final TextEditingController _codeController = TextEditingController();
  bool _torchOn = false;
  bool _usePin = false;
  bool _handled = false;

  @override
  void initState() {
    super.initState();
    if (widget.scannerOverride == null) {
      _controller = MobileScannerController(
        formats: const [BarcodeFormat.qrCode],
      );
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    _codeController.dispose();
    super.dispose();
  }

  void _submitManualCode() {
    final code = _codeController.text.trim().toUpperCase();
    if (code.isNotEmpty) {
      Navigator.pop(context, code);
    } else {
      Navigator.pop(context);
    }
  }

  Widget _corner({
    double? top,
    double? right,
    double? bottom,
    double? left,
  }) {
    return Positioned(
      top: top,
      right: right,
      bottom: bottom,
      left: left,
      child: Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          border: Border(
            top: top != null
                ? const BorderSide(color: Colors.white, width: 3)
                : BorderSide.none,
            right: right != null
                ? const BorderSide(color: Colors.white, width: 3)
                : BorderSide.none,
            bottom: bottom != null
                ? const BorderSide(color: Colors.white, width: 3)
                : BorderSide.none,
            left: left != null
                ? const BorderSide(color: Colors.white, width: 3)
                : BorderSide.none,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final hasCode = _codeController.text.trim().isNotEmpty;

    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF161618),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(24, 12, 24, bottomInset + 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFF48484A),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Pair New Device',
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Scan QR code on your Windows PC or enter your pairing code.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF9E9EA4),
              fontSize: 13,
              height: 1.38,
            ),
          ),
          const SizedBox(height: 24),
          if (!_usePin)
            SizedBox(
              width: 240,
              height: 240,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Container(color: Colors.black),
                    widget.scannerOverride ??
                        MobileScanner(
                          controller: _controller,
                          onDetect: (capture) {
                            if (_handled) return;
                            for (final barcode in capture.barcodes) {
                              final raw = barcode.rawValue;
                              if (raw != null && raw.isNotEmpty) {
                                _handled = true;
                                Navigator.pop(context, raw);
                                return;
                              }
                            }
                          },
                        ),
                    _corner(top: 18, left: 18),
                    _corner(top: 18, right: 18),
                    _corner(bottom: 18, left: 18),
                    _corner(bottom: 18, right: 18),
                    Positioned(
                      top: 14,
                      right: 14,
                      child: IconButton(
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
                          _torchOn ? Icons.flash_on : Icons.flash_off,
                          size: 20,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            Container(
              width: 240,
              height: 240,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFF202024),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: const Color(0xFF34343A)),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text(
                    'PAIRING CODE',
                    style: TextStyle(
                      color: Color(0xFF9E9EA4),
                      fontSize: 10,
                      letterSpacing: 1.4,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _codeController,
                    autofocus: true,
                    textAlign: TextAlign.center,
                    textCapitalization: TextCapitalization.characters,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      letterSpacing: 3,
                      fontWeight: FontWeight.w700,
                    ),
                    decoration: InputDecoration(
                      hintText: 'A1B2C3',
                      hintStyle: const TextStyle(color: Color(0xFF636366)),
                      filled: true,
                      fillColor: const Color(0xFF161618),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: Color(0xFF3A3A40)),
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _submitManualCode(),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 14),
          TextButton(
            onPressed: () => setState(() => _usePin = !_usePin),
            child: Text(
              _usePin
                  ? 'Scan QR code instead'
                  : 'Having trouble? Enter pairing code',
              style: const TextStyle(
                color: Color(0xFF4E94F8),
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(28),
                ),
                elevation: 0,
              ),
              onPressed: _usePin && hasCode
                  ? _submitManualCode
                  : () => Navigator.pop(context),
              child: Text(
                _usePin && hasCode ? 'Pair' : 'Done',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
