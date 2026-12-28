import 'package:flutter_test/flutter_test.dart';
import 'package:tiny_gate_app/models/management_snapshot.dart';

void main() {
  test('GatewayInfo parses extended health and power telemetry', () {
    final info = GatewayInfo.fromJson({
      'gateway_id': 'tinygate-dev',
      'hostname': 'tinygate-fe0b',
      'instance_name': 'TinyGate-fe0b',
      'firmware': '0.1.0',
      'boot_id': 'boot_101',
      'boot_counter': 101,
      'wifi_connected': true,
      'ip': '192.168.5.227',
      'port': 8080,
      'zigbee_ready': true,
      'mqtt_connected': true,
      'power_state': 'armed',
      'soc_temp_c': 48.2,
      'free_heap_bytes': 70436,
      'device_count': 2,
    });
    expect(info.mqttConnected, isTrue);
    expect(info.powerState, 'armed');
    expect(info.socTempC, closeTo(48.2, 0.01));
    expect(info.freeHeapBytes, 70436);
  });

  test('ManagedProperty formats numbers cleanly and booleans in Chinese', () {
    final temp = ManagedProperty.fromJson('temperature', {
      'value': 25.020000457763672,
      'unit': 'degC',
      'label': 'TEMP',
      'display_unit': ' C',
    });
    final pwr = ManagedProperty.fromJson('power', {
      'value': true,
      'unit': '',
      'label': 'PWR',
      'display_unit': '',
    });
    expect(temp.formattedValue, '25.02');
    expect(pwr.formattedValue, '开');
  });
}
