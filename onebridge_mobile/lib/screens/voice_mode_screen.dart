import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onebridge_mobile/theme/onebridge_theme.dart';
import 'package:onebridge_mobile/widgets/acoustic_stage.dart';
import 'package:onebridge_mobile/widgets/confirmation_card.dart';
import 'package:onebridge_mobile/widgets/onebridge_orb.dart';
import 'package:onebridge_mobile/widgets/particle_sphere_orb.dart';

class VoiceModeViewState {
  final BeruOrbState orbState;
  final String liveTranscript;
  final String assistantReply;
  final String connectionStatus;
  final String languageLabel;
  final PendingConfirmationItem? pendingConfirm;

  const VoiceModeViewState({
    this.orbState = BeruOrbState.idle,
    this.liveTranscript = '',
    this.assistantReply = '',
    this.connectionStatus = 'offline',
    this.languageLabel = 'Auto (EN / HI / TE)',
    this.pendingConfirm,
  });

  VoiceModeViewState copyWith({
    BeruOrbState? orbState,
    String? liveTranscript,
    String? assistantReply,
    String? connectionStatus,
    String? languageLabel,
    PendingConfirmationItem? pendingConfirm,
    bool clearPendingConfirm = false,
  }) {
    return VoiceModeViewState(
      orbState: orbState ?? this.orbState,
      liveTranscript: liveTranscript ?? this.liveTranscript,
      assistantReply: assistantReply ?? this.assistantReply,
      connectionStatus: connectionStatus ?? this.connectionStatus,
      languageLabel: languageLabel ?? this.languageLabel,
      pendingConfirm:
          clearPendingConfirm ? null : (pendingConfirm ?? this.pendingConfirm),
    );
  }
}

/// Immersive full-screen Voice Mode route for OneBridge Mobile.
/// Supports Idle, Listening, Thinking, Speaking, Success (executing), Confirming,
/// Error, and Disabled states with swipe-down and close-button dismissal.
class VoiceModeScreen extends StatefulWidget {
  final ValueListenable<VoiceModeViewState> stateListenable;
  final VoidCallback onOrbTap;
  final ValueChanged<String> onSuggestionTap;
  final VoidCallback onConfirmPending;
  final VoidCallback onCancelPending;
  final VoidCallback onDismiss;

  const VoiceModeScreen({
    super.key,
    required this.stateListenable,
    required this.onOrbTap,
    required this.onSuggestionTap,
    required this.onConfirmPending,
    required this.onCancelPending,
    required this.onDismiss,
  });

  @override
  State<VoiceModeScreen> createState() => _VoiceModeScreenState();
}

class _VoiceModeScreenState extends State<VoiceModeScreen> {
  double _dragOffset = 0.0;
  bool _dismissing = false;

  static const List<String> _suggestions = [
    'Lock PC',
    'Read notifications',
    'Set volume to 50',
    'Take a screenshot',
  ];

