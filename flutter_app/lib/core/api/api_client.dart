import 'dart:async';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../auth/token_storage.dart';
import '../auth/auth_state.dart';

const String kBaseUrl = 'http://192.168.0.107:8000/api';
//const String kBaseUrl = 'https://coo4869.pythonanywhere.com/api';

/// Incrementing this counter triggers refresh on both Home and Content providers.
final contentRefreshTickProvider = StateProvider<int>((ref) => 0);

void triggerContentRefresh(WidgetRef ref) {
  ref.read(contentRefreshTickProvider.notifier).state++;
}

/// Resolves a backend media path like `/media/covers/...` against [kBaseUrl]'s origin.
String? resolveMediaUrl(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final trimmed = raw.trim();
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return trimmed;
  }
  final apiUri = Uri.parse(kBaseUrl);
  final origin = '${apiUri.scheme}://${apiUri.authority}';
  final path = trimmed.startsWith('/') ? trimmed : '/$trimmed';
  return '$origin$path';
}

/// Uploads a cover image to a `/.../cover/` endpoint and returns its URL.
Future<String?> uploadCoverImage(
  Dio dio, {
  required String endpoint,
  required Uint8List bytes,
  required String filename,
}) async {
  final formData = FormData.fromMap({
    'file': MultipartFile.fromBytes(bytes, filename: filename),
  });
  final resp = await dio.post(
    endpoint,
    data: formData,
    options: Options(contentType: 'multipart/form-data'),
  );
  if (resp.data is Map) {
    return resp.data['cover_image'] as String?;
  }
  return null;
}

/// Removes a cover image via DELETE on a `/.../cover/` endpoint.
Future<void> deleteCoverImage(Dio dio, {required String endpoint}) async {
  await dio.delete(endpoint);
}

/// Uploads an attachment (image or document) to a `/.../attachment(s)/` endpoint.
Future<Map<String, dynamic>?> uploadAttachment(
  Dio dio, {
  required String endpoint,
  required Uint8List bytes,
  required String filename,
}) async {
  final formData = FormData.fromMap({
    'file': MultipartFile.fromBytes(bytes, filename: filename),
  });
  final resp = await dio.post(
    endpoint,
    data: formData,
    options: Options(contentType: 'multipart/form-data'),
  );
  if (resp.data is Map) {
    return Map<String, dynamic>.from(resp.data as Map);
  }
  return null;
}

/// Deletes an attachment via DELETE.
Future<void> deleteAttachment(Dio dio, {required String endpoint}) async {
  await dio.delete(endpoint);
}

final dioProvider = Provider<Dio>((ref) {
  final dio = Dio(BaseOptions(
    baseUrl: kBaseUrl,
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 30),
    headers: {'Content-Type': 'application/json'},
  ));
  dio.interceptors.add(AuthInterceptor(ref));
  return dio;
});

class AuthInterceptor extends Interceptor {
  final Ref _ref;

  bool _isRefreshing = false;
  // Requests that arrived while a refresh was in progress wait here.
  final List<Completer<String>> _queue = [];

  AuthInterceptor(this._ref);

  @override
  void onRequest(
      RequestOptions options, RequestInterceptorHandler handler) async {
    final storage = _ref.read(tokenStorageProvider);
    final accessToken = await storage.getAccessToken();
    if (accessToken != null) {
      options.headers['Authorization'] = 'Bearer $accessToken';
    }
    handler.next(options);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    if (err.response?.statusCode != 401) {
      handler.next(err);
      return;
    }

    // Another refresh is already running â€” queue this request.
    if (_isRefreshing) {
      final completer = Completer<String>();
      _queue.add(completer);
      try {
        final newToken = await completer.future;
        final opts = err.requestOptions;
        opts.headers['Authorization'] = 'Bearer $newToken';
        final retryResp = await Dio(BaseOptions(baseUrl: kBaseUrl)).fetch(opts);
        handler.resolve(retryResp);
      } catch (_) {
        handler.next(err);
      }
      return;
    }

    // This request is first â€” do the refresh.
    _isRefreshing = true;
    try {
      final storage = _ref.read(tokenStorageProvider);
      final refreshToken = await storage.getRefreshToken();
      if (refreshToken == null) {
        _failQueue(err);
        _logout();
        handler.next(err);
        return;
      }

      final refreshDio = Dio(BaseOptions(baseUrl: kBaseUrl));
      final resp = await refreshDio.post(
        '/auth/token/refresh/',
        data: {'refresh_token': refreshToken},
      );
      final newAccess = resp.data['access_token'] as String;
      final newRefresh = resp.data['refresh_token'] as String;
      await storage.saveTokens(accessToken: newAccess, refreshToken: newRefresh);

      // Unblock queued requests with the new token.
      _resolveQueue(newAccess);

      // Retry the original request.
      final opts = err.requestOptions;
      opts.headers['Authorization'] = 'Bearer $newAccess';
      final retryResp =
          await Dio(BaseOptions(baseUrl: kBaseUrl)).fetch(opts);
      handler.resolve(retryResp);
    } catch (_) {
      _failQueue(err);
      _logout();
      handler.next(err);
    } finally {
      _isRefreshing = false;
    }
  }

  void _resolveQueue(String token) {
    for (final c in _queue) {
      c.complete(token);
    }
    _queue.clear();
  }

  void _failQueue(DioException err) {
    for (final c in _queue) {
      c.completeError(err);
    }
    _queue.clear();
  }

  void _logout() {
    _ref.read(authStateProvider.notifier).logout();
  }
}
