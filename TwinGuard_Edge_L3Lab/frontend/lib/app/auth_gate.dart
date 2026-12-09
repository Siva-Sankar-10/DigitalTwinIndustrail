import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../services/auth_session.dart';
import '../services/api_server_config.dart';
import 'app_shell.dart';

class AuthGate extends StatefulWidget {
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  const AuthGate({
    super.key,
    required this.themeMode,
    required this.onThemeModeChanged,
  });

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _serverUrl = TextEditingController();
  bool _checking = true;
  bool _busy = false;
  bool _connecting = false;
  bool _passwordVisible = false;
  String? _error;
  String? _connectionNotice;

  @override
  void initState() {
    super.initState();
    _serverUrl.text = ApiServerConfig.baseUrl;
    AuthSession.instance.changes.addListener(_sessionChanged);
    _checkSession();
  }

  void _sessionChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    AuthSession.instance.changes.removeListener(_sessionChanged);
    _username.dispose();
    _password.dispose();
    _serverUrl.dispose();
    super.dispose();
  }

  Future<void> _checkSession() async {
    try {
      await AuthSession.instance.loadCurrentUser();
    } catch (error) {
      _error = error.toString();
    }
    if (!mounted) return;
    setState(() => _checking = false);
  }

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AuthSession.instance.signIn(_username.text.trim(), _password.text);
      if (!mounted) return;
      setState(() => _busy = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _busy = false;
      });
    }
  }

  Future<void> _connectServer() async {
    setState(() {
      _connecting = true;
      _error = null;
      _connectionNotice = null;
    });
    try {
      final normalized = ApiServerConfig.normalize(_serverUrl.text);
      final response = await http
          .get(Uri.parse('$normalized/auth/status'))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(
          'The backend responded with HTTP ${response.statusCode}.',
        );
      }
      await ApiServerConfig.save(normalized);
      await AuthSession.instance.loadCurrentUser();
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _connectionNotice = 'Backend connected. Sign in with your lab account.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _error =
            'Could not connect to the backend. Confirm the server address, '
            'same Wi-Fi network, and that the lab launcher is running. $error';
      });
    }
  }

  Future<void> _changeServerAddress() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Backend connection'),
        content: TextField(
          controller: _serverUrl,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'Backend URL', hintText: 'http://192.168.1.20:8765'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Save and connect')),
        ],
      ),
    );
    if (result == true && mounted) await _connectServer();
  }

  void _signOut() {
    AuthSession.instance.signOut();
    setState(() {
      _password.clear();
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(
        backgroundColor: Color(0xFFF3F6FA),
        body: Center(
          child: CircularProgressIndicator(color: Color(0xFF087F6B)),
        ),
      );
    }
    final session = AuthSession.instance;
    if (session.isSignedIn) {
      return AppShell(
        themeMode: widget.themeMode,
        onThemeModeChanged: widget.onThemeModeChanged,
        sessionUser: session.user!,
        onLogout: _signOut,
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF3F6FA),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 820;
            return Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(wide ? 36 : 18),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1080),
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(26),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x14203347),
                          blurRadius: 40,
                          offset: Offset(0, 18),
                        ),
                      ],
                    ),
                    child: wide
                        ? IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  flex: 5,
                                  child: _brandPanel(compact: false),
                                ),
                                Expanded(
                                  flex: 6,
                                  child: _signInPanel(compact: false),
                                ),
                              ],
                            ),
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _brandPanel(compact: true),
                              _signInPanel(compact: true),
                            ],
                          ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _brandPanel({required bool compact}) => Container(
    padding: EdgeInsets.all(compact ? 25 : 46),
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF103B54), Color(0xFF087F6B), Color(0xFF0B665E)],
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 54,
          height: 54,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(17),
            border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
          ),
          child: const Icon(
            Icons.shield_rounded,
            color: Colors.white,
            size: 30,
          ),
        ),
        const SizedBox(height: 24),
        const Text(
          'TwinGuard Edge',
          style: TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.2,
          ),
        ),
        SizedBox(height: compact ? 12 : 22),
        Text(
          'See your network.\nStay ahead of risk.',
          style: TextStyle(
            color: Colors.white,
            fontSize: compact ? 26 : 34,
            height: 1.12,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'A focused workspace for device visibility, network evidence and security review.',
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.82),
            fontSize: 14,
            height: 1.55,
          ),
        ),
        const SizedBox(height: 26),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: const [
            _AccessPill(icon: Icons.hub_outlined, label: 'Network visibility'),
            _AccessPill(
              icon: Icons.lock_outline_rounded,
              label: 'Role protected',
            ),
          ],
        ),
      ],
    ),
  );

  Widget _signInPanel({required bool compact}) => Padding(
    padding: EdgeInsets.all(compact ? 25 : 50),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Text(
          'Welcome back',
          style: TextStyle(
            color: Color(0xFF172334),
            fontSize: 27,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.45,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Sign in with your authorized lab account.',
          style: TextStyle(color: Color(0xFF637287), fontSize: 14),
        ),
        const SizedBox(height: 30),
        Align(
          alignment: Alignment.centerLeft,
          child: Wrap(spacing: 8, children: [
            OutlinedButton.icon(
              onPressed: _connecting ? null : _connectServer,
              icon: _connecting ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.link_rounded, size: 18),
              label: Text(_connecting ? 'Connecting…' : 'Connect to backend'),
            ),
            TextButton(onPressed: _connecting ? null : _changeServerAddress, child: const Text('Change server')),
          ]),
        ),
        const SizedBox(height: 20),
        const _FieldLabel('Username'),
        const SizedBox(height: 8),
        TextField(
          controller: _username,
          autofocus: false,
          textInputAction: TextInputAction.next,
          style: const TextStyle(color: Color(0xFF172334)),
          decoration: _authInputDecoration(
            hint: 'Enter your username',
            icon: Icons.person_outline_rounded,
          ),
        ),
        const SizedBox(height: 20),
        const _FieldLabel('Password'),
        const SizedBox(height: 8),
        TextField(
          controller: _password,
          obscureText: !_passwordVisible,
          onSubmitted: (_) => _busy ? null : _signIn(),
          style: const TextStyle(color: Color(0xFF172334)),
          decoration: _authInputDecoration(
            hint: 'Enter your password',
            icon: Icons.lock_outline_rounded,
            suffix: IconButton(
              tooltip: _passwordVisible ? 'Hide password' : 'Show password',
              onPressed: () =>
                  setState(() => _passwordVisible = !_passwordVisible),
              icon: Icon(
                _passwordVisible
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                color: const Color(0xFF718096),
                size: 20,
              ),
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF1F0),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: const Color(0xFFFECACA)),
            ),
            child: Text(
              _error!,
              style: const TextStyle(color: Color(0xFFB42318), fontSize: 13),
            ),
          ),
        ],
        if (_connectionNotice != null) ...[
          const SizedBox(height: 10),
          Text(
            _connectionNotice!,
            style: const TextStyle(color: Color(0xFF087F6B), fontSize: 13),
          ),
        ],
        const SizedBox(height: 24),
        SizedBox(
          height: 50,
          child: FilledButton(
            onPressed: _busy ? null : _signIn,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF087F6B),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13),
              ),
              textStyle: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
            child: _busy
                ? const SizedBox.square(
                    dimension: 19,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('Sign in securely'),
                      SizedBox(width: 8),
                      Icon(Icons.arrow_forward_rounded, size: 18),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 18),
        const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.verified_user_outlined,
              size: 15,
              color: Color(0xFF087F6B),
            ),
            SizedBox(width: 7),
            Flexible(
              child: Text(
                'Protected session · Expires after 30 minutes',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF718096), fontSize: 12),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  InputDecoration _authInputDecoration({
    required String hint,
    required IconData icon,
    Widget? suffix,
  }) => InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: Color(0xFF9AA6B2), fontSize: 14),
    prefixIcon: Icon(icon, color: const Color(0xFF718096), size: 20),
    suffixIcon: suffix,
    filled: true,
    fillColor: const Color(0xFFF8FAFC),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(13),
      borderSide: const BorderSide(color: Color(0xFFDCE3EB)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(13),
      borderSide: const BorderSide(color: Color(0xFFDCE3EB)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(13),
      borderSide: const BorderSide(color: Color(0xFF087F6B), width: 1.5),
    ),
  );
}

class _FieldLabel extends StatelessWidget {
  final String label;

  const _FieldLabel(this.label);

  @override
  Widget build(BuildContext context) => Text(
    label,
    style: const TextStyle(
      color: Color(0xFF344054),
      fontSize: 13,
      fontWeight: FontWeight.w700,
    ),
  );
}

class _AccessPill extends StatelessWidget {
  final IconData icon;
  final String label;

  const _AccessPill({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.11),
      borderRadius: BorderRadius.circular(30),
      border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: Colors.white),
        const SizedBox(width: 7),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}