  void _handleDismiss() {
    if (_dismissing) return;
    _dismissing = true;
    widget.onDismiss();
    if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  String _stateBadgeText(BeruOrbState s) {
    switch (s) {
      case BeruOrbState.idle:
        return 'Idle';
      case BeruOrbState.listening:
        return 'Listening';
      case BeruOrbState.transcribing:
      case BeruOrbState.thinking:
        return 'Thinking';
      case BeruOrbState.speaking:
        return 'Speaking';
      case BeruOrbState.executing:
        return 'Success';
      case BeruOrbState.confirming:
        return 'Confirmation';
      case BeruOrbState.error:
        return 'Error';
      case BeruOrbState.disabled:
        return 'Offline';
    }
  }

  String _stateHeadline(BeruOrbState s) {
    switch (s) {
      case BeruOrbState.idle:
        return 'How can I help?';
      case BeruOrbState.listening:
        return 'Listening...';
      case BeruOrbState.transcribing:
      case BeruOrbState.thinking:
        return 'Thinking...';
      case BeruOrbState.speaking:
        return 'Speaking...';
      case BeruOrbState.executing:
        return 'Done';
      case BeruOrbState.confirming:
        return 'Confirm action';
      case BeruOrbState.error:
        return "Didn't catch that";
      case BeruOrbState.disabled:
        return 'Hub disconnected';
    }
  }

  String _stateSubtitle(BeruOrbState s) {
    switch (s) {
      case BeruOrbState.idle:
        return 'Tap orb or pick a command';
      case BeruOrbState.listening:
        return 'English · Hindi · Telugu';
      case BeruOrbState.transcribing:
      case BeruOrbState.thinking:
      case BeruOrbState.speaking:
      case BeruOrbState.executing:
        return '';
      case BeruOrbState.confirming:
        return 'Confirm or say yes';
      case BeruOrbState.error:
        return 'Tap orb to retry';
      case BeruOrbState.disabled:
        return 'Hub offline';
    }
  }

  Color _stateTint(BeruPalette palette, BeruOrbState s) {
    switch (s) {
      case BeruOrbState.listening:
      case BeruOrbState.speaking:
      case BeruOrbState.confirming:
        return palette.amber;
      case BeruOrbState.executing:
        return palette.sage;
      case BeruOrbState.error:
        return palette.terracotta;
      case BeruOrbState.disabled:
        return palette.textMuted;
      default:
        return palette.accent;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = BeruPalette.of(context);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragUpdate: (details) {
        if (details.delta.dy > 0 || _dragOffset > 0) {
          setState(() {
            _dragOffset = (_dragOffset + details.delta.dy).clamp(0.0, 220.0);
          });
        }
      },
      onVerticalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0.0;
        if (v > 320.0 || _dragOffset > 95.0) {
          _handleDismiss();
        } else {
          setState(() => _dragOffset = 0.0);
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        transform: Matrix4.translationValues(0, _dragOffset * 0.45, 0),
        child: Scaffold(
          backgroundColor: palette.canvas,
          body: Container(
            width: double.infinity,
            height: double.infinity,
            decoration: palette.isDark
                ? BoxDecoration(color: palette.canvas)
                : BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0, -0.18),
                      radius: 0.95,
                      colors: [
                        palette.accent.withValues(alpha: 0.11),
                        palette.canvas,
                      ],
                    ),
                  ),
            child: SafeArea(
              child: ValueListenableBuilder<VoiceModeViewState>(
                valueListenable: widget.stateListenable,
                builder: (context, view, _) {
                  final statusColor = view.connectionStatus == 'connected'
                      ? palette.sage
                      : (view.connectionStatus == 'reconnecting'
                          ? palette.amber
                          : palette.terracotta);
                  final statusLabel = view.connectionStatus == 'connected'
                      ? 'Connected'
                      : (view.connectionStatus == 'reconnecting'
                          ? 'Reconnecting'
                          : 'Offline');
                  final badgeTint = _stateTint(palette, view.orbState);

                  return Column(
                    children: [
                      const SizedBox(height: 8),
                      Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: palette.border,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 12, 14, 6),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: palette.isDark
                                    ? palette.elevated
                                    : palette.surface,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: palette.isDark
                                      ? Colors.white.withValues(alpha: 0.18)
                                      : palette.border,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircleAvatar(
                                    radius: 4,
                                    backgroundColor: statusColor,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    statusLabel,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: palette.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: palette.isDark
                                    ? palette.elevated
                                    : palette.surface.withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: palette.isDark
                                      ? Colors.white.withValues(alpha: 0.16)
                                      : palette.border,
                                ),
                              ),
                              child: Text(
                                view.languageLabel,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: palette.textSecondary,
                                ),
                              ),
                            ),
                            const Spacer(),
                            Semantics(
                              button: true,
                              label: 'Close voice mode',
                              child: IconButton(
                                onPressed: _handleDismiss,
                                tooltip: 'Close Voice Mode',
                                style: IconButton.styleFrom(
                                  backgroundColor: palette.surface,
                                  side: BorderSide(color: palette.border),
                                ),
                                icon: Icon(
                                  Icons.close_rounded,
                                  color: palette.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 8),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 5),
                                decoration: BoxDecoration(
                                  color: badgeTint.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: badgeTint.withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Text(
                                  _stateBadgeText(view.orbState),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.4,
                                    color: palette.isDark
                                        ? palette.textPrimary
                                        : badgeTint,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              if (palette.isDark)
                                SizedBox(
                                  height: 228,
                                  child: Center(
                                    child: ParticleSphereOrb(
                                      key: const ValueKey(
                                          'voice_mode_particle_orb'),
                                      state: view.orbState,
                                      size: 210,
                                      liveText: view.liveTranscript,
                                      responseText: view.assistantReply,
                                      onTap: widget.onOrbTap,
                                    ),
                                  ),
                                )
                              else
                                AcousticStage(
                                  width: 320,
                                  height: 228,
                                  state: view.orbState,
                                  child: BeruOrb(
                                    state: view.orbState,
                                    size: 162,
                                    liveText: view.liveTranscript,
                                    responseText: view.assistantReply,
                                    onTap: widget.onOrbTap,
                                  ),
                                ),
                              const SizedBox(height: 8),
                              Text(
                                _stateHeadline(view.orbState),
                                textAlign: TextAlign.center,
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineMedium
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              if (_stateSubtitle(view.orbState).isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  _stateSubtitle(view.orbState),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: palette.textSecondary,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 20),
                              if (view.pendingConfirm != null)
                                ConfirmationCard(
                                  item: view.pendingConfirm!,
                                  onConfirm: widget.onConfirmPending,
                                  onCancel: widget.onCancelPending,
                                )
                              else
                                Container(
                                  width: double.infinity,
                                  constraints:
                                      const BoxConstraints(minHeight: 84),
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: palette.surface,
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(color: palette.border),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        view.orbState == BeruOrbState.listening
                                            ? 'LIVE TRANSCRIPT'
                                            : 'CONVERSATION',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.9,
                                          color: palette.textMuted,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        view.liveTranscript.isNotEmpty
                                            ? '"${view.liveTranscript}"'
                                            : (view.orbState ==
                                                    BeruOrbState.listening
                                                ? 'Listening for your voice...'
                                                : 'Your spoken command and reply appear here.'),
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: view.liveTranscript.isNotEmpty
                                              ? palette.textPrimary
                                              : palette.textSecondary,
                                          fontStyle:
                                              view.liveTranscript.isNotEmpty
                                                  ? FontStyle.normal
                                                  : FontStyle.italic,
                                        ),
                                      ),
                                      if (view.assistantReply.isNotEmpty) ...[
                                        const SizedBox(height: 10),
                                        Text(
                                          view.assistantReply,
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                            color: palette.textPrimary,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 40,
                        child: ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          scrollDirection: Axis.horizontal,
                          itemCount: _suggestions.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (context, idx) {
                            final phrase = _suggestions[idx];
                            return ActionChip(
                              backgroundColor: palette.surface,
                              side: BorderSide(color: palette.border),
                              label: Text(
                                phrase,
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              onPressed: () => widget.onSuggestionTap(phrase),
                            );
                          },
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 10, bottom: 14),
                        child: Text(
                          'Swipe down to close',
                          style: TextStyle(
                            fontSize: 11,
                            color: palette.textMuted,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
