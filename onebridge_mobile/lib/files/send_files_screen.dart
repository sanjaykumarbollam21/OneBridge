import 'package:material_ui/material_ui.dart';
import 'package:onebridge_mobile/theme/onebridge_theme.dart';

enum SendFileStage { preparing, sending, sent, failed }

/// Phone-Link-inspired "Send files" handoff screen shown while streaming an
/// image or file from Android to Windows PC over the local OneBridge Hub.
class SendFilesScreen extends StatefulWidget {
  final String targetDeviceName;
  final String fileName;
  final bool pcOnline;
  final Future<void> Function(void Function(double progress) onProgress)
      performUpload;

  const SendFilesScreen({
    super.key,
    required this.targetDeviceName,
    required this.fileName,
    required this.pcOnline,
    required this.performUpload,
  });

  @override
  State<SendFilesScreen> createState() => _SendFilesScreenState();
}

class _SendFilesScreenState extends State<SendFilesScreen> {
  SendFileStage _stage = SendFileStage.preparing;
  double _progress = 0.0;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _startUpload();
  }

  Future<void> _startUpload() async {
    setState(() {
      _stage = SendFileStage.preparing;
      _progress = 0.0;
      _errorMessage = null;
    });

    try {
      await widget.performUpload((p) {
        if (!mounted) return;
        setState(() {
          _stage = p > 0.05 ? SendFileStage.sending : SendFileStage.preparing;
          _progress = p.clamp(0.0, 1.0);
        });
      });
      if (!mounted) return;
      setState(() {
        _stage = SendFileStage.sent;
        _progress = 1.0;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = SendFileStage.failed;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _showHelpSheet(BeruPalette palette) {
    showModalBottomSheet(
      context: context,
      backgroundColor: palette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('More about file sharing',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            Text(
              '1. Make sure your phone and Windows PC are connected to the same local Wi-Fi network.\n'
              '2. Open OneBridge Desktop on your PC and check that its status shows Connected.\n'
              '3. Files stay encrypted and SHA-256 verified on your local Hub.',
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 13,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Got it'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = BeruPalette.of(context);
    final pct = (_progress * 100).round();

    String statusLine;
    String subtitleLine;
    if (_stage == SendFileStage.preparing) {
      statusLine = 'Preparing to send...';
      subtitleLine = 'Stay on this page and make sure your PC is unlocked';
    } else if (_stage == SendFileStage.sending) {
      statusLine = 'Sending ${widget.fileName}... $pct%';
      subtitleLine = 'Stay on this page and make sure your PC is unlocked';
    } else if (_stage == SendFileStage.sent) {
      statusLine = widget.pcOnline
          ? 'Sent ${widget.fileName}!'
          : 'Queued ${widget.fileName} on Hub';
      subtitleLine = widget.pcOnline
          ? 'SHA-256 verified and delivered to ${widget.targetDeviceName}'
          : 'Will deliver automatically when ${widget.targetDeviceName} comes online';
    } else {
      statusLine = 'Could not send ${widget.fileName}';
      subtitleLine = _errorMessage ?? 'Check Hub connection and try again.';
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Send files')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'My devices',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: palette.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: palette.border),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 82,
                        height: 82,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            SizedBox(
                              width: 82,
                              height: 82,
                              child: CircularProgressIndicator(
                                value: _stage == SendFileStage.preparing
                                    ? null
                                    : (_stage == SendFileStage.sent
                                        ? 1.0
                                        : (_stage == SendFileStage.failed
                                            ? 1.0
                                            : _progress)),
                                strokeWidth: 4,
                                backgroundColor: palette.elevated,
                                color: _stage == SendFileStage.sent
                                    ? palette.sage
                                    : (_stage == SendFileStage.failed
                                        ? palette.terracotta
                                        : palette.accent),
                              ),
                            ),
                            Container(
                              width: 68,
                              height: 68,
                              decoration: BoxDecoration(
                                color: palette.elevated,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                _stage == SendFileStage.sent
                                    ? Icons.check_rounded
                                    : (_stage == SendFileStage.failed
                                        ? Icons.close_rounded
                                        : Icons.desktop_windows_outlined),
                                size: 32,
                                color: _stage == SendFileStage.sent
                                    ? palette.sage
                                    : (_stage == SendFileStage.failed
                                        ? palette.terracotta
                                        : palette.textPrimary),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        widget.targetDeviceName,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        statusLine,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: _stage == SendFileStage.sent
                              ? palette.sage
                              : (_stage == SendFileStage.failed
                                  ? palette.terracotta
                                  : palette.textSecondary),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        subtitleLine,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.textSecondary,
                          height: 1.4,
                        ),
                      ),
                      if (_stage == SendFileStage.sent ||
                          _stage == SendFileStage.failed) ...[
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (_stage == SendFileStage.failed) ...[
                              ElevatedButton.icon(
                                onPressed: _startUpload,
                                icon: const Icon(Icons.refresh, size: 18),
                                label: const Text('Retry'),
                              ),
                              const SizedBox(width: 10),
                            ],
                            OutlinedButton(
                              onPressed: () =>
                                  Navigator.pop(context, _stage == SendFileStage.sent),
                              child: const Text('Done'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Help',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: palette.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 8),
              Card(
                child: ListTile(
                  leading: Icon(Icons.help_outline_rounded,
                      color: palette.textSecondary),
                  title: const Text("Can't find your device?",
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: GestureDetector(
                    onTap: () => _showHelpSheet(palette),
                    child: Text(
                      'More about file sharing',
                      style: TextStyle(
                        color: palette.accent,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  onTap: () => _showHelpSheet(palette),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
