import 'package:flutter/material.dart';

import '../app/app_theme.dart';
import '../features/dashboard/dashboard_page.dart';
import '../features/devices/device_inventory_page.dart';
import '../features/modules/module_page.dart';

class _NavigationItem {
  final String label;
  final IconData icon;

  const _NavigationItem(this.label, this.icon);
}

const _navigationItems = [
  _NavigationItem('Overview', Icons.dashboard_rounded),
  _NavigationItem('Devices', Icons.devices_other_rounded),
  _NavigationItem('Topology', Icons.hub_rounded),
  _NavigationItem('Monitoring', Icons.monitor_heart_rounded),
  _NavigationItem('Security', Icons.shield_rounded),
  _NavigationItem('Remote Access', Icons.cloud_rounded),
];

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int selectedIndex = 0;

  late final List<Widget> pages = [
    const DashboardPage(),
    const DeviceInventoryPage(),
    const TopologyPage(),
      title: 'Network Topology',
      subtitle: 'Explore verified network relationships.',
      description:
          'Topology visualization will be connected to the network intelligence engine.',
      status: 'Topology engine not connected',
      icon: Icons.hub_rounded,
      capabilities: [
        'Logical network topology',
        'LLDP and CDP neighbor relationships',
        'VLAN visualization',
        'Department grouping',
        'Relationship confidence and evidence',
      ],
    ),
    const ModulePage(
      title: 'Live Monitoring',
      subtitle: 'Monitor network interfaces and telemetry.',
      description: 'Live telemetry collectors are not yet integrated.',
      status: 'Telemetry not connected',
      icon: Icons.monitor_heart_rounded,
      capabilities: [
        'Local interface traffic',
        'Router and switch telemetry',
        'Network events and history',
        'Fault and anomaly detection',
      ],
    ),
    const ModulePage(
      title: 'Security Intelligence',
      subtitle: 'Investigate endpoint and infrastructure threats.',
      description: 'Endpoint security integrations are not yet active.',
      status: 'Security engine not connected',
      icon: Icons.shield_rounded,
      capabilities: [
        'Security alert management',
        'Endpoint process and file evidence',
        'SHA-256 investigation',
        'Digital signature verification',
        'Audited security response actions',
      ],
    ),
    const ModulePage(
      title: 'Remote Management',
      subtitle: 'Manage authorized remote infrastructure.',
      description:
          'Tailscale is disabled in the current backend configuration.',
      status: 'Remote connectivity disabled',
      icon: Icons.cloud_rounded,
      capabilities: [
        'Tailscale node inventory',
        'Private remote connectivity',
        'Authorized SSH and RDP sessions',
        'Least-privilege access',
        'Remote action audit logs',
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 900) {
          return Scaffold(
            body: SafeArea(
              child: Row(
                children: [
                  _DesktopSidebar(
                    selectedIndex: selectedIndex,
                    onSelected: (index) {
                      setState(() => selectedIndex = index);
                    },
                  ),
                  Expanded(
                    child: IndexedStack(index: selectedIndex, children: pages),
                  ),
                ],
              ),
            ),
          );
        }

        return Scaffold(
          body: SafeArea(
            child: IndexedStack(index: selectedIndex, children: pages),
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: selectedIndex,
            labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
            onDestinationSelected: (index) {
              setState(() => selectedIndex = index);
            },
            backgroundColor: TwinGuardTheme.panel,
            indicatorColor: TwinGuardTheme.accent.withValues(alpha: 0.17),
            destinations: _navigationItems.map((item) {
              return NavigationDestination(
                icon: Icon(item.icon),
                selectedIcon: Icon(item.icon, color: TwinGuardTheme.accent),
                label: item.label,
              );
            }).toList(),
          ),
        );
      },
    );
  }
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
    return Container(
      width: 248,
      color: TwinGuardTheme.panel,
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: TwinGuardTheme.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(
                  Icons.hub_rounded,
                  color: TwinGuardTheme.accent,
                  size: 25,
                ),
              ),
              const SizedBox(width: 11),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'TwinGuard',
                      style: TextStyle(
                        color: TwinGuardTheme.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                      ),
                    ),
                    Text(
                      'EDGE PLATFORM',
                      style: TextStyle(
                        color: TwinGuardTheme.textSecondary,
                        fontSize: 9,
                        letterSpacing: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 30),
          const Padding(
            padding: EdgeInsets.only(left: 10, bottom: 12),
            child: Text(
              'WORKSPACE',
              style: TextStyle(
                color: TwinGuardTheme.textSecondary,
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
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => onSelected(index),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 13,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? TwinGuardTheme.accent.withValues(alpha: 0.13)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            item.icon,
                            size: 20,
                            color: selected
                                ? TwinGuardTheme.accent
                                : TwinGuardTheme.textSecondary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              item.label,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: selected
                                    ? TwinGuardTheme.textPrimary
                                    : TwinGuardTheme.textSecondary,
                              ),
                            ),
                          ),
                          if (selected)
                            const Icon(
                              Icons.circle,
                              size: 7,
                              color: TwinGuardTheme.accent,
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const Divider(color: TwinGuardTheme.border),
          const SizedBox(height: 10),
          const Text(
            'TwinGuard Edge',
            style: TextStyle(
              fontSize: 11,
              color: TwinGuardTheme.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'Application preview • v0.2.0',
            style: TextStyle(fontSize: 10, color: TwinGuardTheme.textSecondary),
          ),
        ],
      ),
    );
  }
}
