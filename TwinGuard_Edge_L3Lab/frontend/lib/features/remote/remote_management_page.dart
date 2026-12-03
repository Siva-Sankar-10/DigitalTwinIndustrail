import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../services/device_api.dart';
import '../../services/auth_session.dart';
import '../../widgets/page_frame.dart';

class RemoteManagementPage extends StatefulWidget {
  const RemoteManagementPage({super.key});

  @override
  State<RemoteManagementPage> createState() => _RemoteManagementPageState();
}

class _RemoteManagementPageState extends State<RemoteManagementPage> {
  final http.Client _http = SessionHttpClient();
  final _keyController = TextEditingController();
  List<dynamic> _agents = [];
  List<dynamic> _actions = [];
  String? _agentId;
  String _actionType = 'collect_network_diagnostics';
  bool _loading = true;
  bool _sending = false;
  String? _error;
  String? _message;

  final _actionLabels = {
    'refresh_inventory': 'Refresh endpoint inventory',
    'collect_network_diagnostics': 'Collect network diagnostics',
    'list_services': 'List Windows services',
    'list_listening_ports': 'List listening ports',
  };

  @override
  void initState() {
    super.initState();
    _loadAgents();
    _loadActions();
  }

  @override
  void dispose() {
    _http.close();
    _keyController.dispose();
    super.dispose();
  }

