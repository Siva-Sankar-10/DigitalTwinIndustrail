import 'package:flutter/material.dart';

import '../../services/security_lab_api.dart';
import '../../widgets/page_frame.dart';

class SecurityLabPage extends StatefulWidget {
  const SecurityLabPage({super.key});

  @override
  State<SecurityLabPage> createState() => _SecurityLabPageState();
}

class _SecurityLabPageState extends State<SecurityLabPage> {
  final _api = SecurityLabApiClient();
  Map<String, dynamic>? _report;
  String? _error;
  bool _loading = false;

  static const _owaspAreas = [
    'Broken access control', 'Cryptographic failures', 'Injection',
    'Insecure design', 'Security misconfiguration', 'Vulnerable components',
    'Authentication failures', 'Software and data integrity failures',
    'Logging and monitoring failures', 'Server-side request forgery',
  ];

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    _api.close();
    super.dispose();
  }

  Future<void> _run() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final report = await _api.runChecks();
      if (!mounted) return;
      setState(() {
        _report = report;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final checks = _report?['checks'] as List<dynamic>? ?? [];
    final summary = _report?['summary'] as Map<String, dynamic>? ?? {};
    return PageFrame(
      title: 'Security Lab Checks',
      subtitle: 'Non-invasive checks against this local project and its configuration.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _notice(),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _loading ? null : _run,
            icon: _loading
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.fact_check_rounded),
            label: Text(_loading ? 'Reviewing local code…' : 'Run local checks'),
          ),
          const SizedBox(height: 16),
          Text('OWASP Top 10 coverage', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          const Text('Coverage is shown explicitly. Items marked “Not assessed” need an owned test target or a manual review; they are not clean findings.'),
          const SizedBox(height: 8),
          ..._owaspAreas.map((area) => ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.pending_outlined, color: Color(0xFFB54708)),
            title: Text(area),
            subtitle: Text(area == 'Injection' ? 'Local SQL injection / XSS source heuristics are reported below; runtime testing not assessed.' : 'Not assessed · no owned application target configured.'),
          )),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          if (_report != null) ...[
            const SizedBox(height: 14),
            Text(
              '${summary['total'] ?? 0} checks · ${summary['review_required'] ?? 0} need review · ${summary['not_configured'] ?? 0} not configured',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            ...checks.map((item) => _checkCard(Map<String, dynamic>.from(item as Map))),
            const SizedBox(height: 8),
            Text(
              _report?['limitation']?.toString() ?? '',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }

  Widget _notice() => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: const Text(
      'This first pass scans the local source/configuration for risky patterns, confirms sign-in throttling and lab-scope settings, and reports blockchain checks as not configured. It sends no network probes and does not attempt a breach.',
    ),
  );

  Widget _checkCard(Map<String, dynamic> check) {
    final status = check['status']?.toString() ?? 'unknown';
    final color = switch (status) {
      'configured' || 'no_pattern_found' => const Color(0xFF27856A),
      'review_required' => const Color(0xFFB54708),
      _ => Theme.of(context).colorScheme.onSurfaceVariant,
    };
    final evidence = check['evidence'] as List<dynamic>? ?? [];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(status == 'configured' || status == 'no_pattern_found'
                ? Icons.check_circle_outline_rounded : Icons.info_outline_rounded, color: color),
            const SizedBox(width: 10),
            Expanded(child: Text(check['title']?.toString() ?? 'Security check', style: Theme.of(context).textTheme.titleSmall)),
            Text(status.replaceAll('_', ' ').toUpperCase(), style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 8),
          Text(check['detail']?.toString() ?? ''),
          if (evidence.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Evidence / next step', style: Theme.of(context).textTheme.labelLarge),
            ...evidence.map((value) => Padding(padding: const EdgeInsets.only(top: 4), child: Text('• $value'))),
          ],
        ]),
      ),
    );
  }
}
