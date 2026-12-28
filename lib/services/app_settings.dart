import 'package:shared_preferences/shared_preferences.dart';

import '../models/lan_gateway.dart';

/// Persisted lightweight app settings (cloud console URL + manual LAN IPs).
class AppSettings {
  static const String defaultCloudUrl = 'http://39.107.159.76:8000';
  static const String stagingCloudUrl = 'http://192.168.5.11:8000';

  static const String _cloudUrlKey = 'tg_cloud_console_url';
  static const String _manualGatewaysKey = 'tg_manual_lan_gateways';

  /// Normalizes user input into a clean `http(s)://host[:port][/path]` URL, or
  /// returns `null` if invalid.
  static String? normalizeCloudUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    final withScheme = trimmed.contains('://') ? trimmed : 'http://$trimmed';
    final uri = Uri.tryParse(withScheme);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return null;
    }
    final normalized = uri.toString();
    return normalized.endsWith('/') && uri.path == '/'
        ? normalized.substring(0, normalized.length - 1)
        : normalized;
  }

  static Future<String> loadCloudUrl() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_cloudUrlKey);
      if (saved != null) {
        final normalized = normalizeCloudUrl(saved);
        if (normalized != null) {
          return normalized;
        }
      }
    } catch (_) {
      // Tests or unavailable storage fall back cleanly to default.
    }
    return defaultCloudUrl;
  }

  static Future<void> saveCloudUrl(String url) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cloudUrlKey, url);
    } catch (_) {}
  }

  static Future<List<LanGateway>> loadManualGateways() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final entries = prefs.getStringList(_manualGatewaysKey) ?? const [];
      final result = <LanGateway>[];
      for (final entry in entries) {
        final parts = entry.split(':');
        if (parts.length != 2) {
          continue;
        }
        final ip = parts[0].trim();
        final port = int.tryParse(parts[1].trim());
        if (ip.isEmpty || port == null || port < 1 || port > 65535) {
          continue;
        }
        result.add(
          LanGateway(
            name: ip,
            hostname: ip,
            ip: ip,
            port: port,
            gatewayId: null,
            path: '/api/v1',
            firmware: null,
            instanceName: ip,
          ),
        );
      }
      return result;
    } catch (_) {
      return const [];
    }
  }

  static Future<void> saveManualGateways(List<LanGateway> gateways) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = gateways.map((g) => '${g.ip}:${g.port}').toSet().toList();
      await prefs.setStringList(_manualGatewaysKey, encoded);
    } catch (_) {}
  }
}
