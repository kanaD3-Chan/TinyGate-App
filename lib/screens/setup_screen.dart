import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../models/lan_gateway.dart';
import '../models/provisioning_code.dart';
import '../models/provisioning_protocol.dart';
import '../models/terminal_binding.dart';
import '../services/ble_provisioning_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_buttons.dart';
import '../widgets/app_sheet.dart';
import '../widgets/aurora_background.dart';
import '../widgets/glass_card.dart';
import '../widgets/pill_badge.dart';
import '../widgets/provisioning_guide.dart';
import '../widgets/radar_illustration.dart';
import '../widgets/step_track.dart';
import '../widgets/terminal_add_sheet.dart';

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.code});

  final ProvisioningCode code;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  late final BleProvisioningService _service;
  final _wifiFormKey = GlobalKey<FormState>();
  final _ssidController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _wifiSubmitted = false;

  @override
  void initState() {
    super.initState();
    _service = BleProvisioningService(code: widget.code);
    unawaited(_service.connect());
  }

  @override
  void dispose() {
    _ssidController.dispose();
    _passwordController.dispose();
    _service.dispose();
    super.dispose();
  }

  void _submitWifi() {
    setState(() => _wifiSubmitted = true);
    if (!(_wifiFormKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    unawaited(
      _service.writeWifiCredentials(
        ssid: _ssidController.text,
        password: _passwordController.text,
      ),
    );
  }

  Future<void> _startScan() async {
    if (!_service.isReady || _service.scanning || _service.terminalBusy) return;
    final started = await _service.startScan();
    if (!started && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('扫描指令发送失败，请检查蓝牙连接后重试')));
    }
  }

  Future<void> _connectScanned(ScannedTerminal device) async {
    if (_service.terminalBusy || _service.scanning) return;
    final binding = await _service.connectScannedDevice(device);
    if (binding == null && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('连接指令发送失败，请检查蓝牙连接后重试')));
    }
  }

  Future<bool> _changeBrightness(TerminalBinding terminal, int value) async {
    final ok = await _service.setBrightness(terminal.address, value);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('亮度指令发送失败，请检查蓝牙连接后重试')));
    }
    return ok;
  }

  Future<void> _addTerminalManually() async {
    if (_service.terminalBusy || !_service.isReady) return;
    final draft = await showAppSheet<TerminalDraft>(
      context: context,
      title: '手动添加 BLE 终端',
      subtitle: '向网关下发接入指令，由网关连接该外设',
      builder: (_) => const TerminalAddSheet(),
    );
    if (draft == null || !mounted) return;
    final binding = await _service.addTerminal(
      role: draft.role,
      address: draft.address,
      addressType: draft.addressType,
    );
    if (binding == null && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('终端指令发送失败，请检查蓝牙连接后重试')));
    }
  }

  void _reconnect() {
    unawaited(_service.connect());
  }

  List<StepInfo> _steps() {
    final ready = _service.isReady;
    final online = _service.wifiOnline;
    final hasAcceptedTerminal = _service.terminals.any(
      (terminal) =>
          terminal.status == TerminalStatus.connecting ||
          terminal.status == TerminalStatus.connected,
    );
    return [
      StepInfo(
        title: '连接网关',
        icon: Icons.bluetooth_searching_rounded,
        phase: ready || online ? StepPhase.done : StepPhase.active,
      ),
      StepInfo(
        title: 'Wi-Fi 联网',
        icon: Icons.wifi_rounded,
        phase: online
            ? StepPhase.done
            : (ready ? StepPhase.active : StepPhase.upcoming),
      ),
      StepInfo(
        title: '终端接入（可选）',
        icon: Icons.sensors_rounded,
        phase: hasAcceptedTerminal
            ? StepPhase.done
            : (ready ? StepPhase.active : StepPhase.upcoming),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        child: SafeArea(
          child: AnimatedBuilder(
            animation: _service,
            builder: (context, _) {
              return Column(
                children: [
                  _SetupTopBar(
                    onBack: () => Navigator.of(context).maybePop(),
                    onHelp: () => showProvisioningGuide(context),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 36),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 540),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildSummaryCard(),
                              const SizedBox(height: 16),
                              StepTrack(steps: _steps()),
                              const SizedBox(height: 18),
                              if (_service.isReady) ...[
                                _buildWifiCard(),
                                const SizedBox(height: 16),
                                _buildTerminalCard(),
                              ] else if (_service.wifiOnline) ...[
                                _buildWifiCard(),
                                const SizedBox(height: 16),
                                _buildConnectionCard(),
                              ] else
                                _buildConnectionCard(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildSummaryCard() {
    final ready = _service.isReady;
    final link = _service.linkState;
    final pill = switch (link) {
      BleLinkState.idle => const PillBadge(
        label: '等待连接',
        showDot: true,
        tone: PillTone.neutral,
        compact: true,
      ),
      BleLinkState.scanning => const PillBadge(
        label: '搜索中',
        icon: Icons.bluetooth_searching_rounded,
        tone: PillTone.info,
        compact: true,
      ),
      BleLinkState.connecting => const PillBadge(
        label: '连接中',
        icon: Icons.bluetooth_rounded,
        tone: PillTone.info,
        compact: true,
      ),
      BleLinkState.discovering => const PillBadge(
        label: '校验服务',
        icon: Icons.bluetooth_connected_rounded,
        tone: PillTone.info,
        compact: true,
      ),
      BleLinkState.ready => const PillBadge(
        label: 'BLE 已连接',
        icon: Icons.bluetooth_connected_rounded,
        tone: PillTone.success,
        compact: true,
      ),
      BleLinkState.disconnected => const PillBadge(
        label: '连接已断开',
        icon: Icons.bluetooth_disabled_rounded,
        tone: PillTone.warning,
        compact: true,
      ),
      BleLinkState.bluetoothOff => const PillBadge(
        label: '蓝牙未开启',
        icon: Icons.bluetooth_disabled_rounded,
        tone: PillTone.warning,
        compact: true,
      ),
      BleLinkState.permissionDenied => const PillBadge(
        label: '需要蓝牙权限',
        icon: Icons.lock_outline_rounded,
        tone: PillTone.warning,
        compact: true,
      ),
      BleLinkState.unsupported => const PillBadge(
        label: '不支持 BLE',
        icon: Icons.block_rounded,
        tone: PillTone.danger,
        compact: true,
      ),
      BleLinkState.notFound => const PillBadge(
        label: '未发现网关',
        icon: Icons.search_off_rounded,
        tone: PillTone.warning,
        compact: true,
      ),
      BleLinkState.error => const PillBadge(
        label: '连接失败',
        icon: Icons.error_outline_rounded,
        tone: PillTone.danger,
        compact: true,
      ),
    };

    return GlassCard(
      padding: const EdgeInsets.all(18),
      glowColor: ready ? AppColors.accent : null,
      child: Row(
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
                  color: AppColors.accent.withValues(alpha: 0.30),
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
                      child: Text('TINYGATE 网关', style: AppTypography.caption),
                    ),
                    pill,
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  widget.code.gatewayId,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.heading.copyWith(fontSize: 19),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_service.deviceName ?? widget.code.expectedBleName} · token ${widget.code.token}',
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
    );
  }

  Widget _buildConnectionCard() {
    final link = _service.linkState;
    switch (link) {
      case BleLinkState.idle:
      case BleLinkState.scanning:
      case BleLinkState.connecting:
      case BleLinkState.discovering:
        final title = switch (link) {
          BleLinkState.connecting => '正在连接网关',
          BleLinkState.discovering => '正在校验配网服务',
          _ => '正在搜索网关',
        };
        final detail = switch (link) {
          BleLinkState.connecting => '正在建立 BLE 连接，请保持手机靠近网关。',
          BleLinkState.discovering => '已找到网关，正在读取 GATT 服务与状态通知。',
          _ => '正在寻找 ${widget.code.expectedBleName}，请确认网关屏幕显示二维码。',
        };
        return GlassCard(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 24),
          child: Column(
            children: [
              const RadarIllustration(
                size: 136,
                compact: true,
                icon: Icons.bluetooth_searching_rounded,
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: AppTypography.title.copyWith(fontSize: 17),
              ),
              const SizedBox(height: 8),
              Text(
                detail,
                textAlign: TextAlign.center,
                style: AppTypography.body,
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.055),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.10),
                  ),
                ),
                child: Text(
                  widget.code.expectedBleName,
                  style: AppTypography.monoText(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              if (link == BleLinkState.scanning &&
                  _service.nearbyDeviceCount > 0) ...[
                const SizedBox(height: 12),
                Text(
                  '已扫描到 ${_service.nearbyDeviceCount} 个 BLE 设备'
                  '${_service.nearbyDeviceNames.isEmpty ? '' : '：${_service.nearbyDeviceNames.take(4).join('、')}'}',
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption,
                ),
              ],
            ],
          ),
        );
      case BleLinkState.bluetoothOff:
        final isAndroid = defaultTargetPlatform == TargetPlatform.android;
        return _StateCard(
          icon: Icons.bluetooth_disabled_rounded,
          tint: AppColors.warning,
          title: '蓝牙未开启',
          detail: _service.linkDetail ?? '请开启手机蓝牙后重新搜索网关。',
          primaryLabel: isAndroid ? '开启蓝牙并继续' : '重新检测',
          primaryIcon: isAndroid
              ? Icons.bluetooth_rounded
              : Icons.refresh_rounded,
          onPrimary: isAndroid
              ? () => unawaited(_service.enableBluetoothAndRetry())
              : _reconnect,
        );
      case BleLinkState.permissionDenied:
        return _StateCard(
          icon: Icons.lock_outline_rounded,
          tint: AppColors.warning,
          title: '需要蓝牙权限',
          detail: _service.linkDetail ?? '请在系统设置中允许本应用使用蓝牙，然后重新授权。',
          primaryLabel: '重新授权',
          primaryIcon: Icons.refresh_rounded,
          onPrimary: _reconnect,
        );
      case BleLinkState.unsupported:
        return _StateCard(
          icon: Icons.block_rounded,
          tint: AppColors.danger,
          title: '设备不支持 BLE',
          detail: _service.linkDetail ?? '这台设备无法使用低功耗蓝牙搜索网关。',
          primaryLabel: '返回首页',
          primaryIcon: Icons.arrow_back_rounded,
          onPrimary: () => Navigator.of(context).maybePop(),
        );
      case BleLinkState.notFound:
        final nearby = _service.nearbyDeviceNames;
        final hint = nearby.isEmpty
            ? ''
            : '\n附近扫描到 ${_service.nearbyDeviceCount} 个 BLE 设备：${nearby.take(4).join('、')}';
        return _StateCard(
          icon: Icons.search_off_rounded,
          tint: AppColors.cyan,
          title: '没有发现网关',
          detail: '${_service.linkDetail ?? '请确认网关屏幕仍显示二维码，并让手机靠近网关后重试。'}$hint',
          primaryLabel: '重新搜索网关',
          primaryIcon: Icons.refresh_rounded,
          onPrimary: _reconnect,
        );
      case BleLinkState.disconnected:
        return _StateCard(
          icon: Icons.link_off_rounded,
          tint: AppColors.warning,
          title: '连接已断开',
          detail: _service.linkDetail ?? '与网关的 BLE 连接已断开，请重新连接。',
          primaryLabel: '重新连接网关',
          primaryIcon: Icons.bluetooth_connected_rounded,
          onPrimary: _reconnect,
        );
      case BleLinkState.error:
        return _StateCard(
          icon: Icons.error_outline_rounded,
          tint: AppColors.danger,
          title: '连接失败',
          detail: _service.linkDetail ?? '连接网关时出现问题，请重试。',
          primaryLabel: '重新连接',
          primaryIcon: Icons.refresh_rounded,
          onPrimary: _reconnect,
        );
      case BleLinkState.ready:
        return const SizedBox.shrink();
    }
  }

  Widget _buildWifiCard() {
    final phase = _service.wifiPhase;
    final online = phase == WifiPhase.online;
    return GlassCard(
      padding: const EdgeInsets.all(20),
      glowColor: online ? AppColors.accent : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const _SectionIcon(
                icon: Icons.wifi_rounded,
                color: AppColors.cyan,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '连接 Wi-Fi',
                      style: AppTypography.title.copyWith(fontSize: 16.5),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      '网关仅支持 2.4 GHz 网络',
                      style: AppTypography.caption,
                    ),
                  ],
                ),
              ),
              if (online)
                const PillBadge(
                  label: '已联网',
                  icon: Icons.check_circle_rounded,
                  tone: PillTone.success,
                  compact: true,
                ),
            ],
          ),
          const SizedBox(height: 18),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: online
                ? _WifiSuccessView(
                    key: const ValueKey('wifi-online'),
                    ip: _service.ipAddress,
                    ssid: _service.requestedSsid,
                  )
                : _buildWifiForm(phase),
          ),
          if (online && _service.ipAddress != null) ...[
            const SizedBox(height: 14),
            PrimaryButton(
              label: '完成配网，进入设备控制',
              icon: Icons.devices_rounded,
              onPressed: () {
                final ip = _service.ipAddress!;
                Navigator.of(context).pop(
                  LanGateway(
                    name: _service.deviceName ?? widget.code.gatewayId,
                    hostname: _service.deviceName ?? ip,
                    ip: ip,
                    port: 8080,
                    gatewayId: widget.code.gatewayId,
                    path: '/api/v1',
                    firmware: null,
                    instanceName: _service.deviceName ?? widget.code.gatewayId,
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildWifiForm(WifiPhase phase) {
    final busy = phase == WifiPhase.sending || phase == WifiPhase.connecting;
    final statusText = phase == WifiPhase.sending
        ? '正在发送 Wi-Fi 凭据…'
        : '正在连接 ${_service.requestedSsid ?? _ssidController.text}…';

    return Form(
      key: _wifiFormKey,
      child: Column(
        key: const ValueKey('wifi-form'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _ssidController,
            enabled: !busy,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            enableSuggestions: false,
            style: AppTypography.body.copyWith(
              color: AppColors.text,
              fontWeight: FontWeight.w600,
            ),
            decoration: const InputDecoration(
              labelText: 'Wi-Fi 名称（SSID）',
              hintText: '例如 Reacher_net',
              prefixIcon: Icon(Icons.wifi_rounded),
              helperText: '区分大小写，最多 32 字节',
            ),
            validator: (value) => ProvisioningValidators.validateCredentials(
              value ?? '',
              _passwordController.text,
            ).ssidError,
            onChanged: (_) {
              if (_wifiSubmitted) _wifiFormKey.currentState?.validate();
            },
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _passwordController,
            enabled: !busy,
            obscureText: _obscurePassword,
            textInputAction: TextInputAction.done,
            autocorrect: false,
            enableSuggestions: false,
            onFieldSubmitted: (_) => _submitWifi(),
            style: AppTypography.body.copyWith(
              color: AppColors.text,
              fontWeight: FontWeight.w600,
              letterSpacing: _obscurePassword ? 1.4 : 0,
            ),
            decoration: InputDecoration(
              labelText: 'Wi-Fi 密码',
              hintText: '开放网络请留空',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              helperText: '8–63 位；开放网络无需密码',
              suffixIcon: IconButton(
                tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
                onPressed: busy
                    ? null
                    : () =>
                          setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
            validator: (value) => ProvisioningValidators.validateCredentials(
              _ssidController.text,
              value ?? '',
            ).passwordError,
            onChanged: (_) {
              if (_wifiSubmitted) _wifiFormKey.currentState?.validate();
            },
          ),
          if (busy) ...[
            const SizedBox(height: 16),
            _NoticePanel(
              tone: AppColors.cyan,
              icon: Icons.sync_rounded,
              loading: true,
              title: statusText,
              detail: _service.wifiTakingLong
                  ? '连接时间较长，请检查 Wi-Fi 密码与路由器信号。'
                  : '网关正在连接路由器并获取 IP 地址…',
            ),
          ],
          if (phase == WifiPhase.failed) ...[
            const SizedBox(height: 16),
            _NoticePanel(
              tone: AppColors.danger,
              icon: Icons.error_outline_rounded,
              title: 'Wi-Fi 连接失败',
              detail: _service.wifiFailureReason ?? '请检查 Wi-Fi 名称与密码后重试。',
            ),
          ],
          const SizedBox(height: 18),
          PrimaryButton(
            label: phase == WifiPhase.failed ? '重新连接' : '保存并连接',
            icon: phase == WifiPhase.failed
                ? Icons.refresh_rounded
                : Icons.link_rounded,
            loading: busy,
            onPressed: busy ? null : _submitWifi,
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.shield_outlined,
                size: 14,
                color: AppColors.muted,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  '凭据仅通过 BLE 写入本地网关，不会上传服务器',
                  textAlign: TextAlign.center,
                  style: AppTypography.caption,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTerminalCard() {
    final terminals = _service.terminals;
    final devices = _service.scannedDevices;
    final scanning = _service.scanning;
    final completed = _service.scanCompleted;
    final busy = _service.terminalBusy;
    final connectedCount = terminals
        .where((terminal) => terminal.status == TerminalStatus.connected)
        .length;

    return GlassCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const _SectionIcon(
                icon: Icons.sensors_rounded,
                color: AppColors.violet,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '连接 BLE 终端',
                      style: AppTypography.title.copyWith(fontSize: 16.5),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      '让网关扫描附近的传感器与控制器，点选即可连接',
                      style: AppTypography.caption,
                    ),
                  ],
                ),
              ),
              if (connectedCount > 0)
                PillBadge(
                  label: '已连接 $connectedCount',
                  tone: PillTone.success,
                  compact: true,
                ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.035),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      scanning
                          ? Icons.radar_rounded
                          : Icons.bluetooth_searching_rounded,
                      size: 18,
                      color: AppColors.violet,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        scanning
                            ? '网关正在扫描附近设备…'
                            : (completed && devices.isNotEmpty
                                  ? '发现 ${devices.length} 个兼容设备'
                                  : '附近的兼容传感器 / 控制器'),
                        style: AppTypography.label,
                      ),
                    ),
                    if (scanning)
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.violet,
                        ),
                      ),
                  ],
                ),
                if (scanning) ...[
                  const SizedBox(height: 10),
                  const Text(
                    '网关会搜索约 3 秒，请保持终端处于 BLE 广播状态。',
                    style: AppTypography.caption,
                  ),
                ] else if (_service.scanError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _service.scanError!,
                    style: AppTypography.caption.copyWith(
                      color: AppColors.warning,
                    ),
                  ),
                ] else if (devices.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  for (var index = 0; index < devices.length; index++) ...[
                    _ScannedDeviceTile(
                      device: devices[index],
                      binding: _bindingFor(devices[index]),
                      enabled: !busy,
                      onConnect: () => _connectScanned(devices[index]),
                    ),
                    if (index != devices.length - 1) const SizedBox(height: 10),
                  ],
                ] else if (completed) ...[
                  const SizedBox(height: 10),
                  const Text(
                    '没有发现兼容设备。若 BLE 终端已自动连上网关则不会继续广播，可直接返回主页控制。',
                    style: AppTypography.caption,
                  ),
                ] else ...[
                  const SizedBox(height: 10),
                  const Text(
                    '支持 TinyGate 兼容的 BLE 传感器与控制器，例如 TinyGate-LED-xxxx 控制器。',
                    style: AppTypography.caption,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            label: scanning ? '网关扫描中…' : (completed ? '重新扫描附近设备' : '扫描附近设备'),
            icon: scanning ? Icons.radar_rounded : Icons.search_rounded,
            loading: scanning,
            height: 52,
            onPressed: scanning || busy ? null : _startScan,
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: busy || scanning ? null : _addTerminalManually,
            icon: const Icon(Icons.keyboard_rounded, size: 16),
            label: const Text('手动输入蓝牙地址'),
            style: TextButton.styleFrom(foregroundColor: AppColors.muted),
          ),
          if (terminals.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Expanded(child: Divider(color: AppColors.divider)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    '连接记录',
                    style: AppTypography.caption.copyWith(
                      fontSize: 11.5,
                      color: AppColors.muted,
                    ),
                  ),
                ),
                const Expanded(child: Divider(color: AppColors.divider)),
              ],
            ),
            const SizedBox(height: 12),
            for (var index = 0; index < terminals.length; index++) ...[
              _TerminalTile(
                terminal: terminals[index],
                onBrightnessChanged: (value) =>
                    _changeBrightness(terminals[index], value),
              ),
              if (index != terminals.length - 1) const SizedBox(height: 10),
            ],
          ],
        ],
      ),
    );
  }

  TerminalBinding? _bindingFor(ScannedTerminal device) {
    for (final terminal in _service.terminals) {
      if (terminal.address == device.address &&
          terminal.addressType == device.addressType) {
        return terminal;
      }
    }
    return null;
  }
}

