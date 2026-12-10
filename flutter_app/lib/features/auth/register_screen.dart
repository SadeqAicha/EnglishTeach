import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:dio/dio.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/theme/app_theme.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});
  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _nameCtrl  = TextEditingController();
  final _passCtrl  = TextEditingController();
  String _role = 'Student';
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _emailCtrl.dispose(); _nameCtrl.dispose(); _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() { _loading = true; _error = null; });
    try {
      final dio = ref.read(dioProvider);
      final regResp = await dio.post('/auth/register/', data: {
        'email': _emailCtrl.text.trim(),
        'password': _passCtrl.text,
        'display_name': _nameCtrl.text.trim(),
        'role': _role,
      });
      final loginResp = await dio.post('/auth/login/', data: {
        'email': _emailCtrl.text.trim(), 'password': _passCtrl.text,
      });
      await ref.read(authStateProvider.notifier).login(
        userData: {
          'user_id': regResp.data['user_id'],
          'email': regResp.data['email'],
          'display_name': regResp.data['display_name'],
          'role': regResp.data['role'],
        },
        accessToken: loginResp.data['access_token'],
        refreshToken: loginResp.data['refresh_token'],
      );
    } on DioException catch (e) {
      final data = e.response?.data;
      setState(() {
        _error = data?['email']?.first ?? data?['password']?.first ??
                 data?['detail'] ?? 'Registration failed.';
      });
    } finally {
      setState(() { _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(children: [
        Positioned(
          top: 0, left: 0, right: 0,
          child: Container(
            height: 200,
            decoration: BoxDecoration(
              gradient: AppTheme.headerGradient,
              borderRadius: const BorderRadius.only(
                bottomLeft: Radius.circular(40), bottomRight: Radius.circular(40),
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: const Center(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.person_add_alt_1_rounded, size: 48, color: Colors.white),
                  SizedBox(height: 8),
                  Text('Create Account', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
                ]),
              ),
            ),
          ),
        ),
        Positioned.fill(
          top: 170,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 40),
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
                  const Text('Join TeachEnglish', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppTheme.primaryDark)),
                  const SizedBox(height: 20),
                  if (_error != null)
                    Container(
                      padding: const EdgeInsets.all(12), margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(color: Colors.red.shade50, borderRadius: BorderRadius.circular(12)),
                      child: Text(_error!, style: const TextStyle(color: Colors.red)),
                    ),
                  TextFormField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(labelText: 'Display Name', prefixIcon: Icon(Icons.badge_outlined, color: AppTheme.primaryDark)),
                    validator: (v) => v == null || v.isEmpty ? 'Required' : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _emailCtrl,
                    decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.email_outlined, color: AppTheme.primaryDark)),
                    keyboardType: TextInputType.emailAddress,
                    validator: (v) => v == null || !v.contains('@') ? 'Enter a valid email' : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _passCtrl,
                    decoration: const InputDecoration(labelText: 'Password', prefixIcon: Icon(Icons.lock_outline, color: AppTheme.primaryDark)),
                    obscureText: true,
                    validator: (v) => v == null || v.length < 8 ? 'Min 8 characters' : null,
                  ),
                  const SizedBox(height: 14),
                  // Role selector — round icon buttons like travel UI
                  const Text('I am a:', style: TextStyle(fontWeight: FontWeight.w600, color: AppTheme.mutedForeground)),
                  const SizedBox(height: 10),
                  Row(children: [
                    _RoleChip(label: 'Teacher', icon: Icons.school_outlined, selected: _role == 'Teacher', onTap: () => setState(() => _role = 'Teacher')),
                    const SizedBox(width: 12),
                    _RoleChip(label: 'Student', icon: Icons.person_outline, selected: _role == 'Student', onTap: () => setState(() => _role = 'Student')),
                  ]),
                  const SizedBox(height: 28),
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      onPressed: _loading ? null : _register,
                      child: _loading
                          ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                          : const Text('Create Account', style: TextStyle(fontSize: 16)),
                    ),
                  ),
                  TextButton(onPressed: () => context.go('/login'), child: const Text('Already have an account? Login')),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class _RoleChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  const _RoleChip({required this.label, required this.icon, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            color: selected ? AppTheme.primaryDark : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? AppTheme.primaryDark : AppTheme.emptyIcon, width: 1.5),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, color: selected ? Colors.white : AppTheme.primaryDark, size: 28),
            const SizedBox(height: 4),
            Text(label, style: TextStyle(color: selected ? Colors.white : AppTheme.primaryDark, fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}
