import 'dart:async';

import 'package:flutter/material.dart';

import '../features/dashboard/dashboard_page.dart';
import '../features/devices/device_inventory_page.dart';
import '../features/modules/monitoring_page.dart';
import '../features/modules/security_page.dart';
import '../features/monitoring/network_monitoring_page.dart';
import '../features/l3/l3_device_page.dart';
import '../features/remote/remote_management_page.dart';
import '../features/sandbox/sandbox_page.dart';
import '../features/security/endpoint_security_page.dart';
import '../features/security/security_lab_page.dart';
import '../features/settings/settings_page.dart';
import '../features/topology/topology_page.dart';
import '../features/virtual_ports/virtual_ports_page.dart';
import '../services/security_api.dart';

class _NavigationItem {
  final String label;
  final IconData icon;

  const _NavigationItem(this.label, this.icon);
}

const _navigationItems = [
  _NavigationItem('Home', Icons.dashboard_rounded),
  _NavigationItem('Network', Icons.lan_rounded),
  _NavigationItem('Security', Icons.shield_rounded),
  _NavigationItem('More', Icons.grid_view_rounded),
];

class AppShell extends StatefulWidget {
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final Map<String, dynamic> sessionUser;
  final VoidCallback onLogout;

  const AppShell({
    super.key,
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.sessionUser,
    required this.onLogout,
  });

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final SecurityApiClient _alertApi = SecurityApiClient();
  final Set<String> _seenFindingIds = <String>{};
  final List<SecurityFinding> _pendingThreatAlerts = <SecurityFinding>[];
  Timer? _alertTimer;
  bool _hasFindingBaseline = false;
  bool _showingThreatDialog = false;
  int selectedIndex = 0;
  Widget? _moreDetail;
  String? _moreDetailTitle;
  String? _moreDetailId;

