import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/lan_gateway.dart';
import '../models/management_snapshot.dart';
import '../models/provisioning_code.dart';
import '../services/app_settings.dart';
import '../services/lan_discovery_service.dart';
import '../services/management_api.dart';
import '../theme/app_theme.dart';
import '../widgets/app_buttons.dart';
import '../widgets/app_sheet.dart';
import '../widgets/aurora_background.dart';
import '../widgets/cloud_console_view.dart';
import '../widgets/device_control_card.dart';
import '../widgets/glass_card.dart';
import '../widgets/pill_badge.dart';
import '../widgets/provisioning_guide.dart';
import '../widgets/radar_illustration.dart';
import 'management_screen.dart';
import 'scanner_screen.dart';
import 'setup_screen.dart';

enum HomeMode { cloud, lan }

typedef CloudViewBuilder = Widget Function(
  BuildContext context,
  String url,
  CloudConsoleController controller,
  VoidCallback onSwitchToLan,
  VoidCallback onConfigureUrl,
);

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.api = const ManagementApi(),
    this.initialGateways = const [],
    this.disableDiscovery = false,
    this.initialMode = HomeMode.cloud,
    this.initialCloudUrl,
    this.cloudViewBuilder,
    this.loadPersistedSettings = true,
  });

  final ManagementApi api;
  final List<LanGateway> initialGateways;
  final bool disableDiscovery;
  final HomeMode initialMode;
  final String? initialCloudUrl;
  final CloudViewBuilder? cloudViewBuilder;
  final bool loadPersistedSettings;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final LanDiscoveryService _discovery;
  late final CloudConsoleController _cloudController;
  late final List<LanGateway> _manualGateways;
  final Map<String, GatewayManagementSnapshot> _snapshots = {};
  final Set<String> _loading = {};
  final Map<String, String> _errors = {};
  final Set<String> _sending = {};
  Timer? _pollTimer;

  late HomeMode _mode;
  late String _cloudUrl;

  List<LanGateway> get _gateways {
    final all = <String, LanGateway>{};
    for (final gateway in [..._discovery.gateways, ..._manualGateways]) {
      all[gateway.id] = gateway;
    }
    return all.values.toList();
  }

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _cloudUrl = widget.initialCloudUrl ?? AppSettings.defaultCloudUrl;
    _cloudController = CloudConsoleController();
    _discovery = LanDiscoveryService();
    _manualGateways = [...widget.initialGateways];
    _discovery.addListener(_onGatewaysChanged);

    if (widget.loadPersistedSettings) {
      unawaited(_restoreSettings());
    }
    if (_mode == HomeMode.lan) {
      _activateLanMode();
    }
  }

  Future<void> _restoreSettings() async {
    final savedUrl = widget.initialCloudUrl ?? await AppSettings.loadCloudUrl();
    final savedGateways = await AppSettings.loadManualGateways();
    if (!mounted) {
      return;
    }
    setState(() {
      _cloudUrl = savedUrl;
      for (final gateway in savedGateways) {
        final exists = _manualGateways.any(
          (item) => item.ip == gateway.ip && item.port == gateway.port,
        );
        if (!exists) {
          _manualGateways.add(gateway);
        }
      }
    });
    if (_mode == HomeMode.lan && savedGateways.isNotEmpty) {
      unawaited(_pollAll(silent: true));
    }
  }

  void _activateLanMode() {
    if (!widget.disableDiscovery) {
      unawaited(_discovery.start());
    }
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _pollAll(silent: true),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _mode == HomeMode.lan) {
        unawaited(_pollAll());
      }
    });
  }

  void _deactivateLanMode() {
    _pollTimer?.cancel();
    _pollTimer = null;
    unawaited(_discovery.stop());
  }

  void _switchMode(HomeMode next) {
    if (_mode == next) {
      return;
    }
    setState(() => _mode = next);
    if (next == HomeMode.lan) {
      _activateLanMode();
    } else {
      _deactivateLanMode();
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _discovery.removeListener(_onGatewaysChanged);
    _discovery.dispose();
    super.dispose();
  }

  void _onGatewaysChanged() {
    if (mounted) {
      setState(() {});
    }
    if (_mode == HomeMode.lan) {
      unawaited(_pollAll(silent: true));
    }
  }

  Future<void> _pollAll({bool silent = false}) async {
    if (_mode != HomeMode.lan) {
      return;
    }
    for (final gateway in _gateways) {
      if (_loading.contains(gateway.id)) {
        continue;
      }
      _loading.add(gateway.id);
      try {
        final snapshot = await widget.api.fetchSnapshot(gateway.baseUrl);
        if (!mounted) {
          return;
        }
        setState(() {
          _snapshots[gateway.id] = snapshot;
          _errors.remove(gateway.id);
        });
      } on ManagementApiException catch (error) {
        if (mounted) {
          setState(() => _errors[gateway.id] = error.message);
        }
      } finally {
        _loading.remove(gateway.id);
      }
    }
    if (mounted && !silent) {
      setState(() {});
    }
  }

  Future<void> _scanCode() async {
    final code = await Navigator.of(context).push<ProvisioningCode>(
      MaterialPageRoute(builder: (_) => const ScannerScreen()),
    );
    if (code != null && mounted) {
      await _openSetup(code);
    }
  }

  Future<void> _openSetup(ProvisioningCode code) async {
    final gateway = await Navigator.of(context).push<LanGateway>(
      MaterialPageRoute(builder: (_) => SetupScreen(code: code)),
    );
    if (gateway != null && mounted) {
      _addGateway(gateway, switchToLan: true);
    }
  }

  void _addGateway(LanGateway gateway, {bool switchToLan = false}) {
    setState(() {
      _manualGateways.removeWhere(
        (item) => item.ip == gateway.ip && item.port == gateway.port,
      );
      _manualGateways.add(gateway);
    });
    if (widget.loadPersistedSettings) {
      unawaited(AppSettings.saveManualGateways(_manualGateways));
    }
    if (switchToLan && _mode != HomeMode.lan) {
      _switchMode(HomeMode.lan);
    } else if (_mode == HomeMode.lan) {
      unawaited(_pollAll());
    }
  }

  Future<void> _manualEntry() async {
    final code = await showAppSheet<ProvisioningCode>(
      context: context,
      title: '手动输入配网码',
      subtitle: '输入网关屏幕二维码所对应的文本内容',
      builder: (_) => const _ManualCodeForm(),
    );
    if (code != null && mounted) {
      await _openSetup(code);
    }
  }

  Future<void> _addByIp() async {
    final gateway = await showAppSheet<LanGateway>(
      context: context,
      title: '输入网关 IP 直连',
      subtitle: '连接同一局域网内已联网的 TinyGate（用于局域网兜底控制）',
      builder: (_) => const _GatewayIpForm(),
    );
    if (gateway != null && mounted) {
      _addGateway(gateway, switchToLan: true);
    }
  }

  Future<void> _configureCloudUrl() async {
    final updated = await showAppSheet<String>(
      context: context,
      title: '云端控制台地址',
      subtitle: '内嵌加载团队云端 Web 控制台，可按需切换线上或联调环境',
      builder: (_) => _CloudUrlForm(currentUrl: _cloudUrl),
    );
    if (updated == null || !mounted) {
      return;
    }
    setState(() => _cloudUrl = updated);
    if (widget.loadPersistedSettings) {
      unawaited(AppSettings.saveCloudUrl(updated));
    }
    if (_mode != HomeMode.cloud) {
      _switchMode(HomeMode.cloud);
    }
  }

  Future<void> _showAddSheet() async {
    await showAppSheet<void>(
      context: context,
      title: '添加网关与设置',
      subtitle: '配网走原生 BLE，日常控制优先使用轻量云端控制台',
      builder: (sheetContext) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ActionTile(
            icon: Icons.qr_code_scanner_rounded,
            title: '扫描二维码配网',
            subtitle: '通过蓝牙为新网关配置 Wi-Fi',
            onTap: () {
              Navigator.pop(sheetContext);
              unawaited(_scanCode());
            },
          ),
          _ActionTile(
            icon: Icons.keyboard_rounded,
            title: '手动输入配网码',
            subtitle: '无法扫码时粘贴配网文本',
            onTap: () {
              Navigator.pop(sheetContext);
              unawaited(_manualEntry());
            },
          ),
          _ActionTile(
            icon: Icons.lan_rounded,
            title: '输入网关 IP 直连',
            subtitle: '局域网兜底控制（无外网可用）',
            onTap: () {
              Navigator.pop(sheetContext);
              unawaited(_addByIp());
            },
          ),
          _ActionTile(
            icon: Icons.dns_rounded,
            title: '设置云端控制台地址',
            subtitle: _cloudUrl,
            onTap: () {
              Navigator.pop(sheetContext);
              unawaited(_configureCloudUrl());
            },
          ),
          _ActionTile(
            icon: Icons.menu_book_rounded,
            title: '查看配网指引',
            onTap: () {
              Navigator.pop(sheetContext);
              showProvisioningGuide(context);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _sendPower(
    LanGateway gateway,
    ManagedDevice device,
    ManagedEndpoint endpoint,
    bool power,
  ) async {
    final ep = int.tryParse(endpoint.endpoint);
    if (ep == null || _sending.contains(gateway.id)) {
      return;
    }
    setState(() => _sending.add(gateway.id));
    try {
      await widget.api.sendSetPower(
        baseUrl: gateway.baseUrl,
        deviceId: device.deviceId,
        endpoint: ep,
        power: power,
      );
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (!mounted) {
        return;
      }
      await _pollAll(silent: true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) {
        setState(() => _sending.remove(gateway.id));
      }
    }
  }

  Future<bool> _sendBrightness(
    LanGateway gateway,
    ManagedDevice device,
    ManagedEndpoint endpoint,
    int value,
  ) async {
    final ep = int.tryParse(endpoint.endpoint);
    if (ep == null || _sending.contains(gateway.id) || !device.online) {
      return false;
    }
    setState(() => _sending.add(gateway.id));
    try {
      await widget.api.sendSetBrightness(
        baseUrl: gateway.baseUrl,
        deviceId: device.deviceId,
        endpoint: ep,
        brightness: value,
      );
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (!mounted) {
        return false;
      }
      await _pollAll(silent: true);
      return true;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
      return false;
    } finally {
      if (mounted) {
        setState(() => _sending.remove(gateway.id));
      }
    }
  }

  Future<void> _openManagement(LanGateway gateway) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ManagementScreen(gateway: gateway, api: widget.api),
      ),
    );
    if (mounted && _mode == HomeMode.lan) {
      unawaited(_pollAll(silent: true));
    }
  }

  void _refreshActiveView() {
    if (_mode == HomeMode.cloud) {
      unawaited(_cloudController.reload());
    } else {
      if (!widget.disableDiscovery) {
        unawaited(_discovery.restart());
      }
      unawaited(_pollAll());
    }
  }

  @override
  Widget build(BuildContext context) {
    final gateways = _gateways;
    return PopScope(
      canPop: _mode != HomeMode.cloud,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _mode != HomeMode.cloud) {
          return;
        }
        final handled = await _cloudController.tryGoBack();
        if (!handled && mounted) {
          await SystemNavigator.pop();
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: AuroraBackground(
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          gradient: const LinearGradient(
                            colors: [
                              Color(0xFF5EEAD4),
                              AppColors.accentBright,
                              AppColors.accent,
                            ],
                          ),
                        ),
                        child: const Icon(
                          Icons.hub_rounded,
                          size: 20,
                          color: AppColors.onAccent,
                        ),
                      ),
                      const SizedBox(width: 10),
                      _ModeSwitcher(mode: _mode, onChanged: _switchMode),
                      const Spacer(),
                      GlassIconButton(
                        icon: Icons.refresh_rounded,
                        tooltip: _mode == HomeMode.cloud
                            ? '刷新云端控制台'
                            : '刷新局域网网关',
                        onPressed: _refreshActiveView,
                      ),
                      const SizedBox(width: 8),
                      GlassIconButton(
                        icon: Icons.add_rounded,
                        tooltip: '添加网关或配网',
                        size: 44,
                        active: true,
                        onPressed: _showAddSheet,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _mode == HomeMode.cloud
                      ? _buildCloudView(context)
                      : (gateways.isEmpty
                            ? _emptyLanState()
                            : _lanDashboard(gateways)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCloudView(BuildContext context) {
    final builder = widget.cloudViewBuilder;
    if (builder != null) {
      return builder(
        context,
        _cloudUrl,
        _cloudController,
        () => _switchMode(HomeMode.lan),
        () => unawaited(_configureCloudUrl()),
      );
    }
    return CloudConsoleView(
      url: _cloudUrl,
      controller: _cloudController,
      onSwitchToLan: () => _switchMode(HomeMode.lan),
      onConfigureUrl: () => unawaited(_configureCloudUrl()),
    );
  }

  Widget _emptyLanState() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(22),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: GlassCard(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
          child: Column(
            children: [
              const RadarIllustration(
                size: 140,
                compact: true,
                icon: Icons.hub_rounded,
              ),
              const SizedBox(height: 12),
              Text(
                '未发现局域网网关',
                style: AppTypography.title.copyWith(fontSize: 17),
              ),
              const SizedBox(height: 7),
              const Text(
                '确保手机与网关连接同一 Wi-Fi，也可以手动输入网关 IP 直连。',
                textAlign: TextAlign.center,
                style: AppTypography.body,
              ),
              const SizedBox(height: 18),
              PrimaryButton(
                label: '扫码添加新网关',
                icon: Icons.qr_code_scanner_rounded,
                onPressed: _scanCode,
              ),
              const SizedBox(height: 10),
              SecondaryButton(
                label: '手动输入网关 IP',
                icon: Icons.lan_rounded,
                onPressed: _addByIp,
              ),
              const SizedBox(height: 14),
              const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(strokeWidth: 1.7),
                  ),
                  SizedBox(width: 8),
                  Text('正在搜索局域网…', style: AppTypography.caption),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _lanDashboard(List<LanGateway> gateways) {
    final onlineDevices = <(LanGateway, ManagedDevice)>[];
    for (final gateway in gateways) {
      final snapshot = _snapshots[gateway.id];
      if (snapshot?.info.wifiConnected == true) {
        for (final device in snapshot!.devices) {
          onlineDevices.add((gateway, device));
        }
      }
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 30),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('我的设备', style: AppTypography.title),
              const SizedBox(height: 10),
              if (onlineDevices.isEmpty)
                GlassCard(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    gateways.any(
                          (g) => _snapshots[g.id]?.info.wifiConnected == true,
                        )
                        ? '网关已在线，暂未发现设备。可在配网页连接 BLE 终端或等待 Zigbee 设备上报。'
                        : '正在连接网关并加载设备…',
                    style: AppTypography.caption,
                  ),
                )
              else
                for (var i = 0; i < onlineDevices.length; i++) ...[
                  DeviceControlCard(
                    device: onlineDevices[i].$2,
                    gatewayBadge:
                        onlineDevices[i].$1.gatewayId ??
                        onlineDevices[i].$1.instanceName,
                    busy: _sending.contains(onlineDevices[i].$1.id),
                    onSetBrightness: (endpoint, value) => _sendBrightness(
                      onlineDevices[i].$1,
                      onlineDevices[i].$2,
                      endpoint,
                      value,
                    ),
                    onTogglePower: (endpoint, value) => unawaited(
                      _sendPower(
                        onlineDevices[i].$1,
                        onlineDevices[i].$2,
                        endpoint,
                        value,
                      ),
                    ),
                  ),
                  if (i != onlineDevices.length - 1) const SizedBox(height: 10),
                ],
              const SizedBox(height: 22),
              const Text('局域网网关', style: AppTypography.title),
              const SizedBox(height: 10),
              for (final gateway in gateways) ...[
                _GatewaySummary(
                  gateway: gateway,
                  snapshot: _snapshots[gateway.id],
                  error: _errors[gateway.id],
                  onTap: () => _openManagement(gateway),
                ),
                const SizedBox(height: 9),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ModeSwitcher extends StatelessWidget {
  const _ModeSwitcher({required this.mode, required this.onChanged});

  final HomeMode mode;
  final ValueChanged<HomeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ModeTab(
            label: '云端',
            icon: Icons.cloud_outlined,
            selected: mode == HomeMode.cloud,
            onTap: () => onChanged(HomeMode.cloud),
          ),
          _ModeTab(
            label: '局域网',
            icon: Icons.lan_outlined,
            selected: mode == HomeMode.lan,
            onTap: () => onChanged(HomeMode.lan),
          ),
        ],
      ),
    );
  }
}

class _ModeTab extends StatelessWidget {
  const _ModeTab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.accent.withValues(alpha: 0.24)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          border: selected
              ? Border.all(color: AppColors.accentBright.withValues(alpha: 0.5))
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: selected
                  ? AppColors.accentBright
                  : AppColors.textSecondary,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: AppTypography.label.copyWith(
                fontSize: 13,
                color: selected ? AppColors.text : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GatewaySummary extends StatelessWidget {
  const _GatewaySummary({
    required this.gateway,
    required this.snapshot,
    required this.error,
    required this.onTap,
  });
  final LanGateway gateway;
  final GatewayManagementSnapshot? snapshot;
  final String? error;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => GlassCard(
    onTap: onTap,
    padding: const EdgeInsets.all(14),
    child: Row(
      children: [
        const Icon(Icons.hub_rounded, color: AppColors.accentBright, size: 26),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                snapshot?.info.gatewayId ??
                    gateway.gatewayId ??
                    gateway.instanceName,
                style: AppTypography.title.copyWith(fontSize: 14.5),
              ),
              const SizedBox(height: 3),
              Text(
                '${gateway.ip}:${gateway.port} · ${snapshot?.devices.length ?? 0} 个设备',
                style: AppTypography.monoText(
                  fontSize: 11.5,
                  color: AppColors.muted,
                ),
              ),
            ],
          ),
        ),
        PillBadge(
          label: snapshot?.info.wifiConnected == true ? '在线' : '离线',
          showDot: true,
          tone: snapshot?.info.wifiConnected == true
              ? PillTone.success
              : PillTone.warning,
          compact: true,
        ),
        const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
      ],
    ),
  );
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Icon(icon, color: AppColors.accentBright),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.title.copyWith(fontSize: 14.5),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.caption.copyWith(fontSize: 11.5),
                  ),
                ],
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
        ],
      ),
    ),
  );
}

