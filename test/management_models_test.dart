import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nsd/nsd.dart' as nsd;
import 'package:tiny_gate_app/models/lan_gateway.dart';
import 'package:tiny_gate_app/models/management_snapshot.dart';
import 'package:tiny_gate_app/screens/home_screen.dart';
import 'package:tiny_gate_app/screens/management_screen.dart';
import 'package:tiny_gate_app/services/app_settings.dart';
import 'package:tiny_gate_app/services/management_api.dart';

void main() {
  test('parses mDNS service records into a management base URL', () {
    final service = nsd.Service(
      name: 'TinyGate-fe0b',
      type: '_tinygate._tcp',
      host: 'tinygate-fe0b.local.',
      port: 8080,
      addresses: [InternetAddress('192.168.5.227')],
      txt: {
        'gw': Uint8List.fromList(utf8.encode('tinygate-dev')),
        'path': Uint8List.fromList(utf8.encode('/api/v1')),
        'fw': Uint8List.fromList(utf8.encode('0.1.0')),
      },
    );
    final gateway = LanGateway.fromService(service);
    expect(gateway, isNotNull);
    expect(gateway!.gatewayId, 'tinygate-dev');
    expect(gateway.firmware, '0.1.0');
    expect(gateway.hostname, 'tinygate-fe0b.local');
    expect(gateway.baseUrl, 'http://192.168.5.227:8080/api/v1');
  });

  test('rejects services without a resolved IPv4 address or port', () {
    final service = nsd.Service(
      name: 'TinyGate-fe0b',
      type: '_tinygate._tcp',
      host: 'tinygate-fe0b.local',
      port: 8080,
      addresses: const [],
    );
    expect(LanGateway.fromService(service), isNull);
  });

  test('parses info and dynamic device properties', () {
    final snapshot = GatewayManagementSnapshot.fromJson(
      {
        'schema_version': 1,
        'gateway_id': 'tinygate-dev',
        'hostname': 'tinygate-fe0b',
        'instance_name': 'TinyGate-fe0b',
        'firmware': '0.1.0',
        'boot_id': 'boot_53',
        'boot_counter': 53,
        'wifi_connected': true,
        'ip': '192.168.5.227',
        'port': 8080,
        'zigbee_ready': true,
        'device_count': 1,
      },
      {
        'schema_version': 1,
        'devices': [
          {
            'device_id': 'zb_c8da29fffe0b5a64',
            'online': true,
            'endpoints': {
              '1': {
                'properties': {
                  'temperature': {
                    'value': 22.05,
                    'unit': 'degC',
                    'label': 'TEMP',
                    'display_unit': ' C',
                  },
                  'humidity': {
                    'value': 48.0,
                    'unit': '%RH',
                    'label': 'RH',
                    'display_unit': ' %RH',
                  },
                  'illuminance': {
                    'value': 912.5,
                    'unit': 'lux',
                    'label': 'LUX',
                    'display_unit': ' lx',
                  },
                },
              },
            },
          },
        ],
      },
    );
    expect(snapshot.info.gatewayId, 'tinygate-dev');
    expect(snapshot.info.wifiConnected, isTrue);
    expect(snapshot.info.zigbeeReady, isTrue);
    expect(snapshot.devices, hasLength(1));
    final device = snapshot.devices.first;
    expect(device.online, isTrue);
    expect(device.endpoints.first.properties, hasLength(3));
    final temperature = device.endpoints.first.properties.firstWhere(
      (property) => property.name == 'temperature',
    );
    expect(temperature.formattedValue, '22.05');
    expect(temperature.unit, 'degC');

    final humidity = ManagedProperty.fromJson('humidity', {
      'value': 48.0,
      'unit': '%RH',
      'label': 'RH',
      'display_unit': ' %RH',
    });
    expect(humidity.formattedValue, '48');

    final power = ManagedProperty.fromJson('power', {
      'value': true,
      'unit': '',
      'label': 'PWR',
      'display_unit': '',
    });
    expect(power.isBool, isTrue);
    expect(power.formattedValue, '开');
  });

  test('parses BLE brightness and rejects invalid ranges', () {
    final device = ManagedDevice.fromJson({
      'device_id': 'ble_3cdc75723ee6',
      'online': true,
      'endpoints': {
        '1': {
          'properties': {
            'brightness': {'value': 42, 'unit': '%', 'label': '亮度'},
          },
        },
      },
    });
    expect(device.isBle, isTrue);
    expect(device.protocolLabel, 'BLE 控制器');
    expect(device.endpoints.single.properties.single.brightnessValue, 42);
    expect(
      ManagedProperty.fromJson('brightness', {'value': 101}).brightnessValue,
      isNull,
    );
    expect(
      ManagedProperty.fromJson('brightness', {
        'value': double.nan,
      }).brightnessValue,
      isNull,
    );
    expect(
      ManagedProperty.fromJson('brightness', {'value': -1}).brightnessValue,
      isNull,
    );
  });

  test(
    'posts exact brightness and power command JSON and parses errors',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final requests = <Map<String, dynamic>>[];
      final contentLengths = <int>[];
      final transferEncodings = <String?>[];
      final statuses = <int>[202, 202, 422, 400];
      final serverDone = server.listen((request) async {
        final body = await utf8.decoder.bind(request).join();
        requests.add(jsonDecode(body) as Map<String, dynamic>);
        contentLengths.add(request.contentLength);
        transferEncodings.add(
          request.headers.value(HttpHeaders.transferEncodingHeader),
        );
        final status = statuses.removeAt(0);
        request.response.statusCode = status;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          status == 202
              ? jsonEncode({'command_id': 'lan-test', 'status': 'accepted'})
              : jsonEncode({
                  'error': {'code': 'bad', 'message': '指令参数错误'},
                }),
        );
        await request.response.close();
      });
      addTearDown(() async {
        await server.close(force: true);
        await serverDone.cancel();
      });
      final api = const ManagementApi();
      final baseUrl = 'http://${server.address.address}:${server.port}/api/v1';
      expect(
        await api.sendSetBrightness(
          baseUrl: baseUrl,
          deviceId: 'ble_3cdc75723ee6',
          brightness: 50,
        ),
        'lan-test',
      );
      expect(
        await api.sendSetPower(
          baseUrl: baseUrl,
          deviceId: 'zb_test',
          endpoint: 1,
          power: true,
        ),
        'lan-test',
      );
      await expectLater(
        api.sendSetBrightness(
          baseUrl: baseUrl,
          deviceId: 'ble_test',
          brightness: 101,
        ),
        throwsA(
          isA<ManagementApiException>().having(
            (e) => e.message,
            'message',
            contains('0 到 100'),
          ),
        ),
      );
      // Exercise command error JSON parsing for both contract error statuses.
      await expectLater(
        api.sendSetPower(
          baseUrl: baseUrl,
          deviceId: 'zb_test',
          endpoint: 1,
          power: false,
        ),
        throwsA(
          isA<ManagementApiException>().having(
            (e) => e.message,
            'message',
            '指令参数错误',
          ),
        ),
      );
      await expectLater(
        api.sendSetPower(
          baseUrl: baseUrl,
          deviceId: 'zb_test',
          endpoint: 1,
          power: false,
        ),
        throwsA(
          isA<ManagementApiException>().having(
            (e) => e.message,
            'message',
            '指令参数错误',
          ),
        ),
      );
      expect(requests[0], {
        'device_id': 'ble_3cdc75723ee6',
        'endpoint': 1,
        'action': 'set_brightness',
        'brightness': 50,
        'timeout_ms': 5000,
      });
      expect(requests[1], {
        'device_id': 'zb_test',
        'endpoint': 1,
        'action': 'set_power',
        'power': true,
        'timeout_ms': 5000,
      });
      for (var index = 0; index < 2; index++) {
        expect(
          contentLengths[index],
          utf8.encode(jsonEncode(requests[index])).length,
        );
        expect(
          transferEncodings[index]?.toLowerCase(),
          isNot(contains('chunked')),
        );
      }
    }, _RealHttpOverrides()),
  );

  testWidgets(
    'BLE brightness slider sends command; offline and Zigbee stay read-only',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final api = _FakeManagementApi(_snapshot());
      await tester.pumpWidget(
        MaterialApp(
          home: ManagementScreen(gateway: _gateway, api: api),
        ),
      );
      await tester.pump();
      expect(find.byType(Slider), findsOneWidget);
      await tester.drag(find.byType(Slider), const Offset(40, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      expect(api.brightnessCalls, isNotEmpty);

      api.snapshot = _snapshot(bleOnline: false);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
      expect(find.text('设备离线，暂不可调光'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Zigbee sensor properties render as text without a slider', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ManagementScreen(
          gateway: _gateway,
          api: _FakeManagementApi(_snapshot(ble: false)),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(Slider), findsNothing);
    expect(find.textContaining('22.5'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('BLE quick toggle sends off and restores the previous level', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _FakeManagementApi(_snapshot());
    await tester.pumpWidget(
      MaterialApp(
        home: ManagementScreen(gateway: _gateway, api: api),
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('关闭'));
    await tester.pump();
    expect(api.brightnessCalls, contains(0));
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pump();
    await tester.tap(find.byTooltip('恢复亮度'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pump();
    expect(api.brightnessCalls, contains(42));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('AppSettings.normalizeCloudUrl validates and normalizes URLs', () {
    expect(
      AppSettings.normalizeCloudUrl('192.168.5.11:8000/'),
      'http://192.168.5.11:8000',
    );
    expect(
      AppSettings.normalizeCloudUrl(' https://example.com:8443/ '),
      'https://example.com:8443',
    );
    expect(AppSettings.normalizeCloudUrl(''), isNull);
    expect(AppSettings.normalizeCloudUrl('ftp://192.168.5.11'), isNull);
  });

  testWidgets(
    'Scheme A defaults to Cloud mode with zero LAN polling, and switches cleanly to LAN',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _FakeManagementApi(_snapshot());
      var renderedCloudUrl = '';
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            api: api,
            initialGateways: const [_gateway],
            disableDiscovery: true,
            loadPersistedSettings: false,
            initialCloudUrl: AppSettings.stagingCloudUrl,
            cloudViewBuilder: (_, url, _, _, _) {
              renderedCloudUrl = url;
              return Center(child: Text('CLOUD:$url'));
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(renderedCloudUrl, AppSettings.stagingCloudUrl);
      expect(find.text('CLOUD:http://192.168.5.11:8000'), findsOneWidget);
      expect(api.fetchCalls, 0);

      // Switch to LAN fallback mode -> loads & controls devices
      await tester.tap(find.text('局域网'));
      await tester.pump();
      await tester.pump();
      expect(api.fetchCalls, greaterThan(0));
      expect(find.text('我的设备'), findsOneWidget);
      expect(find.text('ble_3cdc75723ee6'), findsOneWidget);
      expect(find.byType(Slider), findsOneWidget);
      await tester.drag(find.byType(Slider), const Offset(40, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      await tester.pump();
      expect(api.brightnessCalls, isNotEmpty);

      // Open '+' add/settings sheet
      await tester.tap(find.byTooltip('添加网关或配网'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('扫描二维码配网'), findsOneWidget);
      expect(find.text('手动输入配网码'), findsOneWidget);
      expect(find.text('输入网关 IP 直连'), findsOneWidget);
      expect(find.text('设置云端控制台地址'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

const _gateway = LanGateway(
  name: 'TinyGate',
  hostname: 'tinygate.local',
  ip: '127.0.0.1',
  port: 8080,
  gatewayId: 'tinygate-test',
  path: '/api/v1',
  firmware: '0.1.0',
  instanceName: 'TinyGate',
);

GatewayManagementSnapshot _snapshot({
  bool bleOnline = true,
  bool ble = true,
  int brightness = 42,
}) => GatewayManagementSnapshot.fromJson(
  {
    'gateway_id': 'tinygate-test',
    'hostname': 'tinygate',
    'instance_name': 'TinyGate',
    'firmware': '0.1.0',
    'boot_id': 'boot',
    'wifi_connected': true,
    'ip': '127.0.0.1',
    'port': 8080,
    'zigbee_ready': true,
  },
  {
    'devices': [
      if (ble)
        {
          'device_id': 'ble_3cdc75723ee6',
          'online': bleOnline,
          'endpoints': {
            '1': {
              'properties': {
                'brightness': {
                  'value': brightness,
                  'unit': '%',
                  'label': '亮度',
                  'display_unit': '%',
                },
              },
            },
          },
        }
      else
        {
          'device_id': 'zb_sensor',
          'online': true,
          'endpoints': {
            '1': {
              'properties': {
                'temperature': {
                  'value': 22.5,
                  'unit': 'degC',
                  'label': '温度',
                  'display_unit': ' C',
                },
              },
            },
          },
        },
    ],
  },
);

class _FakeManagementApi extends ManagementApi {
  _FakeManagementApi(this.snapshot);
  GatewayManagementSnapshot snapshot;
  final brightnessCalls = <int>[];
  int fetchCalls = 0;

  @override
  Future<GatewayManagementSnapshot> fetchSnapshot(String baseUrl) async {
    fetchCalls++;
    return snapshot;
  }

  @override
  Future<String?> sendSetBrightness({
    required String baseUrl,
    required String deviceId,
    int endpoint = 1,
    required int brightness,
    int timeoutMs = 5000,
  }) async {
    brightnessCalls.add(brightness);
    snapshot = _snapshot(brightness: brightness);
    return 'lan-fake';
  }
}

class _RealHttpOverrides extends HttpOverrides {}
