import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/security_api.dart';
import '../../widgets/page_frame.dart';

class SecurityPage extends StatefulWidget {
  const SecurityPage({super.key});

  @override
  State<SecurityPage> createState() => _SecurityPageState();
}

class _SecurityPageState extends State<SecurityPage> {
  final SecurityApiClient _api = SecurityApiClient();
  Timer? _refreshTimer;
  SecurityFindingsResponse? _data;
  Map<String, dynamic>? _riskData;
  String? _riskError;
  bool _loading = true;
  String? _error;
  DateTime? _lastUpdated;

  @override
  void initState() {
    super.initState();
    _load();
    _refreshTimer = Timer.periodic(
      Duration(seconds: 15),
      (_) => _load(silent: true),
    );
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _api.close();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!mounted) return;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final result = await _api.getFindings();
      Map<String, dynamic>? riskResult;
      String? riskError;
      try {
        riskResult = await _api.getRiskAssessments();
      } catch (error) {
        riskError = error.toString();
      }
      if (!mounted) return;
      setState(() {
        _data = result;
        _riskData = riskResult;
        _riskError = riskError;
        _lastUpdated = DateTime.now();
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final findings = _data?.findings ?? <SecurityFinding>[];
    return PageFrame(
      title: 'Security Intelligence',
      subtitle: 'Evidence-backed detections on discovered, managed endpoints.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _header(findings.length),
          SizedBox(height: 16),
          _riskPanel(),
          SizedBox(height: 20),
          if (_error != null) _errorPanel(),
          if (_loading && _data == null)
            Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error == null && findings.isEmpty)
            _clearState()
          else if (_error == null)
            ...findings.map((finding) => _FindingCard(finding: finding)),
          if (_data != null) ...[
            SizedBox(height: 12),
            _coverageNote(_data!.coverageNote),
          ],
        ],
      ),
    );
  }

  Widget _riskPanel() {
    final assessments = _riskData?['assessments'] as List<dynamic>? ?? [];
    final engine =
        _riskData?['engine']?.toString() ?? 'Risk engine unavailable';
    final readiness = _riskData?['training_readiness']?.toString();
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.query_stats_rounded,
                color: Theme.of(context).colorScheme.primary,
              ),
              SizedBox(width: 9),
              Expanded(
                child: Text(
                  'Device risk assessment',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                '${assessments.length} devices',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          SizedBox(height: 7),
          Text(
            'Current engine: $engine · ${_riskData?['prediction_type'] ?? 'not available'}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          if (_riskError != null)
            Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Risk data unavailable: $_riskError',
                style: TextStyle(color: Colors.orange, fontSize: 11),
              ),
            ),
          if (_riskData == null && _riskError == null)
            Padding(
              padding: EdgeInsets.all(12),
              child: LinearProgressIndicator(),
            ),
          if (_riskData != null && assessments.isEmpty)
            Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                'No discovered devices are available for risk review yet.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ...assessments.take(30).map((raw) {
            final item = Map<String, dynamic>.from(raw as Map);
            final factors = item['risk_factors'] as List<dynamic>? ?? [];
            final score = item['risk_score'] as num? ?? 0;
            final level = item['risk_level']?.toString() ?? 'unknown';
            final color = level == 'critical' || level == 'high'
                ? Colors.orange
                : level == 'medium'
                ? Colors.amber
                : Color(0xFF57C99A);
            final ips = (item['ip_addresses'] as List<dynamic>? ?? []).join(
              ', ',
            );
            return Container(
              margin: EdgeInsets.only(top: 11),
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          item['hostname']?.toString() ?? 'Unknown device',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ),
                      Text(
                        '${score.toStringAsFixed(0)}/100',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 4),
                  Text(
                    '${level.toUpperCase()} · ${item['device_type'] ?? 'device'} · ${ips.isEmpty ? 'IP unavailable' : ips}',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  SizedBox(height: 7),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: LinearProgressIndicator(
                      value: (score.toDouble() / 100)
                          .clamp(0.0, 1.0)
                          .toDouble(),
                      minHeight: 6,
                      color: color,
                      backgroundColor: Theme.of(
                        context,
                      ).colorScheme.outlineVariant,
                    ),
                  ),
                  if (factors.isEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: 7),
                      child: Text(
                        'No risk factors were identified by the current rules.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ...factors.map((factorRaw) {
                    final factor = Map<String, dynamic>.from(factorRaw as Map);
                    return Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text(
                        '• ${factor['description']}',
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(height: 1.35),
                      ),
                    );
                  }),
                  Padding(
                    padding: EdgeInsets.only(top: 7),
                    child: Text(
                      item['coverage_note']?.toString() ?? '',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
          SizedBox(height: 10),
          Container(
            padding: EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              'Important: this is an explainable rules-based triage baseline, not a trained Random Forest and not a probability of data leakage. A supervised model requires reviewed historical examples labelled as confirmed leak / no leak. ${readiness ?? ''}',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(height: 1.45),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(int count) {
    final hasFindings = count > 0;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(
            hasFindings ? Icons.gpp_bad_rounded : Icons.verified_user_rounded,
            color: hasFindings ? Color(0xFFFFB45C) : Color(0xFF57C99A),
            size: 28,
          ),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _data == null
                      ? 'Checking for threats…'
                      : hasFindings
                      ? '$count detection${count == 1 ? '' : 's'} require review'
                      : 'No threats detected',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  _lastUpdated == null
                      ? 'Waiting for live security data'
                      : 'Updated ${TimeOfDay.fromDateTime(_lastUpdated!).format(context)} · refreshes every 15 seconds',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Refresh detections',
            onPressed: _loading ? null : () => _load(),
            icon: Icon(
              Icons.refresh_rounded,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _clearState() {
    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(top: 4),
      padding: EdgeInsets.symmetric(horizontal: 22, vertical: 34),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          Icon(Icons.shield_outlined, color: Color(0xFF57C99A), size: 46),
          SizedBox(height: 13),
          Text(
            'No threats detected',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 7),
          Text(
            'No endpoint activity currently matches the enabled high-signal detection rule.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              height: 1.5,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorPanel() {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(15),
      margin: EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Color(0xFFB96A57)),
      ),
      child: Text(
        'Could not load security data: $_error',
        style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
      ),
    );
  }

  Widget _coverageNote(String note) {
    return Container(
      padding: EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            color: Theme.of(context).colorScheme.primary,
            size: 18,
          ),
          SizedBox(width: 9),
          Expanded(
            child: Text(
              note,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.45,
                fontSize: 11,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FindingCard extends StatelessWidget {
  final SecurityFinding finding;
  const _FindingCard({required this.finding});

  @override
  Widget build(BuildContext context) {
    final ips = finding.ipAddresses.isEmpty
        ? 'IP unavailable'
        : finding.ipAddresses.join(', ');
    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(bottom: 13),
      padding: EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Color(0xFF8C6541)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(
                Icons.warning_amber_rounded,
                color: Color(0xFFFFB45C),
                size: 20,
              ),
              Text(
                finding.title,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
              _tag(finding.severity.toUpperCase()),
              _tag('CONFIDENCE: ${finding.confidence.toUpperCase()}'),
            ],
          ),
          SizedBox(height: 14),
          _detail(context, 'Affected device', finding.hostname),
          _detail(context, 'Network IP', ips),
          _detail(
            context,
            'Network',
            finding.networkName ?? 'Network association unavailable',
          ),
          _detail(context, 'Associated process ID', finding.pid.toString()),
          _detail(
            context,
            'Process',
            finding.processName ?? 'Name unavailable',
          ),
          _detail(
            context,
            'Executable path',
            finding.executablePath ?? 'Path unavailable',
          ),
          _detail(
            context,
            'Remote destination',
            '${finding.remoteIp}:${finding.remotePort}',
          ),
          _detail(context, 'SHA-256', finding.sha256),
          SizedBox(height: 11),
          Text(
            'Detection evidence',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
          SizedBox(height: 6),
          ...finding.evidence.map(
            (line) => Padding(
              padding: EdgeInsets.only(bottom: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '• ',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      line,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 11,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: 9),
          Text(
            finding.malwareConfirmed
                ? 'Malware confirmed'
                : 'Suspicious behaviour — malware not confirmed',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: 6),
          Text(
            finding.recommendedAction,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }

  Widget _detail(BuildContext context, String label, String value) {
    return Padding(
      padding: EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 145,
            child: Text(
              label,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 11,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 11,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tag(String label) => Container(
    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: Color(0xFF5A402B),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: Color(0xFFFFD1A0),
        fontSize: 9,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}