class _SetupTopBar extends StatelessWidget {
  const _SetupTopBar({required this.onBack, required this.onHelp});

  final VoidCallback onBack;
  final VoidCallback onHelp;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Row(
        children: [
          GlassIconButton(
            icon: Icons.arrow_back_rounded,
            tooltip: '返回首页',
            onPressed: onBack,
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '配置网关',
                  style: TextStyle(
                    fontFamily: AppTypography.sans,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                    color: AppColors.text,
                  ),
                ),
                Text('BLE 本地配网', style: AppTypography.caption),
              ],
            ),
          ),
          GlassIconButton(
            icon: Icons.help_outline_rounded,
            tooltip: '配网指引',
            onPressed: onHelp,
          ),
        ],
      ),
    );
  }
}

class _SectionIcon extends StatelessWidget {
  const _SectionIcon({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: color.withValues(alpha: 0.24)),
      ),
      child: Icon(icon, size: 21, color: color),
    );
  }
}

class _StateCard extends StatelessWidget {
  const _StateCard({
    required this.icon,
    required this.tint,
    required this.title,
    required this.detail,
    required this.primaryLabel,
    required this.primaryIcon,
    required this.onPrimary,
  });

  final IconData icon;
  final Color tint;
  final String title;
  final String detail;
  final String primaryLabel;
  final IconData primaryIcon;
  final VoidCallback onPrimary;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(22, 26, 22, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: tint.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: tint.withValues(alpha: 0.30)),
                boxShadow: [
                  BoxShadow(
                    color: tint.withValues(alpha: 0.14),
                    blurRadius: 26,
                    spreadRadius: -6,
                  ),
                ],
              ),
              child: Icon(icon, size: 32, color: tint),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppTypography.title.copyWith(fontSize: 18),
          ),
          const SizedBox(height: 8),
          Text(detail, textAlign: TextAlign.center, style: AppTypography.body),
          const SizedBox(height: 22),
          PrimaryButton(
            label: primaryLabel,
            icon: primaryIcon,
            onPressed: onPrimary,
          ),
        ],
      ),
    );
  }
}