class _CloudUrlForm extends StatefulWidget {
  const _CloudUrlForm({required this.currentUrl});
  final String currentUrl;

  @override
  State<_CloudUrlForm> createState() => _CloudUrlFormState();
}

class _CloudUrlFormState extends State<_CloudUrlForm> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.currentUrl);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _applyPreset(String url) {
    _controller.text = url;
    setState(() => _error = null);
  }

  void _submit() {
    final normalized = AppSettings.normalizeCloudUrl(_controller.text);
    if (normalized == null) {
      setState(() => _error = '请输入有效的 http:// 或 https:// 地址');
      return;
    }
    Navigator.pop(context, normalized);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.url,
        decoration: InputDecoration(
          labelText: '云端 Web 地址',
          hintText: AppSettings.defaultCloudUrl,
          errorText: _error,
          prefixIcon: const Icon(Icons.public_rounded),
        ),
        onSubmitted: (_) => _submit(),
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ActionChip(
            label: const Text('线上云端 (39.107.159.76:8000)'),
            onPressed: () => _applyPreset(AppSettings.defaultCloudUrl),
          ),
          ActionChip(
            label: const Text('局域网联调 (192.168.5.11:8000)'),
            onPressed: () => _applyPreset(AppSettings.stagingCloudUrl),
          ),
        ],
      ),
      const SizedBox(height: 16),
      PrimaryButton(
        label: '保存并加载云端控制台',
        icon: Icons.check_rounded,
        onPressed: _submit,
      ),
    ],
  );
}

