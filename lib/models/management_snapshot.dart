/// Parsed responses from the gateway local management API (`/api/v1`).
class GatewayInfo {
  const GatewayInfo({
    required this.gatewayId,
    required this.hostname,
    required this.instanceName,
    required this.firmware,
    required this.bootId,
    required this.bootCounter,
    required this.wifiConnected,
    required this.ip,
    required this.port,
    required this.zigbeeReady,
    required this.deviceCount,
    this.mqttConnected,
    this.powerState,
    this.socTempC,
    this.freeHeapBytes,
  });

  final String gatewayId;
  final String hostname;
  final String instanceName;
  final String firmware;
  final String bootId;
  final int bootCounter;
  final bool wifiConnected;
  final String? ip;
  final int port;
  final bool zigbeeReady;
  final int deviceCount;
  final bool? mqttConnected;
  final String? powerState;
  final double? socTempC;
  final int? freeHeapBytes;

  static GatewayInfo fromJson(Map<String, dynamic> json) {
    return GatewayInfo(
      gatewayId: json['gateway_id'] as String? ?? 'unknown',
      hostname: json['hostname'] as String? ?? '',
      instanceName: json['instance_name'] as String? ?? '',
      firmware: json['firmware'] as String? ?? '',
      bootId: json['boot_id'] as String? ?? '',
      bootCounter: (json['boot_counter'] as num?)?.toInt() ?? 0,
      wifiConnected: json['wifi_connected'] as bool? ?? false,
      ip: json['ip'] as String?,
      port: (json['port'] as num?)?.toInt() ?? 0,
      zigbeeReady: json['zigbee_ready'] as bool? ?? false,
      deviceCount: (json['device_count'] as num?)?.toInt() ?? 0,
      mqttConnected: json['mqtt_connected'] as bool?,
      powerState: json['power_state'] as String?,
      socTempC: (json['soc_temp_c'] as num?)?.toDouble(),
      freeHeapBytes: (json['free_heap_bytes'] as num?)?.toInt(),
    );
  }
}

class ManagedProperty {
  const ManagedProperty({
    required this.name,
    required this.value,
    required this.unit,
    required this.label,
    required this.displayUnit,
  });

  final String name;
  final Object? value;
  final String unit;
  final String label;
  final String displayUnit;

  bool get isBool => value is bool;

  int? get brightnessValue {
    final current = value;
    if (current is! num) return null;
    final number = current.toDouble();
    if (!number.isFinite || number < 0 || number > 100) return null;
    return number.round();
  }

  static ManagedProperty fromJson(String name, Map<String, dynamic> json) {
    return ManagedProperty(
      name: name,
      value: json['value'],
      unit: json['unit'] as String? ?? '',
      label: json['label'] as String? ?? name,
      displayUnit: json['display_unit'] as String? ?? '',
    );
  }

  String get formattedValue {
    final current = value;
    if (current is bool) return current ? '开' : '关';
    if (current is num) {
      final number = current.toDouble();
      if (number.isNaN || number.isInfinite) return '—';
      final text = number.toStringAsFixed(2);
      return text.replaceFirst(RegExp(r'\.?0+$'), '');
    }
    if (current is String) return current;
    return '—';
  }
}

class ManagedEndpoint {
  const ManagedEndpoint({required this.endpoint, required this.properties});

  final String endpoint;
  final List<ManagedProperty> properties;

  static ManagedEndpoint fromJson(String endpoint, Map<String, dynamic> json) {
    final rawProperties = json['properties'];
    final properties = <ManagedProperty>[];
    if (rawProperties is Map) {
      for (final entry in rawProperties.entries) {
        if (entry.value is Map) {
          properties.add(
            ManagedProperty.fromJson(
              entry.key.toString(),
              Map<String, dynamic>.from(entry.value as Map),
            ),
          );
        }
      }
    }
    return ManagedEndpoint(endpoint: endpoint, properties: properties);
  }
}

class ManagedDevice {
  const ManagedDevice({
    required this.deviceId,
    required this.online,
    required this.endpoints,
  });

  final String deviceId;
  final bool online;
  final List<ManagedEndpoint> endpoints;

  bool get isBle => deviceId.startsWith('ble_');
  String get protocolLabel => isBle ? 'BLE 控制器' : 'Zigbee 设备';

  static ManagedDevice fromJson(Map<String, dynamic> json) {
    final rawEndpoints = json['endpoints'];
    final endpoints = <ManagedEndpoint>[];
    if (rawEndpoints is Map) {
      for (final entry in rawEndpoints.entries) {
        if (entry.value is Map) {
          endpoints.add(
            ManagedEndpoint.fromJson(
              entry.key.toString(),
              Map<String, dynamic>.from(entry.value as Map),
            ),
          );
        }
      }
    }
    return ManagedDevice(
      deviceId: json['device_id'] as String? ?? 'unknown',
      online: json['online'] as bool? ?? false,
      endpoints: endpoints,
    );
  }
}

class GatewayManagementSnapshot {
  const GatewayManagementSnapshot({required this.info, required this.devices});

  final GatewayInfo info;
  final List<ManagedDevice> devices;

  static GatewayManagementSnapshot fromJson(
    Map<String, dynamic> infoJson,
    Map<String, dynamic> devicesJson,
  ) {
    final rawDevices = devicesJson['devices'];
    final devices = <ManagedDevice>[];
    if (rawDevices is List) {
      for (final item in rawDevices) {
        if (item is Map) {
          devices.add(ManagedDevice.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    return GatewayManagementSnapshot(
      info: GatewayInfo.fromJson(infoJson),
      devices: devices,
    );
  }
}