  @override
  void initState() {
    super.initState();
    _pollThreatAlerts();
    _alertTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _pollThreatAlerts(),
    );
  }

  @override
  void dispose() {
    _alertTimer?.cancel();
    _alertApi.close();
    super.dispose();
  }

  Future<void> _pollThreatAlerts() async {
    if (!mounted) return;
    try {
      final response = await _alertApi.getFindings();
      if (!mounted) return;
      final newFindings = <SecurityFinding>[];
      for (final finding in response.findings) {
        if (finding.id.isEmpty) continue;
        if (_hasFindingBaseline && _seenFindingIds.add(finding.id)) {
          newFindings.add(finding);
        } else {
          _seenFindingIds.add(finding.id);
        }
      }
      _hasFindingBaseline = true;
      if (newFindings.isNotEmpty) {
        _pendingThreatAlerts.addAll(newFindings);
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _showThreatAlerts(),
        );
      }
    } catch (_) {
      // Existing API screens report backend errors; an alert poll failure is
      // intentionally silent so it cannot cover the user's current task.
    }
  }

  Future<void> _showThreatAlerts() async {
    if (!mounted || _showingThreatDialog) return;
    _showingThreatDialog = true;
    try {
      while (mounted && _pendingThreatAlerts.isNotEmpty) {
        final findings = List<SecurityFinding>.from(_pendingThreatAlerts);
        _pendingThreatAlerts.clear();
        const severityRank = {'critical': 4, 'high': 3, 'medium': 2, 'low': 1};
        final sorted = [...findings]
          ..sort(
            (a, b) => (severityRank[b.severity.toLowerCase()] ?? 0).compareTo(
              severityRank[a.severity.toLowerCase()] ?? 0,
            ),
          );
        final highestSeverity = sorted.first.severity.toUpperCase();
        final pageContext = context;
        if (!pageContext.mounted) break;
        final navigator = Navigator.of(pageContext);
        final primaryColor = Theme.of(pageContext).colorScheme.primary;
        final color = switch (highestSeverity.toLowerCase()) {
          'critical' => const Color(0xFFB42318),
          'high' => const Color(0xFFB54708),
          'medium' => const Color(0xFF9A6700),
          _ => primaryColor,
        };
        final openFindings = await showDialog<bool>(
          context: pageContext,
          builder: (dialogContext) => AlertDialog(
            icon: Icon(Icons.gpp_maybe_rounded, color: color, size: 32),
            title: Text('$highestSeverity threat level detected'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${findings.length} new security finding${findings.length == 1 ? '' : 's'} need review.',
                    ),
                    const SizedBox(height: 12),
                    ...sorted
                        .take(4)
                        .map(
                          (finding) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              '${finding.severity.toUpperCase()} · ${finding.hostname}\n${finding.title}',
                            ),
                          ),
                        ),
                    if (sorted.length > 4)
                      Text('And ${sorted.length - 4} more findings.'),
                    const SizedBox(height: 8),
                    const Text(
                      'These are rule-based findings for investigation, not confirmation of a breach.',
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Close'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Review findings'),
              ),
            ],
          ),
        );
        if (openFindings == true && mounted) {
          await navigator.push<void>(
            MaterialPageRoute<void>(builder: (_) => const SecurityPage()),
          );
        }
      }
    } finally {
      _showingThreatDialog = false;
      if (mounted && _pendingThreatAlerts.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _showThreatAlerts(),
        );
      }
    }
  }

  void _openMoreDetail(String id, String title) {
    final Widget page;
    switch (id) {
      case 'devices':
        page = const DeviceInventoryPage();
        break;
      case 'topology':
        page = const TopologyPage();
        break;
      case 'monitoring':
        page = const MonitoringPage();
        break;
      case 'endpoint-security':
        page = const EndpointSecurityPage();
        break;
      case 'security-lab':
        page = const SecurityLabPage();
        break;
      case 'virtual-ports':
        page = const VirtualPortsPage();
        break;
      case 'l3-devices':
        page = const L3DevicePage();
        break;
      case 'sandbox':
        page = const SandboxPage();
        break;
      case 'remote':
        page = const RemoteManagementPage();
        break;
      case 'settings':
        page = SettingsPage(
          themeMode: widget.themeMode,
          onThemeModeChanged: widget.onThemeModeChanged,
        );
        break;
      default:
        return;
    }
    setState(() {
      selectedIndex = 3;
      _moreDetail = page;
      _moreDetailTitle = title;
      _moreDetailId = id;
    });
  }

  void _selectTab(int index) {
    setState(() {
      selectedIndex = index;
      _moreDetail = null;
      _moreDetailTitle = null;
      _moreDetailId = null;
    });
  }

  Widget _currentPage() {
    switch (selectedIndex) {
      case 0:
        return const DashboardPage();
      case 1:
        return const NetworkMonitoringPage();
      case 2:
        return const SecurityPage();
      default:
        if (_moreDetail != null) {
          final detailPage = _moreDetailId == 'settings'
              ? SettingsPage(
                  themeMode: widget.themeMode,
                  onThemeModeChanged: widget.onThemeModeChanged,
                )
              : _moreDetail!;
          return Column(
            children: [
              _MoreDetailHeader(
                title: _moreDetailTitle ?? 'More',
                onBack: () => setState(() {
                  _moreDetail = null;
                  _moreDetailTitle = null;
                  _moreDetailId = null;
                }),
              ),
              Expanded(child: detailPage),
            ],
          );
        }
        return _MoreMenu(
          role: widget.sessionUser['role']?.toString() ?? 'viewer',
          onOpen: _openMoreDetail,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = _currentPage();
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 900) {
          return Scaffold(
            body: SafeArea(
              child: Row(
                children: [
                  _DesktopSidebar(
                    selectedIndex: selectedIndex,
                    onSelected: _selectTab,
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        _SessionBar(
                          user: widget.sessionUser,
                          onLogout: widget.onLogout,
                        ),
                        Expanded(child: page),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                _SessionBar(
                  user: widget.sessionUser,
                  onLogout: widget.onLogout,
                ),
                Expanded(child: page),
              ],
            ),
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: selectedIndex,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            onDestinationSelected: _selectTab,
            destinations: _navigationItems.map((item) {
              return NavigationDestination(
                icon: Icon(item.icon),
                selectedIcon: Icon(
                  item.icon,
                  color: Theme.of(context).colorScheme.primary,
                ),
                label: item.label,
              );
            }).toList(),
          ),
        );
      },
    );
  }
}

class _SessionBar extends StatelessWidget {
  final Map<String, dynamic> user;
  final VoidCallback onLogout;

  const _SessionBar({required this.user, required this.onLogout});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Icon(
            Icons.verified_user_outlined,
            size: 15,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 6),
          Text(
            '${user['username'] ?? 'User'} · ${user['role'] ?? 'viewer'}',
            style: Theme.of(context).textTheme.labelSmall,
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Sign out',
            onPressed: onLogout,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 30, height: 30),
            icon: const Icon(Icons.logout_rounded, size: 17),
          ),
        ],
      ),
    );
  }
}

class _MoreDetailHeader extends StatelessWidget {
  final String title;
  final VoidCallback onBack;

