import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/theme/app_theme.dart';

class StudentErrorReportScreen extends ConsumerStatefulWidget {
  final String submissionId;
  const StudentErrorReportScreen({super.key, required this.submissionId});
  @override
  ConsumerState<StudentErrorReportScreen> createState() => _StudentErrorReportScreenState();
}

class _StudentErrorReportScreenState extends ConsumerState<StudentErrorReportScreen> {
  Map<String, dynamic>? _data;
  bool _loading = true, _pending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; });
    final resp = await ref.read(dioProvider).get('/analysis/submissions/${widget.submissionId}/error-report/');
    if (resp.statusCode == 202) {
      setState(() { _pending = true; _loading = false; });
      await Future.delayed(const Duration(seconds: 15));
      if (mounted) _load();
    } else {
      setState(() { _data = Map<String, dynamic>.from(resp.data); _loading = false; _pending = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Error Report')),
      body: _loading
          ? const LoadingCenter()
          : _pending
              ? const Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('Analysis in progress...', style: TextStyle(fontWeight: FontWeight.w600, color: AppTheme.primaryDark)),
                  SizedBox(height: 6),
                  Text('Checking again in 15 seconds', style: TextStyle(color: Colors.grey)),
                ]))
              : _data == null
                  ? const ErrorBanner(message: 'No report available.')
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        AppCard(
                          child: Row(children: [
                            RoundIcon(icon: Icons.analytics_outlined, color: AppTheme.primaryDark, size: 48),
                            const SizedBox(width: 14),
                            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${_data!['total_errors']}',
                                  style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: AppTheme.primaryDark)),
                              const Text('total errors found', style: TextStyle(color: Colors.grey)),
                            ]),
                          ]),
                        ),
                        const SizedBox(height: 24),
                        const Text('Error Breakdown', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.primaryDark)),
                        const SizedBox(height: 16),
                        _Bar('Grammar',     (_data!['grammar_pct']     ?? 0.0).toDouble(), AppTheme.accentGrammar),
                        _Bar('Vocabulary',  (_data!['vocabulary_pct']  ?? 0.0).toDouble(), AppTheme.accentVocabulary),
                        _Bar('Conjugation', (_data!['conjugation_pct'] ?? 0.0).toDouble(), AppTheme.accentConjugation),
                        _Bar('Spelling',    (_data!['spelling_pct']    ?? 0.0).toDouble(), AppTheme.accentSpelling),
                      ]),
                    ),
    );
  }
}

class _Bar extends StatelessWidget {
  final String label;
  final double pct;
  final Color color;
  const _Bar(this.label, this.pct, this.color);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Row(children: [
            Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 8),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
          ]),
          Text('${pct.toStringAsFixed(1)}%', style: TextStyle(fontWeight: FontWeight.bold, color: color)),
        ]),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: pct / 100, color: color, minHeight: 10,
            backgroundColor: color.withAlpha(25),
          ),
        ),
      ]),
    );
  }
}
