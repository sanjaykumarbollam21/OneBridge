import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:onebridge_mobile/theme/onebridge_theme.dart';
import 'package:onebridge_mobile/widgets/onebridge_loaders.dart';

String maskPhoneLast4(String raw) {
  final digits = raw.replaceAll(RegExp(r'\D'), '');
  if (digits.length >= 4) {
    return digits.substring(digits.length - 4);
  }
  return digits.isEmpty ? 'unknown' : digits;
}

class PendingConfirmationItem {
  final String confirmationId;
  final String skill;
  final String level; // "soft" | "hard"
  final String target;
  final Map<String, dynamic> params;
  final String prompt;

  const PendingConfirmationItem({
    required this.confirmationId,
    required this.skill,
    required this.level,
    required this.target,
    required this.params,
    required this.prompt,
  });
}

/// Soft (3s undo countdown) and Hard (Read-Back modal) confirmation card per UX_SPEC.md.
class ConfirmationCard extends StatefulWidget {
  final PendingConfirmationItem item;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  const ConfirmationCard({
    super.key,
    required this.item,
    required this.onConfirm,
    required this.onCancel,
  });

  @override
  State<ConfirmationCard> createState() => _ConfirmationCardState();
}

class _ConfirmationCardState extends State<ConfirmationCard> {
  Timer? _softTimer;
  int _remainingMs = 3000;
  bool _acted = false;

  @override
  void initState() {
    super.initState();
    if (widget.item.level == 'soft') {
      _softTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
        if (!mounted || _acted) {
          timer.cancel();
          return;
        }
        setState(() {
          _remainingMs -= 100;
        });
        if (_remainingMs <= 0) {
          timer.cancel();
          _acted = true;
          widget.onConfirm();
        }
      });
    }
  }

  @override
  void dispose() {
    _softTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = BeruPalette.of(context);
    final item = widget.item;
    final isSms = item.skill == 'send_sms';
    final isSoft = item.level == 'soft';

    final recipientLabel = (item.params['recipient_label'] ??
            item.params['recipient'] ??
            'Contact')
        .toString();
    final numberRaw =
        (item.params['number'] ?? item.params['recipient'] ?? '').toString();
    final last4 = maskPhoneLast4(numberRaw);
    final bodyText =
        (item.params['text'] ?? item.params['message'] ?? '').toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.amber, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isSms ? Icons.sms_outlined : Icons.verified_user_outlined,
                color: palette.amber,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isSms
                      ? 'CONFIRM OUTGOING SMS'
                      : (isSoft
                          ? 'SOFT CONFIRMATION (3s)'
                          : 'CONFIRMATION REQUIRED'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: palette.amber,
                  ),
                ),
              ),
              if (isSoft)
                BeruCountdownRing(
                  progress: _remainingMs / 3000.0,
                  remainingSeconds: (_remainingMs / 1000.0).ceil().clamp(0, 3),
                  onCancel: () {
                    _acted = true;
                    _softTimer?.cancel();
                    widget.onCancel();
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (isSms) ...[
            Text(
              'Recipient: $recipientLabel ••••• $last4',
              style: TextStyle(
                  fontWeight: FontWeight.w700, color: palette.textPrimary),
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: palette.elevated,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: palette.border),
              ),
              child: Text(
                '"$bodyText"',
                style: TextStyle(
                    color: palette.textPrimary, fontStyle: FontStyle.italic),
              ),
            ),
            const SizedBox(height: 8),
          ],
          Text(
            item.prompt,
            style: TextStyle(fontSize: 13, color: palette.textSecondary),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    _acted = true;
                    _softTimer?.cancel();
                    widget.onCancel();
                  },
                  child: Text(isSoft ? 'Undo' : 'Cancel'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: () {
                    _acted = true;
                    _softTimer?.cancel();
                    widget.onConfirm();
                  },
                  child: Text(isSms ? 'Send SMS' : 'Confirm'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
