import 'dart:convert';
import 'dart:io';

import '../models/management_snapshot.dart';

class ManagementApiException implements Exception {
  const ManagementApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// HTTP client for a gateway's local management API.
class ManagementApi {
  const ManagementApi();

  Future<GatewayManagementSnapshot> fetchSnapshot(String baseUrl) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 4)
      ..idleTimeout = const Duration(seconds: 2);
    try {
      final infoFuture = _getJson(client, '$baseUrl/info');
      final devicesFuture = _getJson(client, '$baseUrl/devices');
      final info = await infoFuture;
      final devices = await devicesFuture;
      return GatewayManagementSnapshot.fromJson(info, devices);
    } on ManagementApiException {
      rethrow;
    } catch (error) {
      throw ManagementApiException('无法连接网关：$error');
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> sendSetPower({
    required String baseUrl,
    required String deviceId,
    required int endpoint,
    required bool power,
    int timeoutMs = 5000,
  }) async {
    return _postCommand(baseUrl, {
      'device_id': deviceId,
      'endpoint': endpoint,
      'action': 'set_power',
      'power': power,
      'timeout_ms': timeoutMs,
    });
  }

  Future<String?> sendSetBrightness({
    required String baseUrl,
    required String deviceId,
    int endpoint = 1,
    required int brightness,
    int timeoutMs = 5000,
  }) async {
    if (brightness < 0 || brightness > 100) {
      throw const ManagementApiException('亮度必须在 0 到 100 之间');
    }
    return _postCommand(baseUrl, {
      'device_id': deviceId,
      'endpoint': endpoint,
      'action': 'set_brightness',
      'brightness': brightness,
      'timeout_ms': timeoutMs,
    });
  }

  Future<void> requestZigbeePermitJoin(String baseUrl) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 4)
      ..idleTimeout = const Duration(seconds: 2);
    try {
      final request = await client
          .postUrl(Uri.parse('$baseUrl/zigbee/permit_join'))
          .timeout(const Duration(seconds: 5));
      request.headers.set(HttpHeaders.connectionHeader, 'close');
      request.contentLength = 0;
      final response = await request.close().timeout(
        const Duration(seconds: 6),
      );
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != 202 && response.statusCode != 200) {
        throw ManagementApiException(
          _errorMessage(body) ?? '开放入网失败（HTTP ${response.statusCode}）',
        );
      }
    } on ManagementApiException {
      rethrow;
    } catch (error) {
      throw ManagementApiException('请求 Zigbee 入网失败：$error');
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> _postCommand(
    String baseUrl,
    Map<String, Object?> payload,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 4)
      ..idleTimeout = const Duration(seconds: 2);
    try {
      final request = await client
          .postUrl(Uri.parse('$baseUrl/commands'))
          .timeout(const Duration(seconds: 5));
      final bytes = utf8.encode(jsonEncode(payload));
      request.headers.set(HttpHeaders.connectionHeader, 'close');
      request.headers.contentType = ContentType.json;
      request.contentLength = bytes.length;
      request.add(bytes);
      final response = await request.close().timeout(
        const Duration(seconds: 6),
      );
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != 202 && response.statusCode != 200) {
        throw ManagementApiException(
          _errorMessage(body) ?? '网关拒绝指令（HTTP ${response.statusCode}）',
        );
      }
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['command_id'] is String) {
        return decoded['command_id'] as String;
      }
      return null;
    } on ManagementApiException {
      rethrow;
    } catch (error) {
      throw ManagementApiException('发送控制指令失败：$error');
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> _getJson(HttpClient client, String url) async {
    final request = await client
        .getUrl(Uri.parse(url))
        .timeout(const Duration(seconds: 5));
    request.headers.set(HttpHeaders.connectionHeader, 'close');
    final response = await request.close().timeout(const Duration(seconds: 6));
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode != 200) {
      throw ManagementApiException(
        _errorMessage(body) ?? '请求失败（HTTP ${response.statusCode}）',
      );
    }
    final decoded = jsonDecode(body);
    if (decoded is! Map) {
      throw const ManagementApiException('网关返回了无效的 JSON');
    }
    return Map<String, dynamic>.from(decoded);
  }

  String? _errorMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error'] is Map) {
        final error = decoded['error'] as Map;
        final message = error['message'];
        if (message is String && message.isNotEmpty) return message;
      }
    } catch (_) {}
    return null;
  }
}
