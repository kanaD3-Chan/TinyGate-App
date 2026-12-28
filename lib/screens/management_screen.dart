import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/lan_gateway.dart';
import '../models/management_snapshot.dart';
import '../services/management_api.dart';
import '../theme/app_theme.dart';
import '../widgets/app_buttons.dart';
import '../widgets/aurora_background.dart';
import '../widgets/glass_card.dart';
import '../widgets/device_control_card.dart';
import '../widgets/pill_badge.dart';

/// LAN management page reached from the home-screen mDNS gateway list.
class ManagementScreen extends StatefulWidget {
  const ManagementScreen({
    super.key,
    required this.gateway,
    this.api = const ManagementApi(),
  });

  final LanGateway gateway;
  final ManagementApi api;

  @override
  State<ManagementScreen> createState() => _ManagementScreenState();
}

class _ManagementScreenState extends State<ManagementScreen> {
  GatewayManagementSnapshot? _snapshot;
  String? _error;
  bool _loading = true;
  bool _refreshing = false;
  bool _sendingCommand = false;
  bool _openingZigbeeJoin = false;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      unawaited(_load(silent: true));
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (_refreshing) return;
    _refreshing = true;
    if (!silent && mounted) {
      setState(() {
        _loading = _snapshot == null;
        _error = null;
      });
    }
    try {
      final snapshot = await widget.api.fetchSnapshot(widget.gateway.baseUrl);
      if (!mounted) return;
      setState(() {
        _snapshot = snapshot;
        _error = null;
        _loading = false;
      });
    } on ManagementApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _sendPower({
    required ManagedDevice device,
    required ManagedEndpoint endpoint,
    required bool power,
  }) async {
    if (_sendingCommand) return;
    final parsedEndpoint = int.tryParse(endpoint.endpoint);
    if (parsedEndpoint == null) return;
    setState(() => _sendingCommand = true);
    try {
      await widget.api.sendSetPower(
        baseUrl: widget.gateway.baseUrl,
        deviceId: device.deviceId,
        endpoint: parsedEndpoint,
        power: power,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(power ? '已下发开启指令，等待设备回报状态…' : '已下发关闭指令，等待设备回报状态…'),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await _load(silent: true);
    } on ManagementApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _sendingCommand = false);
    }
  }

  Future<bool> _sendBrightness({
    required ManagedDevice device,
    required ManagedEndpoint endpoint,
    required int brightness,
  }) async {
    if (_sendingCommand || !device.online) return false;
    final parsedEndpoint = int.tryParse(endpoint.endpoint);
    if (parsedEndpoint == null) return false;
    setState(() => _sendingCommand = true);
    try {
      await widget.api.sendSetBrightness(
        baseUrl: widget.gateway.baseUrl,
        deviceId: device.deviceId,
        endpoint: parsedEndpoint,
        brightness: brightness,
      );
      if (!mounted) return false;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('亮度指令已下发')));
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await _load(silent: true);
      return true;
    } on ManagementApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
      return false;
    } finally {
      if (mounted) setState(() => _sendingCommand = false);
    }
  }

  Future<void> _openZigbeeJoin() async {
    if (_openingZigbeeJoin) return;
    setState(() => _openingZigbeeJoin = true);
    try {
      await widget.api.requestZigbeePermitJoin(widget.gateway.baseUrl);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已开放 Zigbee 入网窗口（60 秒）')),
      );
    } on ManagementApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _openingZigbeeJoin = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: Row(
                  children: [
                    GlassIconButton(
                      icon: Icons.arrow_back_rounded,
                      tooltip: '返回首页',
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '管理网关',
                            style: TextStyle(
                              fontFamily: AppTypography.sans,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                              color: AppColors.text,
                            ),
                          ),
                          Text(
                            '${widget.gateway.ip}:${widget.gateway.port}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.monoText(
                              fontSize: 11.5,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    GlassIconButton(
                      icon: Icons.refresh_rounded,
                      tooltip: '立即刷新',
                      onPressed: () => unawaited(_load()),
                    ),
                  ],
                ),
              ),
              Expanded(child: _buildBody()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading && _snapshot == null) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: 28,
              child: CircularProgressIndicator(
                strokeWidth: 2.6,
                valueColor: AlwaysStoppedAnimation(AppColors.accentBright),
              ),
            ),
            SizedBox(height: 14),
            Text('正在连接局域网网关…', style: AppTypography.body),
          ],
        ),
      );
    }

    final snapshot = _snapshot;
    if (snapshot == null) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: GlassCard(
              padding: const EdgeInsets.fromLTRB(22, 26, 22, 24),
              child: Column(
                children: [
                  Container(
                    width: 66,
                    height: 66,
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: AppColors.warning.withValues(alpha: 0.30),
                      ),
                    ),
                    child: const Icon(
                      Icons.wifi_off_rounded,
                      color: AppColors.warning,
                      size: 30,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '无法连接网关',
                    style: AppTypography.title.copyWith(fontSize: 17),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _error ?? '请确认手机与网关仍在同一个 Wi-Fi 下。',
                    textAlign: TextAlign.center,
                    style: AppTypography.body,
                  ),
                  const SizedBox(height: 20),
                  PrimaryButton(
                    label: '重新连接',
                    icon: Icons.refresh_rounded,
                    onPressed: () => unawaited(_load()),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final info = snapshot.info;
    final devices = snapshot.devices;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 36),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _GatewayCard(
                info: info,
                gateway: widget.gateway,
                openingZigbeeJoin: _openingZigbeeJoin,
                onOpenZigbeeJoin: _openZigbeeJoin,
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                _InlineNotice(
                  message: '刷新失败，显示上次数据：$_error',
                  tone: AppColors.warning,
                  icon: Icons.cloud_off_rounded,
                ),
              ],
              const SizedBox(height: 22),
              Row(
                children: [
                  const Expanded(
                    child: Text('已接入设备', style: AppTypography.title),
                  ),
                  PillBadge(
                    label: '${devices.length} 个',
                    tone: PillTone.violet,
                    compact: true,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (devices.isEmpty)
                const _NoDevicesCard()
              else
                for (var index = 0; index < devices.length; index++) ...[
                  DeviceControlCard(
                    device: devices[index],
                    busy: _sendingCommand,
                    onSetBrightness: (endpoint, value) => _sendBrightness(
                      device: devices[index],
                      endpoint: endpoint,
                      brightness: value,
                    ),
                    onTogglePower: (endpoint, value) => unawaited(
                      _sendPower(
                        device: devices[index],
                        endpoint: endpoint,
                        power: value,
                      ),
                    ),
                  ),
                  if (index != devices.length - 1) const SizedBox(height: 12),
                ],
              const SizedBox(height: 20),
              const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.sync_rounded, size: 14, color: AppColors.muted),
                  SizedBox(width: 6),
                  Text('每 3 秒自动刷新 · 局域网直连', style: AppTypography.caption),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GatewayCard extends StatelessWidget {
  const _GatewayCard({
    required this.info,
    required this.gateway,
    required this.openingZigbeeJoin,
    required this.onOpenZigbeeJoin,
  });

  final GatewayInfo info;
  final LanGateway gateway;
  final bool openingZigbeeJoin;
  final VoidCallback onOpenZigbeeJoin;

  String _powerLabel(String state) {
    return switch (state) {
      'armed' => '已布防（外电正常）',
      'unarmed' => '待布防（USB 供电）',
      'mains_lost' => '外部掉电·保存中',
      'safe_off' => '安全关机就绪',
      _ => '未接入',
    };
  }

  @override
  Widget build(BuildContext context) {
    final online = info.wifiConnected;
    return GlassCard(
      padding: const EdgeInsets.all(18),
      glowColor: online ? AppColors.accent : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF5EEAD4),
                      AppColors.accentBright,
                      AppColors.accent,
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.accent.withValues(alpha: 0.28),
                      blurRadius: 20,
                      spreadRadius: -3,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.hub_rounded,
                  color: AppColors.onAccent,
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'TINYGATE 网关',
                            style: AppTypography.caption,
                          ),
                        ),
                        PillBadge(
                          label: online ? '在线' : '离线',
                          showDot: true,
                          tone: online ? PillTone.success : PillTone.warning,
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      info.gatewayId,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.heading.copyWith(fontSize: 19),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${info.instanceName} · ${info.hostname}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.monoText(
                        fontSize: 11.5,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SoftPanel(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Column(
              children: [
                _InfoRow(label: 'IP 地址', value: info.ip ?? gateway.ip),
                const Divider(height: 1),
                _InfoRow(label: '服务端口', value: '${info.port}'),
                const Divider(height: 1),
                _InfoRow(label: '固件版本', value: 'v${info.firmware}'),
                const Divider(height: 1),
                _InfoRow(
                  label: 'Zigbee 协调器',
                  value: info.zigbeeReady ? '已就绪' : '未就绪',
                  valueColor: info.zigbeeReady
                      ? AppColors.accentBright
                      : AppColors.warning,
                ),
                if (info.mqttConnected != null) ...[
                  const Divider(height: 1),
                  _InfoRow(
                    label: '云端 MQTT',
                    value: info.mqttConnected! ? '已连接' : '未连接',
                    valueColor: info.mqttConnected!
                        ? AppColors.accentBright
                        : AppColors.warning,
                  ),
                ],
                if (info.powerState != null) ...[
                  const Divider(height: 1),
                  _InfoRow(
                    label: '掉电保持',
                    value: _powerLabel(info.powerState!),
                  ),
                ],
                if (info.socTempC != null) ...[
                  const Divider(height: 1),
                  _InfoRow(
                    label: '芯片温度',
                    value: '${info.socTempC!.toStringAsFixed(1)} °C',
                  ),
                ],
                if (info.freeHeapBytes != null) ...[
                  const Divider(height: 1),
                  _InfoRow(
                    label: '可用内存',
                    value: '${(info.freeHeapBytes! / 1024).round()} KiB',
                  ),
                ],
                const Divider(height: 1),
                _InfoRow(label: '启动计数', value: '${info.bootCounter}'),
              ],
            ),
          ),
          if (info.zigbeeReady) ...[
            const SizedBox(height: 12),
            SecondaryButton(
              label: openingZigbeeJoin ? '正在开放入网…' : '开放 Zigbee 入网 (60s)',
              icon: Icons.radar_rounded,
              onPressed: openingZigbeeJoin ? null : onOpenZigbeeJoin,
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.valueColor = AppColors.text,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          Expanded(child: Text(label, style: AppTypography.caption)),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.monoText(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: valueColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NoDevicesCard extends StatelessWidget {
  const _NoDevicesCard();

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Column(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: AppColors.violet.withValues(alpha: 0.11),
              borderRadius: BorderRadius.circular(15),
            ),
            child: const Icon(
              Icons.sensors_off_rounded,
              color: AppColors.violet,
              size: 24,
            ),
          ),
          const SizedBox(height: 12),
          Text('网关还没有发现设备', style: AppTypography.title.copyWith(fontSize: 15)),
          const SizedBox(height: 4),
          const Text(
            '让 Zigbee 传感器入网或通过 BLE 连接控制器后，这里会自动显示它的属性。',
            textAlign: TextAlign.center,
            style: AppTypography.caption,
          ),
        ],
      ),
    );
  }
}

class _InlineNotice extends StatelessWidget {
  const _InlineNotice({
    required this.message,
    required this.tone,
    required this.icon,
  });

  final String message;
  final Color tone;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: tone.withValues(alpha: 0.26)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: tone),
          const SizedBox(width: 10),
          Expanded(child: Text(message, style: AppTypography.caption)),
        ],
      ),
    );
  }
}
