import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:dio/dio.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/theme/app_theme.dart';
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() { _loading = true; _error = null; });
    try {
      final dio = ref.read(dioProvider);
      final loginResp = await dio.post('/auth/login/', data: {
        'email': _emailCtrl.text.trim(),
        'password': _passCtrl.text,
      });
      final access  = loginResp.data['access_token'] as String;
      final refresh = loginResp.data['refresh_token'] as String;

      // Fetch profile with the new token using the shared Dio instance
      String role = 'Student';
      String displayName = _emailCtrl.text.trim().split('@').first;
      String userId = 'unknown';
      try {
        final profileDio = Dio(BaseOptions(
          baseUrl: kBaseUrl,
          headers: {'Authorization': 'Bearer $access'},
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ));
        final meResp = await profileDio.get('/auth/me/');
        role        = meResp.data['role']         as String;
        displayName = meResp.data['display_name'] as String;
        userId      = meResp.data['user_id']      as String;
      } catch (_) {}

      await ref.read(authStateProvider.notifier).login(
        userData: {'user_id': userId, 'email': _emailCtrl.text.trim(),
                   'display_name': displayName, 'role': role},
        accessToken: access,
        refreshToken: refresh,
      );
    } on DioException catch (e) {
      final data = e.response?.data;
      String msg = 'Invalid credentials.';
      if (data is Map) {
        msg = (data['non_field_errors'] as List?)?.first?.toString() ??
              data['detail']?.toString() ?? msg;
      }
      setState(() { _error = msg; });
    } finally {
      setState(() { _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(children: [
        // Blue curved top
        Positioned(
          top: 0, left: 0, right: 0,
          child: Container(
            height: 260,
            decoration: const BoxDecoration(
              gradient: AppTheme.headerGradient,
              borderRadius: BorderRadius.only(
                bottomLeft: Radius.circular(40),
                bottomRight: Radius.circular(40),
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: const Center(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.school_rounded, size: 56, color: Colors.white),
                  SizedBox(height: 12),
                  Text('TeachEnglish',
                      style: TextStyle(color: Colors.white, fontSize: 28,
                          fontWeight: FontWeight.bold)),
                  Text('Intelligent English Learning',
                      style: TextStyle(color: Colors.white70, fontSize: 14)),
                ]),
              ),
            ),
          ),
        ),
        // Form card
        Positioned.fill(
          top: 220,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(28),
                boxShadow: AppTheme.softShadow,
              ),
              child: Form(
                key: _formKey,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('Welcome back', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppTheme.primaryDark)),
                  const SizedBox(height: 4),
                  const Text('Sign in to continue', style: TextStyle(color: Colors.grey)),
                  const SizedBox(height: 24),
                  if (_error != null)
                    Container(
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.red.shade200),
                      ),
                      child: Text(_error!, style: const TextStyle(color: Colors.red)),
                    ),
                  TextFormField(
                    controller: _emailCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      prefixIcon: Icon(Icons.email_outlined, color: AppTheme.primaryDark),
                    ),
                    keyboardType: TextInputType.emailAddress,
                    validator: (v) => (v == null || !v.contains('@')) ? 'Enter a valid email' : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _passCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Password',
                      prefixIcon: Icon(Icons.lock_outline, color: AppTheme.primaryDark),
                    ),
                    obscureText: true,
                    validator: (v) => (v == null || v.length < 8) ? 'Min 8 characters' : null,
                  ),
                  const SizedBox(height: 28),
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      onPressed: _loading ? null : _login,
                      child: _loading
                          ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                          : const Text('Login', style: TextStyle(fontSize: 16)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: () => context.go('/register'),
                    child: const Text("Don't have an account? Register"),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
