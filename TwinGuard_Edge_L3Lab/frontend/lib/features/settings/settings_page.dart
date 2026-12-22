import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../services/api_server_config.dart';

class SettingsPage extends StatefulWidget {
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  const SettingsPage({
    super.key,
    required this.themeMode,
    required this.onThemeModeChanged,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _walkthroughController;

  static const _steps = [
    _WalkthroughStep(
      title: '1. Discover',
      description:
          'TwinGuard reads the monitoring computer’s active network interfaces and scans an eligible private IPv4 subnet when you start a scan.',
      icon: Icons.radar_rounded,
    ),
    _WalkthroughStep(
      title: '2. Inventory',
      description:
          'Responsive hosts and available neighbor-table evidence are recorded in the selected network inventory. Devices may remain cached after repeated missed probes.',
      icon: Icons.devices_rounded,
    ),
    _WalkthroughStep(
      title: '3. Monitor & assess',
      description:
          'The dashboard presents collected network, endpoint and security information. A suspicious signal is not automatically proof of malware or compromise.',
      icon: Icons.monitor_heart_rounded,
    ),
    _WalkthroughStep(
      title: '4. Respond carefully',
      description:
          'Enrolled endpoint agents can receive allowlisted diagnostic actions. Sandbox scenarios are simulations and do not disrupt the live network.',
      icon: Icons.shield_rounded,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _walkthroughController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 16),
    )..repeat();
  }

  @override
  void dispose() {
    _walkthroughController.dispose();
    super.dispose();
  }

  Future<void> _configureBackend() async {
    final controller = TextEditingController(text: ApiServerConfig.baseUrl);
    try {
      final enteredUrl = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Backend connection'),
          content: TextField(
            controller: controller,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Backend URL',
              hintText: 'http://192.168.1.20:8765',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, controller.text),
              child: const Text('Save and connect'),
            ),
          ],
        ),
      );
      if (enteredUrl == null) return;

      final normalized = ApiServerConfig.normalize(enteredUrl);
      final response = await http
          .get(Uri.parse('$normalized/auth/status'))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Backend returned HTTP ${response.statusCode}.');
      }
      await ApiServerConfig.save(normalized);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Backend address saved and reachable.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Backend connection failed: $error')),
      );
    } finally {
      controller.dispose();
    }
  }

  void _openManual() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const AppManualPage()));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final modeLabel = switch (widget.themeMode) {
      ThemeMode.light => 'Day mode',
      ThemeMode.dark => 'Night mode',
      ThemeMode.system => 'Use device setting',
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Settings',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Personalize the interface and learn how TwinGuard Edge works.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              _sectionCard(
                context,
                icon: Icons.palette_outlined,
                title: 'Appearance',
                subtitle: 'Choose day, night or automatic appearance.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.light,
                          icon: Icon(Icons.light_mode_rounded),
                          label: Text('Day'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          icon: Icon(Icons.dark_mode_rounded),
                          label: Text('Night'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.system,
                          icon: Icon(Icons.settings_suggest_rounded),
                          label: Text('System'),
                        ),
                      ],
                      selected: {widget.themeMode},
                      onSelectionChanged: (selection) {
                        if (selection.isNotEmpty) {
                          widget.onThemeModeChanged(selection.first);
                        }
                      },
                    ),
                    const SizedBox(height: 9),
                    Text(
                      'Current preference: $modeLabel',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _sectionCard(
                context,
                icon: Icons.dns_outlined,
                title: 'Backend connection',
                subtitle: 'Configure the FastAPI server used by this device.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(
                      ApiServerConfig.baseUrl,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 10),
                    FilledButton.tonalIcon(
                      onPressed: _configureBackend,
                      icon: const Icon(Icons.link_rounded),
                      label: const Text('Change server address'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _sectionCard(
                context,
                icon: Icons.menu_book_rounded,
                title: 'Application manual',
                subtitle: 'A short animated overview of the normal workflow.',
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: _openManual,
                    icon: const Icon(Icons.open_in_new_rounded),
                    label: const Text('Open app manual'),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _sectionCard(
                context,
                icon: Icons.play_circle_outline_rounded,
                title: 'How TwinGuard works',
                subtitle: 'A short animated overview of the normal workflow.',
                child: AnimatedBuilder(
                  animation: _walkthroughController,
                  builder: (context, _) {
                    final stepIndex =
                        (_walkthroughController.value * _steps.length)
                            .floor()
                            .clamp(0, _steps.length - 1)
                            .toInt();
                    final step = _steps[stepIndex];
                    final phase =
                        (_walkthroughController.value * _steps.length) % 1;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: List.generate(_steps.length, (index) {
                            final active = index == stepIndex;
                            final complete = index < stepIndex;
                            return Expanded(
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 250),
                                height: 5,
                                margin: EdgeInsets.only(
                                  right: index == _steps.length - 1 ? 0 : 6,
                                ),
                                decoration: BoxDecoration(
                                  color: active || complete
                                      ? colors.primary
                                      : colors.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                            );
                          }),
                        ),
                        const SizedBox(height: 18),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 450),
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                                opacity: animation,
                                child: SlideTransition(
                                  position: Tween<Offset>(
                                    begin: const Offset(0.04, 0),
                                    end: Offset.zero,
                                  ).animate(animation),
                                  child: child,
                                ),
                              ),
                          child: Container(
                            key: ValueKey(stepIndex),
                            width: double.infinity,
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 46,
                                  height: 46,
                                  decoration: BoxDecoration(
                                    color: colors.primary.withValues(
                                      alpha: 0.13,
                                    ),
                                    borderRadius: BorderRadius.circular(13),
                                  ),
                                  child: Icon(
                                    step.icon,
                                    color: colors.primary,
                                    size: 25,
                                  ),
                                ),
                                const SizedBox(width: 13),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        step.title,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        step.description,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: colors.onSurfaceVariant,
                                              height: 1.5,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Step ${stepIndex + 1} of ${_steps.length} · Auto-playing',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                          value: phase,
                          minHeight: 3,
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 14),
              _sectionCard(
                context,
                icon: Icons.info_outline_rounded,
                title: 'About TwinGuard Edge',
                subtitle:
                    'A private, defensive network-inventory and endpoint-monitoring workspace.',
                child: Text(
                  'TwinGuard Edge helps you discover devices on an authorized local network, review stored network inventory, inspect telemetry from enrolled endpoints, and run isolated failure simulations. Remote access is intended to remain private through your Tailscale tailnet.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    height: 1.55,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Accuracy note: device discovery depends on network visibility and host responses. Physical switch-port state requires switch telemetry, and endpoint process details require an enrolled endpoint agent.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: colors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            subtitle,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _WalkthroughStep {
  final String title;
  final String description;
  final IconData icon;

  const _WalkthroughStep({
    required this.title,
    required this.description,
    required this.icon,
  });
}

class AppManualPage extends StatelessWidget {
  const AppManualPage({super.key});

  static const _sections = [
    (
      'Home',
      'A summary of the current inventory and available monitoring information. Use it as the starting point, not as a substitute for detailed evidence.',
      Icons.dashboard_rounded,
    ),
    (
      'Network',
      'Shows local interfaces and known networks. Select an eligible private IPv4 interface and start a scan to discover responding hosts.',
      Icons.lan_rounded,
    ),
    (
      'Security',
      'Shows security findings returned by the backend. Review the evidence, confidence and recommended action. Suspicious behaviour does not by itself confirm malware.',
      Icons.shield_rounded,
    ),
    (
      'Devices',
      'Lists discovered devices and their available identity, interface and last-seen information. Devices that stop responding may remain in the inventory as cached records.',
      Icons.devices_rounded,
    ),
    (
      'Network topology',
      'Displays the logical relationships inferred from stored network and device records. It does not prove physical switch-port cabling.',
      Icons.hub_rounded,
    ),
    (
      'Endpoint security & virtual ports',
      'These sections require enrolled endpoint agents for process, adapter and listening-port telemetry. Network scanning alone cannot provide endpoint process IDs.',
      Icons.laptop_rounded,
    ),
    (
      'Sandbox simulations',
      'Runs modelled scenarios against stored device membership. It does not disable real interfaces, stop services or send attack traffic.',
      Icons.science_rounded,
    ),
    (
      'Remote management',
      'Queues a restricted set of diagnostic actions for enrolled agents. It is not a remote shell and does not execute arbitrary commands.',
      Icons.cloud_rounded,
    ),
    (
      'Settings',
      'Choose day, night or system appearance, read this manual and watch the animated workflow overview.',
      Icons.tune_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('TwinGuard Edge manual')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Text(
            'Quick guide',
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 7),
          Text(
            'Use the four-item bottom navigation for the main areas. Open More to reach the additional tools and settings.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 16),
          ..._sections.map(
            (section) => Card(
              elevation: 0,
              color: colors.surfaceContainer,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13),
                side: BorderSide(color: colors.outlineVariant),
              ),
              child: ListTile(
                leading: Icon(section.$3, color: colors.primary),
                title: Text(
                  section.$1,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    section.$2,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                ),
                isThreeLine: true,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
