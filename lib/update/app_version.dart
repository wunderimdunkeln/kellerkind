/// Version of this build, injected by the release workflow via
/// `--dart-define=KELLERKIND_VERSION=1.0.42`. Empty in local/dev builds,
/// which disables the update check.
const String kBuildVersion = String.fromEnvironment('KELLERKIND_VERSION');

/// Simple dotted version (`1.0.42`), compared part by part.
class AppVersion implements Comparable<AppVersion> {
  AppVersion(List<int> parts) : parts = List.unmodifiable(parts);

  final List<int> parts;

  /// Accepts `1.0.42`, `v1.0.42` and `1.0.42+42` (build suffix ignored).
  static AppVersion? tryParse(String? raw) {
    if (raw == null) return null;
    var s = raw.trim();
    if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
    s = s.split('+').first.split('-').first;
    if (s.isEmpty) return null;
    final parts = <int>[];
    for (final p in s.split('.')) {
      final n = int.tryParse(p);
      if (n == null || n < 0) return null;
      parts.add(n);
    }
    return AppVersion(parts);
  }

  @override
  int compareTo(AppVersion other) {
    final len = parts.length > other.parts.length
        ? parts.length
        : other.parts.length;
    for (var i = 0; i < len; i++) {
      final a = i < parts.length ? parts[i] : 0;
      final b = i < other.parts.length ? other.parts[i] : 0;
      if (a != b) return a.compareTo(b);
    }
    return 0;
  }

  bool operator >(AppVersion other) => compareTo(other) > 0;

  @override
  bool operator ==(Object other) =>
      other is AppVersion && compareTo(other) == 0;

  @override
  int get hashCode => Object.hashAll(parts);

  @override
  String toString() => parts.join('.');
}