class _NoticePanel extends StatelessWidget {
  const _NoticePanel({
    required this.tone,
    required this.icon,
    required this.title,
    required this.detail,
    this.loading = false,
  });

  final Color tone;
  final IconData icon;
  final String title;
  final String detail;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tone.withValues(alpha: 0.26)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 20,
            height: 20,
            child: loading
                ? Padding(
                    padding: const EdgeInsets.all(1.5),
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      valueColor: AlwaysStoppedAnimation(tone),
                    ),
                  )
                : Icon(icon, size: 20, color: tone),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.label.copyWith(
                    color: AppColors.text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(detail, style: AppTypography.caption),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WifiSuccessView extends StatelessWidget {
  const _WifiSuccessView({super.key, required this.ip, required this.ssid});

  final String? ip;
  final String? ssid;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 66,
            height: 66,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.accent.withValues(alpha: 0.15),
              border: Border.all(
                color: AppColors.accent.withValues(alpha: 0.40),
                width: 1.4,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.accent.withValues(alpha: 0.28),
                  blurRadius: 28,
                  spreadRadius: -2,
                ),
              ],
            ),
            child: const Icon(
              Icons.check_rounded,
              size: 34,
              color: AppColors.accentBright,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          '网关已联网',
          textAlign: TextAlign.center,
          style: AppTypography.heading.copyWith(fontSize: 19),
        ),
        const SizedBox(height: 6),
        Text(
          ssid == null || ssid!.isEmpty
              ? '已获取 IP 地址，屏幕二维码已撤下并恢复状态页。'
              : '$ssid 已连接成功，屏幕二维码已撤下并恢复状态页。',
          textAlign: TextAlign.center,
          style: AppTypography.body,
        ),
        const SizedBox(height: 16),
        SoftPanel(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              const Icon(Icons.dns_rounded, size: 20, color: AppColors.cyan),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('网关 IP 地址', style: AppTypography.caption),
                    const SizedBox(height: 2),
                    Text(
                      ip ?? '已获取',
                      style: AppTypography.monoText(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.text,
                      ),
                    ),
                  ],
                ),
              ),
              const PillBadge(
                label: '在线',
                showDot: true,
                tone: PillTone.success,
                compact: true,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ScannedDeviceTile extends StatelessWidget {
  const _ScannedDeviceTile({
    required this.device,
    required this.binding,
    required this.enabled,
    required this.onConnect,
  });

  final ScannedTerminal device;
  final TerminalBinding? binding;
  final bool enabled;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final roleColor = device.role == TerminalRole.sensor
        ? AppColors.cyan
        : AppColors.violet;
    final roleIcon = device.role == TerminalRole.sensor
        ? Icons.sensors_rounded
        : Icons.toggle_on_rounded;
    final status = binding?.status;
    final active =
        status == TerminalStatus.sending ||
        status == TerminalStatus.connecting ||
        status == TerminalStatus.connected;
    final canConnect = enabled && !active;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: canConnect ? onConnect : null,
        borderRadius: BorderRadius.circular(18),
        splashColor: AppColors.accent.withValues(alpha: 0.12),
        child: SoftPanel(
          padding: const EdgeInsets.all(13),
          borderColor: active ? AppColors.accent.withValues(alpha: 0.35) : null,
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: roleColor.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: roleColor.withValues(alpha: 0.22)),
                ),
                child: Icon(roleIcon, size: 21, color: roleColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.title.copyWith(fontSize: 14.5),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      device.address,
                      style: AppTypography.monoText(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${device.role.label} · ${device.addressType.label} · ${device.rssi} dBm',
                      style: AppTypography.caption.copyWith(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (status != null && active)
                PillBadge(
                  label: switch (status) {
                    TerminalStatus.sending => '发送中',
                    TerminalStatus.connecting => '连接中',
                    TerminalStatus.connected => '已连接',
                    _ => '',
                  },
                  icon: switch (status) {
                    TerminalStatus.connected =>
                      Icons.bluetooth_connected_rounded,
                    TerminalStatus.connecting =>
                      Icons.bluetooth_searching_rounded,
                    _ => Icons.upload_rounded,
                  },
                  tone: status == TerminalStatus.connected
                      ? PillTone.success
                      : PillTone.info,
                  compact: true,
                )
              else
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: canConnect
                          ? AppColors.accentBright
                          : AppColors.muted,
                    ),
                    Text(
                      status == TerminalStatus.failed
                          ? '重试'
                          : (status == TerminalStatus.disconnected
                                ? '重连'
                                : '连接'),
                      style: AppTypography.caption.copyWith(
                        fontSize: 11,
                        color: canConnect
                            ? AppColors.accentBright
                            : AppColors.muted,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TerminalTile extends StatelessWidget {
  const _TerminalTile({
    required this.terminal,
    required this.onBrightnessChanged,
  });

  final TerminalBinding terminal;
  final Future<bool> Function(int value) onBrightnessChanged;

  @override
  Widget build(BuildContext context) {
    final roleColor = terminal.role == TerminalRole.sensor
        ? AppColors.cyan
        : AppColors.violet;
    final roleIcon = terminal.role == TerminalRole.sensor
        ? Icons.sensors_rounded
        : Icons.toggle_on_rounded;
    final (tone, label, icon) = switch (terminal.status) {
      TerminalStatus.sending => (PillTone.info, '发送中', Icons.upload_rounded),
      TerminalStatus.connecting => (
        PillTone.info,
        '网关连接中',
        Icons.bluetooth_searching_rounded,
      ),
      TerminalStatus.connected => (
        PillTone.success,
        '已连接',
        Icons.bluetooth_connected_rounded,
      ),
      TerminalStatus.disconnected => (
        PillTone.warning,
        '已断开',
        Icons.link_off_rounded,
      ),
      TerminalStatus.failed => (
        PillTone.danger,
        '连接失败',
        Icons.error_outline_rounded,
      ),
      TerminalStatus.invalid => (
        PillTone.warning,
        '指令无效',
        Icons.report_problem_outlined,
      ),
    };
    final showBrightness =
        terminal.role == TerminalRole.controller &&
        terminal.status == TerminalStatus.connected;

    return SoftPanel(
      padding: const EdgeInsets.all(13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: roleColor.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: roleColor.withValues(alpha: 0.22)),
                ),
                child: Icon(roleIcon, size: 21, color: roleColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 7,
                      runSpacing: 5,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          terminal.displayName,
                          style: AppTypography.title.copyWith(fontSize: 14.5),
                        ),
                        PillBadge(
                          label: label,
                          icon: icon,
                          tone: tone,
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      terminal.address,
                      style: AppTypography.monoText(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${terminal.role.label} · ${terminal.addressType.label} · ${terminal.addressType.command}',
                      style: AppTypography.caption.copyWith(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (showBrightness) ...[
            const SizedBox(height: 10),
            const Divider(height: 1, color: AppColors.divider),
            const SizedBox(height: 8),
            _BrightnessControl(
              terminal: terminal,
              onChanged: onBrightnessChanged,
            ),
          ],
        ],
      ),
    );
  }
}

class _BrightnessControl extends StatefulWidget {
  const _BrightnessControl({required this.terminal, required this.onChanged});

  final TerminalBinding terminal;
  final Future<bool> Function(int value) onChanged;

  @override
  State<_BrightnessControl> createState() => _BrightnessControlState();
}

class _BrightnessControlState extends State<_BrightnessControl> {
  double? _dragValue;

  @override
  void didUpdateWidget(covariant _BrightnessControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.terminal.brightness != widget.terminal.brightness ||
        oldWidget.terminal.brightnessError != widget.terminal.brightnessError) {
      _dragValue = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final brightness = _dragValue ?? widget.terminal.brightness?.toDouble();
    final error = widget.terminal.brightnessError;
    if (brightness == null) {
      return Row(
        children: [
          Icon(
            error == null
                ? Icons.hourglass_empty_rounded
                : Icons.warning_amber_rounded,
            size: 16,
            color: error == null ? AppColors.muted : AppColors.warning,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              error ?? '正在读取当前亮度…',
              style: AppTypography.caption.copyWith(
                color: error == null ? AppColors.muted : AppColors.warning,
              ),
            ),
          ),
        ],
      );
    }
    final value = brightness.clamp(0.0, 100.0).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(
              Icons.brightness_6_rounded,
              size: 16,
              color: AppColors.accentBright,
            ),
            const SizedBox(width: 7),
            const Text('亮度', style: AppTypography.label),
            const Spacer(),
            Text(
              '$value%',
              style: AppTypography.monoText(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.accentBright,
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: AppColors.accentBright,
            inactiveTrackColor: Colors.white.withValues(alpha: 0.12),
            thumbColor: AppColors.accentBright,
            overlayColor: AppColors.accent.withValues(alpha: 0.16),
            trackHeight: 3,
          ),
          child: Slider(
            value: brightness.clamp(0.0, 100.0),
            min: 0,
            max: 100,
            divisions: 100,
            onChanged: (next) => setState(() => _dragValue = next),
            onChangeEnd: (next) async {
              final target = next.round();
              final ok = await widget.onChanged(target);
              if (!mounted) return;
              if (!ok) {
                setState(() => _dragValue = null);
              }
            },
          ),
        ),
        if (error != null)
          Text(
            error,
            style: AppTypography.caption.copyWith(color: AppColors.warning),
          ),
      ],
    );
  }
}