  Future<dynamic> _request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
    bool admin = false,
  }) async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (admin && _keyController.text.trim().isNotEmpty) {
      headers['X-Admin-Key'] = _keyController.text.trim();
    }
    final uri = Uri.parse('$apiBaseUrl$path');
    final response = method == 'POST'
        ? await _http.post(uri, headers: headers, body: jsonEncode(body ?? {}))
        : await _http.get(uri, headers: headers);
    final data = jsonDecode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        data is Map
            ? data['detail'] ?? response.statusCode
            : response.statusCode,
      );
    }
    return data;
  }

  Future<void> _loadAgents() async {
    try {
      final agents =
          await _request('/endpoint/agents', admin: true) as List<dynamic>;
      if (!mounted) return;
      setState(() {
        _agents = agents;
        _agentId ??= agents.isNotEmpty ? agents.first['id'] as String : null;
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadActions() async {
    try {
      final actions =
          await _request('/remote/actions', admin: true) as List<dynamic>;
      if (mounted) {
        setState(() {
          _actions = actions;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _queueAction() async {
    if (_agentId == null) {
      setState(
        () => _error =
            'Select an enrolled endpoint. If you are using local development, enter the administrator key and refresh the endpoint list.',
      );
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
      _message = null;
    });
    try {
      final result = await _request(
        '/remote/actions',
        method: 'POST',
        admin: true,
        body: {'agent_id': _agentId, 'action_type': _actionType},
      );
      await _loadActions();
      if (!mounted) return;
      setState(() {
        _message =
            'Action queued: ${result['id']}. The endpoint agent receives it on its next check-in.';
        _sending = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _sending = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PageFrame(
    title: 'Remote Management',
    subtitle:
        'Queue authenticated, allowlisted diagnostic actions for enrolled endpoint agents.',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _securityNotice(),
        SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _keyController,
                obscureText: true,
                onSubmitted: (_) => _loadAgents(),
                decoration: _inputDecoration(
                  'Administrator API key (optional local fallback)',
                  Icons.key_rounded,
                ),
              ),
            ),
            IconButton(
              tooltip: 'What is the administrator API key?',
              onPressed: _showAdminKeyHelp,
              icon: Icon(
                Icons.help_outline_rounded,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ],
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: _loading ? null : _loadAgents,
            icon: Icon(Icons.refresh_rounded, size: 16),
            label: Text('Refresh endpoints'),
          ),
        ),
        SizedBox(height: 6),
        Text(
          'When opened through your private Tailscale Serve URL, the allowlisted Tailscale identity authenticates this page. Leave this field empty in that mode.',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 11,
            height: 1.4,
          ),
        ),
        SizedBox(height: 12),
        if (_loading)
          Center(child: CircularProgressIndicator())
        else if (_agents.isEmpty)
          _note(
            'No enrolled endpoint agents are available. Enroll and run the TwinGuard agent first.',
          ),
        if (_agents.isNotEmpty) ...[
          DropdownButtonFormField<String>(
            initialValue: _agentId,
            items: _agents.map((raw) {
              final a = Map<String, dynamic>.from(raw as Map);
              return DropdownMenuItem(
                value: a['id'] as String,
                child: Text('${a['hostname']} · ${a['status']}'),
              );
            }).toList(),
            onChanged: (v) => setState(() => _agentId = v),
            decoration: _inputDecoration(
              'Target endpoint',
              Icons.computer_rounded,
            ),
          ),
          SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _actionType,
            items: _actionLabels.entries
                .map(
                  (e) => DropdownMenuItem(value: e.key, child: Text(e.value)),
                )
                .toList(),
            onChanged: (v) => setState(() => _actionType = v ?? _actionType),
            decoration: _inputDecoration(
              'Remote operation',
              Icons.tune_rounded,
            ),
          ),
          SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _sending ? null : _queueAction,
              icon: _sending
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(Icons.send_rounded),
              label: Text(_sending ? 'Queuing…' : 'Queue remote action'),
            ),
          ),
        ],
        if (_message != null) _note(_message!, good: true),
        if (_error != null) _note(_error!, good: false),
        SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: Text(
                'Remote action history',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            TextButton(onPressed: _loadActions, child: Text('Refresh')),
          ],
        ),
        if (_actions.isEmpty)
          _note(
            'No remote actions loaded. Enter the administrator key and refresh action history.',
          ),
        ..._actions.map(
          (raw) => _actionCard(Map<String, dynamic>.from(raw as Map)),
        ),
      ],
    ),
  );

  Widget _securityNotice() => Container(
    width: double.infinity,
    padding: EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Text(
      'Security boundary: remote operations are limited to inventory refresh, network diagnostics, service listing and listening-port listing. No arbitrary command execution, remote shell, file modification or service restart is exposed. Configure TWINGUARD_ADMIN_API_KEY on the backend. The key is held only in this page state and is not saved.',
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 12,
        height: 1.5,
      ),
    ),
  );
  InputDecoration _inputDecoration(String label, IconData icon) =>
      InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        filled: true,
        fillColor: Theme.of(context).colorScheme.surfaceContainer,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
      );
  Widget _note(String text, {bool good = false}) => Container(
    width: double.infinity,
    margin: EdgeInsets.only(top: 12),
    padding: EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(11),
      border: Border.all(
        color: good
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.outlineVariant,
      ),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 11,
        height: 1.45,
      ),
    ),
  );
  void _showAdminKeyHelp() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Administrator API key'),
        content: const Text(
          'This is a backend secret accepted by administrator-only API routes. It authorizes operations such as listing enrolled agents, reading endpoint snapshots and queueing allowlisted diagnostic actions. In your current Tailscale configuration, the global identity middleware still requires an allowlisted Tailscale login first; this key does not bypass that gate. When using your private Tailscale Serve URL, leave this field empty.\n\nThe key is configured on the backend as TWINGUARD_ADMIN_API_KEY and sent in the X-Admin-Key header when used. Do not put it in source code, GitHub, screenshots or a public/mobile build. Use this field only for trusted local development when the middleware permits it. Rotate it if exposed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _showActionDetails(Map<String, dynamic> item) {
    final result = item['result'];
    final payload = item['payload'];
    final resultText = result is Map && result.isNotEmpty
        ? JsonEncoder.withIndent('  ').convert(result)
        : 'No result has been submitted by the endpoint agent yet.';
    final payloadText = payload is Map && payload.isNotEmpty
        ? JsonEncoder.withIndent('  ').convert(payload)
        : 'No additional parameters.';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Remote action details',
                  style: Theme.of(
                    sheetContext,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                _detailLine(
                  'Action',
                  _actionLabels[item['action_type']] ??
                      item['action_type'].toString(),
                ),
                _detailLine(
                  'Action ID',
                  item['id']?.toString() ?? 'Unavailable',
                ),
                _detailLine(
                  'Endpoint',
                  item['agent_hostname']?.toString() ??
                      item['agent_id']?.toString() ??
                      'Unavailable',
                ),
                _detailLine('Status', item['status']?.toString() ?? 'Unknown'),
                _detailLine(
                  'Created',
                  item['created_at']?.toString() ?? 'Unavailable',
                ),
                _detailLine(
                  'Claimed',
                  item['claimed_at']?.toString() ?? 'Not claimed',
                ),
                _detailLine(
                  'Completed',
                  item['completed_at']?.toString() ?? 'Not completed',
                ),
                if (item['error'] != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Execution error',
                    style: Theme.of(sheetContext).textTheme.titleSmall,
                  ),
                  SelectableText(
                    item['error'].toString(),
                    style: const TextStyle(color: Color(0xFFFFB45C)),
                  ),
                ],
                const SizedBox(height: 14),
                Text(
                  'Requested parameters',
                  style: Theme.of(
                    sheetContext,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 5),
                SelectableText(
                  payloadText,
                  style: Theme.of(
                    sheetContext,
                  ).textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
                ),
                const SizedBox(height: 14),
                Text(
                  'Endpoint result',
                  style: Theme.of(
                    sheetContext,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 5),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(sheetContext).colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SelectableText(
                    resultText,
                    style: Theme.of(
                      sheetContext,
                    ).textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _detailLine(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 95,
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    ),
  );

  Widget _actionCard(Map<String, dynamic> item) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 8),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(11),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(11),
      onTap: () => _showActionDetails(item),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Row(
          children: [
            Icon(
              Icons.assignment_outlined,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _actionLabels[item['action_type']] ??
                        item['action_type'].toString(),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Status: ${item['status']} · Agent: ${item['agent_id']}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 10,
                    ),
                  ),
                  if (item['error'] != null)
                    Text(
                      item['error'].toString(),
                      style: const TextStyle(
                        color: Color(0xFFFFB45C),
                        fontSize: 10,
                      ),
                    ),
                  if (item['result'] is Map &&
                      (item['result'] as Map).isNotEmpty)
                    Text(
                      'Result received · Tap to read details',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontSize: 10,
                      ),
                    )
                  else
                    Text(
                      'Tap to inspect action details',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 10,
                      ),
                    ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded),
          ],
        ),
      ),
    ),
  );
}