class _GatewayIpForm extends StatefulWidget {
  const _GatewayIpForm();
  @override
  State<_GatewayIpForm> createState() => _GatewayIpFormState();
}

class _GatewayIpFormState extends State<_GatewayIpForm> {
  final _ip = TextEditingController();
  final _port = TextEditingController(text: '8080');
  @override
  void dispose() {
    _ip.dispose();
    _port.dispose();
    super.dispose();
  }

  void _submit() {
    final port = int.tryParse(_port.text);
    final ip = _ip.text.trim();
    if (ip.isEmpty || port == null || port < 1 || port > 65535) {
      return;
    }
    Navigator.pop(
      context,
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

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        controller: _ip,
        autofocus: true,
        keyboardType: TextInputType.url,
        decoration: const InputDecoration(
          labelText: '网关 IP 地址',
          hintText: '192.168.5.227',
          prefixIcon: Icon(Icons.router_rounded),
        ),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _port,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(
          labelText: '端口',
          prefixIcon: Icon(Icons.settings_ethernet_rounded),
        ),
      ),
      const SizedBox(height: 16),
      PrimaryButton(
        label: '连接并加载设备',
        icon: Icons.link_rounded,
        onPressed: _submit,
      ),
    ],
  );
}

class _ManualCodeForm extends StatefulWidget {
  const _ManualCodeForm();

