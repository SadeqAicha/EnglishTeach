import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'token_storage.dart';
import '../api/api_client.dart' show kBaseUrl;
import '../cache/app_cache.dart';

class AuthUser {
  final String id;
  final String email;
  final String displayName;
  final String role; // 'Teacher' or 'Student'
  final String? avatar;

  const AuthUser({
    required this.id,
    required this.email,
    required this.displayName,
    required this.role,
    this.avatar,
  });

  factory AuthUser.fromJson(Map<String, dynamic> json) => AuthUser(
        id: json['user_id'] ?? json['id'],
        email: json['email'],
        displayName: json['display_name'],
        role: json['role'],
        avatar: json['avatar'] as String?,
      );

  AuthUser copyWith({String? displayName, Object? avatar = _sentinel}) {
    return AuthUser(
      id: id,
      email: email,
      displayName: displayName ?? this.displayName,
      role: role,
      avatar: identical(avatar, _sentinel) ? this.avatar : avatar as String?,
    );
  }

  static const _sentinel = Object();

  bool get isTeacher => role == 'Teacher';
  bool get isStudent => role == 'Student';
}

class AuthState {
  final AuthUser? user;
  final bool isLoading;

  const AuthState({this.user, this.isLoading = false});

  bool get isAuthenticated => user != null;
}

class AuthNotifier extends StateNotifier<AuthState> {
  final TokenStorage _storage;

  AuthNotifier(this._storage) : super(const AuthState(isLoading: true)) {
    _init();
  }

  Future<void> _init() async {
    final access = await _storage.getAccessToken();
    if (access == null) {
      state = const AuthState();
      return;
    }
    // Token exists â€” restore user by calling /auth/me/
    try {
      final dio = Dio(BaseOptions(
        baseUrl: kBaseUrl,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $access',
        },
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 10),
      ));
      final resp = await dio.get('/auth/me/');
      state = AuthState(user: AuthUser.fromJson({
        'user_id':      resp.data['user_id'],
        'email':        resp.data['email'],
        'display_name': resp.data['display_name'],
        'role':         resp.data['role'],
        'avatar':       resp.data['avatar'],
      }));
    } catch (_) {
      // Token invalid/expired â€” clear and show login
      await _storage.clearTokens();
      state = const AuthState();
    }
  }

  Future<void> login({
    required Map<String, dynamic> userData,
    required String accessToken,
    required String refreshToken,
  }) async {
    await _storage.saveTokens(accessToken: accessToken, refreshToken: refreshToken);
    state = AuthState(user: AuthUser.fromJson(userData));
  }

  void updateDisplayName(String displayName) {
    final u = state.user;
    if (u == null) return;
    state = AuthState(user: u.copyWith(displayName: displayName));
  }

  void updateAvatar(String? avatar) {
    final u = state.user;
    if (u == null) return;
    state = AuthState(user: u.copyWith(avatar: avatar));
  }

  Future<void> logout() async {
    AppCache.clear();
    await _storage.clearTokens();
    state = const AuthState();
  }
}

final authStateProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  return AuthNotifier(ref.read(tokenStorageProvider));
});
