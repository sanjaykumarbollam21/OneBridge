import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:onebridge_mobile/l10n/onebridge_localizations.dart';
import 'package:onebridge_mobile/theme/onebridge_theme.dart';
import 'package:onebridge_mobile/widgets/onebridge_loaders.dart';

class PersonalizationScreen extends StatefulWidget {
  final String hubBaseUrl;
  final String deviceToken;
  final BeruStrings strings;

  const PersonalizationScreen({
    super.key,
    required this.hubBaseUrl,
    required this.deviceToken,
    this.strings = const BeruStrings('en'),
  });

  @override
  State<PersonalizationScreen> createState() => _PersonalizationScreenState();
}

class _PersonalizationScreenState extends State<PersonalizationScreen> {
  bool _isLoading = true;
  bool _learningEnabled = true;
  bool _callShowNumber = false;
  String? _errorBanner;
  List<Map<String, dynamic>> _facts = [];
  List<Map<String, dynamic>> _routines = [];
  Map<String, dynamic>? _smsQuota;
  List<String> _blockedPrefixes = const [
    '1860',
    '1800',
    '140',
    '141',
    '1900',
    '1909'
  ];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Map<String, String> get _headers => {
        'Authorization': 'Bearer ${widget.deviceToken}',
        'Content-Type': 'application/json',
      };

  Future<void> _loadData() async {
    if (widget.hubBaseUrl.isEmpty || widget.deviceToken.isEmpty) {
      setState(() {
        _isLoading = false;
        _errorBanner =
            'Read-only mode • Connect to Hub to sync personalization';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorBanner = null;
    });

    try {
      final res = await http
          .get(Uri.parse('${widget.hubBaseUrl}/personalization'),
              headers: _headers)
          .timeout(const Duration(seconds: 4));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final prefs =
            List<Map<String, dynamic>>.from(data['preferences'] ?? []);
        final learnPref = prefs.firstWhere(
          (p) => p['key'] == 'learning_enabled',
          orElse: () => {'value': true},
        );
        final showNumPref = prefs.firstWhere(
          (p) => p['key'] == 'call_show_number',
          orElse: () => {'value': false},
        );

        Map<String, dynamic>? quota;
        List<String> prefixes = _blockedPrefixes;
        try {
          final qRes = await http
              .get(Uri.parse('${widget.hubBaseUrl}/sms/quota'),
                  headers: _headers)
              .timeout(const Duration(seconds: 3));
          if (qRes.statusCode == 200) {
            final qData = jsonDecode(qRes.body) as Map<String, dynamic>;
            quota = Map<String, dynamic>.from(qData['quota'] ?? {});
            prefixes = List<String>.from(
                qData['blocked_prefixes'] ?? _blockedPrefixes);
          }
        } catch (_) {}

        if (mounted) {
          setState(() {
            _facts = List<Map<String, dynamic>>.from(data['facts'] ?? []);
            _routines = List<Map<String, dynamic>>.from(data['routines'] ?? []);
            _learningEnabled = learnPref['value'] == true;
            _callShowNumber = showNumPref['value'] == true;
            _smsQuota = quota;
            _blockedPrefixes = prefixes;
            _isLoading = false;
          });
        }
      } else {
        setState(() {
          _isLoading = false;
          _errorBanner =
              'Cannot load facts from Hub • Server returned ${res.statusCode}';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorBanner = 'Cannot load facts from Hub • Server offline';
        });
      }
    }
  }