  const _MoreDetailHeader({required this.title, required this.onBack});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 7, 18, 7),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: onBack,
            tooltip: 'Back to More',
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              title,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _MoreMenu extends StatelessWidget {
  final void Function(String id, String title) onOpen;
  final String role;

  const _MoreMenu({required this.role, required this.onOpen});

  static const _items = [
    _MoreMenuItem(
      'l3-devices',
      'Layer 3 devices',
      'Read switch and router inventory with SNMPv3.',
      Icons.router_rounded,
    ),
    _MoreMenuItem(
      'devices',
      'Devices',
      'View discovered and cached devices.',
      Icons.devices_rounded,
    ),
    _MoreMenuItem(
      'topology',
      'Network topology',
      'Explore discovered network relationships.',
      Icons.hub_rounded,
    ),
    _MoreMenuItem(
      'monitoring',
      'Monitoring overview',
      'Review monitoring interface status.',
      Icons.monitor_heart_rounded,
    ),
    _MoreMenuItem(
      'endpoint-security',
      'Endpoint security',
      'Inspect enrolled endpoint telemetry.',
      Icons.laptop_mac_rounded,
    ),
    _MoreMenuItem(
      'virtual-ports',
      'Virtual ports',
      'Review endpoint adapters and listening sockets.',
      Icons.settings_ethernet_rounded,
    ),
    _MoreMenuItem(
      'sandbox',
      'Sandbox simulations',
      'Run isolated, non-disruptive failure simulations.',
      Icons.science_rounded,
    ),
    _MoreMenuItem(
      'security-lab',
      'Security lab checks',
      'Review the application and local lab security controls.',
      Icons.fact_check_rounded,
    ),
    _MoreMenuItem(
      'remote',
      'Remote management',
      'Queue approved diagnostic actions for enrolled agents.',
      Icons.cloud_rounded,
    ),
    _MoreMenuItem(
      'settings',
      'Settings & manual',
      'Appearance, app guide and animated walkthrough.',
      Icons.tune_rounded,
    ),
  ];

  List<_MoreMenuItem> get _visibleItems {
    final canManage = role == 'network_admin' || role == 'admin';
    final canInvestigate = canManage || role == 'analyst';
    return _items.where((item) {
      if ({
        'l3-devices',
        'endpoint-security',
        'virtual-ports',
        'remote',
      }.contains(item.id)) {
        return canManage;
      }
      if (item.id == 'sandbox' || item.id == 'security-lab') {
        return canInvestigate;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 560;
    final items = _visibleItems;
    return SingleChildScrollView(
      padding: EdgeInsets.all(narrow ? 17 : 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'More',
            style: Theme.of(
              context,
            ).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 5),
          Text(
            'Additional tools and application preferences.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: items.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: narrow ? 1 : 2,
              mainAxisExtent: 91,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
            ),
            itemBuilder: (context, index) {
              final item = items[index];
              return Card(
                elevation: 0,
                color: Theme.of(context).colorScheme.surfaceContainer,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => onOpen(item.id, item.title),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            item.icon,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        const SizedBox(width: 13),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                item.subtitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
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
            },
          ),
        ],
      ),
    );
  }
}

class _MoreMenuItem {
  final String id;
  final String title;
  final String subtitle;
  final IconData icon;

  const _MoreMenuItem(this.id, this.title, this.subtitle, this.icon);
}

class _DesktopSidebar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  const _DesktopSidebar({
    required this.selectedIndex,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: 226,
      color: colors.surface,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(Icons.hub_rounded, color: colors.primary, size: 25),
              ),
              const SizedBox(width: 11),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'TwinGuard',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                      ),
                    ),
                    Text(
                      'EDGE PLATFORM',
                      style: TextStyle(fontSize: 9, letterSpacing: 1.4),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 30),
          Padding(
            padding: const EdgeInsets.only(left: 10, bottom: 12),
            child: Text(
              'WORKSPACE',
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: 10,
                letterSpacing: 1.4,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: _navigationItems.length,
              itemBuilder: (context, index) {
                final item = _navigationItems[index];
                final selected = selectedIndex == index;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    selected: selected,
                    selectedTileColor: colors.primary.withValues(alpha: 0.13),
                    leading: Icon(
                      item.icon,
                      color: selected
                          ? colors.primary
                          : colors.onSurfaceVariant,
                    ),
                    title: Text(
                      item.label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                    onTap: () => onSelected(index),
                  ),
                );
              },
            ),
          ),
          Divider(color: colors.outlineVariant),
          const SizedBox(height: 10),
          const Text(
            'TwinGuard Edge',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
          ),
          Text(
            'Private network platform  |  v0.4.0',
            style: TextStyle(fontSize: 10, color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