  @override
  State<_ManualCodeForm> createState() => _ManualCodeFormState();
}

class _ManualCodeFormState extends State<_ManualCodeForm> {
  final _formKey = GlobalKey<FormState>();
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (!mounted || text == null) {
      return;
    }
    _controller.text = text.trim();
    _formKey.currentState?.validate();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final code = ProvisioningCode.tryParse(_controller.text);
    if (code == null) {
      return;
    }
    Navigator.of(context).pop(code);
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _controller,
            autofocus: true,
            minLines: 2,
            maxLines: 3,
            style: AppTypography.monoText(fontSize: 13.5),
            decoration: InputDecoration(
              labelText: '配网码内容',
              hintText: 'tg://prov?v=1&gw=tinygate-dev&t=fe0b-1',
              suffixIcon: IconButton(
                tooltip: '从剪贴板粘贴',
                onPressed: _paste,
                icon: const Icon(Icons.content_paste_rounded),
              ),
            ),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return '请输入配网码';
              }
              if (ProvisioningCode.tryParse(value) == null) {
                return '格式无效，请以 tg://prov?v=1&gw=...&t=... 开头';
              }
              return null;
            },
            onFieldSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 16),
          PrimaryButton(
            label: '开始连接网关',
            icon: Icons.bluetooth_connected_rounded,
            onPressed: _submit,
          ),
        ],
      ),
    );
  }
}