  Future<void> _setPref(String key, dynamic val) async {
    try {
      final res = await http.put(
        Uri.parse('${widget.hubBaseUrl}/personalization/preferences/$key'),
        headers: _headers,
        body: jsonEncode({'value': val}),
      );
      if (res.statusCode != 200 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to save preference to Hub')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to save preference to Hub')),
        );
      }
    }
  }

  Future<void> _deleteFact(String factId) async {
    await http.delete(
        Uri.parse('${widget.hubBaseUrl}/personalization/facts/$factId'),
        headers: _headers);
    _loadData();
  }

  Future<void> _deleteRoutine(String name) async {
    await http.delete(
        Uri.parse('${widget.hubBaseUrl}/personalization/routines/$name'),
        headers: _headers);
    _loadData();
  }

  Future<void> _resetAll() async {
    final palette = BeruPalette.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: palette.surface,
        title: Text(
          'Erase all assistant memory and personalization?',
          style: TextStyle(color: palette.textPrimary),
        ),
        content: Text(
          'This permanently deletes all learned facts, contact preferences, custom routines, and conversational history from the Hub database. This action cannot be undone.',
          style: TextStyle(color: palette.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(widget.strings.actionCancel),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: palette.terracotta,
                foregroundColor: palette.canvas),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Permanently Erase Everything'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      final res = await http
          .delete(Uri.parse('${widget.hubBaseUrl}/personalization'),
              headers: _headers)
          .timeout(const Duration(seconds: 5));

      if (res.statusCode == 200) {
        setState(() {
          _facts = [];
          _routines = [];
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('All personalization data permanently erased.')),
          );
        }
      } else {
        throw Exception('HTTP ${res.statusCode}');
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text(
                  'Failed to delete server records. Please reconnect to Hub and try again.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = BeruPalette.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.strings.settingsPersonalization),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadData,
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: _isLoading
          ? ListView(
              padding: const EdgeInsets.all(16),
              children: const [
                BeruSkeleton(height: 76),
                SizedBox(height: 12),
                BeruSkeleton(height: 92),
                SizedBox(height: 12),
                BeruSkeleton(height: 92),
              ],
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_errorBanner != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: palette.amber),
                    ),
                    child: Text(_errorBanner!,
                        style: TextStyle(color: palette.amber)),
                  ),
                Card(
                  child: Column(
                    children: [
                      SwitchListTile(
                        title: const Text('Learn from Corrections'),
                        subtitle: Text(
                          'Suggest defaults after 3 identical corrections',
                          style: TextStyle(color: palette.textSecondary),
                        ),
                        value: _learningEnabled,
                        onChanged: (v) {
                          setState(() => _learningEnabled = v);
                          _setPref('learning_enabled', v);
                        },
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        title: const Text('Show Full Phone Numbers'),
                        subtitle: Text(
                          'Off by default (masks numbers as ••••• 4321)',
                          style: TextStyle(color: palette.textSecondary),
                        ),
                        value: _callShowNumber,
                        onChanged: (v) {
                          setState(() => _callShowNumber = v);
                          _setPref('call_show_number', v);
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text('SMS Safety & Rate Limits',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Hourly Quota: ${_smsQuota?['hour_used'] ?? 0} / ${_smsQuota?['hour_limit'] ?? 5} sent',
                          style: TextStyle(
                              color: palette.textPrimary,
                              fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Daily Quota: ${_smsQuota?['day_used'] ?? 0} / ${_smsQuota?['day_limit'] ?? 20} sent',
                          style: TextStyle(color: palette.textSecondary),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Blocked prefixes: ${_blockedPrefixes.join(', ')}',
                          style: TextStyle(
                              color: palette.textSecondary, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text('Remembered Facts (${_facts.length})',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                if (_facts.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'No habits or facts learned yet',
                        style: TextStyle(color: palette.textSecondary),
                      ),
                    ),
                  ),
                ..._facts.map(
                  (f) => Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      title: Text((f['text'] ?? '').toString()),
                      subtitle: Text((f['created_at'] ?? '').toString(),
                          style: TextStyle(color: palette.textSecondary)),
                      trailing: IconButton(
                        icon: Icon(Icons.delete_outline,
                            color: palette.terracotta),
                        onPressed: () => _deleteFact(f['id'].toString()),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text('Routines (${_routines.length})',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                if (_routines.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text('No routines created.',
                          style: TextStyle(color: palette.textSecondary)),
                    ),
                  ),
                ..._routines.map(
                  (r) => Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      title: Text((r['name'] ?? '').toString()),
                      subtitle: Text(
                          '${(r['steps'] as List?)?.length ?? 0} steps',
                          style: TextStyle(color: palette.textSecondary)),
                      trailing: IconButton(
                        icon: Icon(Icons.delete_outline,
                            color: palette.terracotta),
                        onPressed: () => _deleteRoutine(r['name'].toString()),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: palette.terracotta),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Danger Zone',
                        style: TextStyle(
                            color: palette.terracotta,
                            fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Permanently wipe all learned facts, preferences, and routines from the Hub.',
                        style: TextStyle(
                            color: palette.textSecondary, fontSize: 13),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: palette.terracotta,
                            foregroundColor: palette.canvas,
                          ),
                          onPressed: _resetAll,
                          icon: const Icon(Icons.delete_forever),
                          label: Text(widget.strings.settingsDeleteEverything),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
