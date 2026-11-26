import 'package:flutter/material.dart';

import '../../app/app_theme.dart';
import '../../widgets/page_frame.dart';

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    return PageFrame(
      title: 'Network Overview',
      subtitle: 'Your centralized infrastructure intelligence dashboard.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _WelcomePanel(),
          const SizedBox(height: 26),
          const _SectionTitle('Infrastructure Summary'),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;

              final cardWidth = width >= 1050
                  ? (width - 36) / 4
                  : width >= 620
                  ? (width - 12) / 2
                  : width;

              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: cardWidth,
                    child: const _MetricCard(
                      title: 'Total Devices',
                      value: '—',
                      detail: 'Awaiting inventory API',
                      icon: Icons.devices_rounded,
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: const _MetricCard(
                      title: 'Active Devices',
                      value: '—',
                      detail: 'Awaiting live discovery',
                      icon: Icons.wifi_rounded,
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: const _MetricCard(
                      title: 'Security Alerts',
                      value: '—',
                      detail: 'Awaiting security engine',
                      icon: Icons.shield_rounded,
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: const _MetricCard(
                      title: 'Network Events',
                      value: '—',
                      detail: 'Awaiting event service',
                      icon: Icons.bolt_rounded,
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 28),
          const _SectionTitle('Operational Modules'),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth >= 700
                  ? (constraints.maxWidth - 12) / 2
                  : constraints.maxWidth;

              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: width,
                    child: const _ModuleCard(
                      title: 'Network Discovery',
                      description: 'Device discovery and inventory engine.',
                      status: 'Not implemented',
                      icon: Icons.travel_explore_rounded,
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: const _ModuleCard(
                      title: 'SNMP Monitoring',
                      description: 'Managed switch and router telemetry.',
                      status: 'Not connected',
                      icon: Icons.router_rounded,
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: const _ModuleCard(
                      title: 'Tailscale Connectivity',
                      description: 'Private infrastructure connectivity.',
                      status: 'Disabled',
                      icon: Icons.vpn_lock_rounded,
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: const _ModuleCard(
                      title: 'Endpoint Security',
                      description: 'Endpoint evidence and security analysis.',
                      status: 'Not implemented',
                      icon: Icons.security_rounded,
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 28),
          const _SectionTitle('System Information'),
          const SizedBox(height: 14),
          const _InformationPanel(),
        ],
      ),
    );
  }
}

class _WelcomePanel extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF18364A), Color(0xFF14243B)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: TwinGuardTheme.border),
      ),
      child: Wrap(
        spacing: 20,
        runSpacing: 18,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const SizedBox(
            width: 310,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Welcome to TwinGuard',
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w700,
                    color: TwinGuardTheme.textPrimary,
                  ),
                ),
                SizedBox(height: 9),
                Text(
                  'One platform to understand, monitor and '
                  'secure your connected infrastructure.',
                  style: TextStyle(
                    height: 1.5,
                    color: TwinGuardTheme.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: TwinGuardTheme.accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(15),
            ),
            child: const Icon(
              Icons.hub_rounded,
              color: TwinGuardTheme.accent,
              size: 38,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;

  const _SectionTitle(this.title);

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: const TextStyle(
        color: TwinGuardTheme.textPrimary,
        fontWeight: FontWeight.w700,
        fontSize: 17,
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  final String title;
  final String value;
  final String detail;
  final IconData icon;

  const _MetricCard({
    required this.title,
    required this.value,
    required this.detail,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: TwinGuardTheme.panel,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: TwinGuardTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: TwinGuardTheme.accent, size: 20),
              const Spacer(),
              const Icon(
                Icons.more_horiz_rounded,
                color: TwinGuardTheme.textSecondary,
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            value,
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w700,
              color: TwinGuardTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: TwinGuardTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            detail,
            style: const TextStyle(
              fontSize: 11,
              color: TwinGuardTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ModuleCard extends StatelessWidget {
  final String title;
  final String description;
  final String status;
  final IconData icon;

  const _ModuleCard({
    required this.title,
    required this.description,
    required this.status,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: TwinGuardTheme.panel,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: TwinGuardTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: TwinGuardTheme.accent, size: 23),
          const SizedBox(height: 14),
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: TwinGuardTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            description,
            style: const TextStyle(
              fontSize: 12,
              color: TwinGuardTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(
              color: TwinGuardTheme.panelLight,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              status,
              style: const TextStyle(
                fontSize: 10,
                color: TwinGuardTheme.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InformationPanel extends StatelessWidget {
  const _InformationPanel();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: TwinGuardTheme.panel,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: TwinGuardTheme.border),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _InformationRow(label: 'Application', value: 'TwinGuard Edge'),
          Divider(height: 24),
          _InformationRow(label: 'Frontend', value: 'Flutter'),
          Divider(height: 24),
          _InformationRow(
            label: 'Backend',
            value: 'FastAPI - Integration pending',
          ),
          Divider(height: 24),
          _InformationRow(label: 'Database', value: 'SQLite - Local backend'),
          Divider(height: 24),
          _InformationRow(
            label: 'Monitoring',
            value: 'No live telemetry connected',
          ),
        ],
      ),
    );
  }
}

class _InformationRow extends StatelessWidget {
  final String label;
  final String value;

  const _InformationRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 12,
      runSpacing: 5,
      alignment: WrapAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: TwinGuardTheme.textSecondary,
            fontSize: 12,
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            color: TwinGuardTheme.textPrimary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
