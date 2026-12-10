/// Lightweight in-memory stale-while-revalidate cache.
///
/// Screens read cached data synchronously in `initState` so re-entering a
/// previously visited screen renders immediately with zero loading spinner,
/// while a silent background fetch updates the UI if anything changed.
class AppCache {
  AppCache._();

  static final Map<String, dynamic> _store = {};

  static T? get<T>(String key) {
    final val = _store[key];
    return val is T ? val : null;
  }

  static void set(String key, dynamic value) {
    _store[key] = value;
  }

  static void remove(String key) {
    _store.remove(key);
  }

  static void removePrefix(String prefix) {
    _store.removeWhere((k, _) => k.startsWith(prefix));
  }

  static void clear() {
    _store.clear();
  }
}
