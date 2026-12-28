import 'package:material_ui/material_ui.dart';

import '../models/management_snapshot.dart';
import '../theme/app_theme.dart';
import 'glass_card.dart';
import 'pill_badge.dart';

class DeviceControlCard extends StatelessWidget {
  const DeviceControlCard({
    super.key,
    required this.device,
    this.gatewayBadge,
    required this.busy,
    required this.onSetBrightness,
    required this.onTogglePower,
  });

  final ManagedDevice device;
  final String? gatewayBadge;
  final bool busy;
  final Future<bool> Function(ManagedEndpoint endpoint, int value)
  onSetBrightness;
  final void Function(ManagedEndpoint endpoint, bool value) onTogglePower;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppColors.cyan.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: AppColors.cyan.withValues(alpha: 0.22),
                  ),
                ),
                child: Icon(
                  device.isBle
                      ? Icons.bluetooth_rounded
                      : Icons.sensors_rounded,
                  color: AppColors.cyan,
                  size: 21,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.protocolLabel,
                      style: AppTypography.title.copyWith(fontSize: 14.5),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      device.deviceId,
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
              if (gatewayBadge != null) ...[
                const SizedBox(width: 8),
                PillBadge(
                  label: gatewayBadge!,
                  tone: PillTone.info,
                  compact: true,
                ),
              ],
              const SizedBox(width: 8),
              PillBadge(
                label: device.online ? '在线' : '离线',
                showDot: true,
                tone: device.online ? PillTone.success : PillTone.warning,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (device.endpoints.isEmpty)
            const Text('暂无属性上报', style: AppTypography.caption)
          else
            for (final endpoint in device.endpoints) ...[
              if (device.endpoints.length > 1)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6, left: 2),
                  child: Text(
                    '端点 ${endpoint.endpoint}',
                    style: AppTypography.caption.copyWith(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              for (
                var index = 0;
                index < endpoint.properties.length;
                index++
              ) ...[
                _PropertyRow(
                  property: endpoint.properties[index],
                  endpoint: endpoint,
                  busy: busy,
                  deviceIsBle: device.isBle,
                  online: device.online,
                  onSetBrightness: onSetBrightness,
                  onTogglePower: onTogglePower,
                ),
                if (index != endpoint.properties.length - 1)
                  const SizedBox(height: 8),
              ],
              if (endpoint != device.endpoints.last) const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}

class _PropertyRow extends StatelessWidget {
  const _PropertyRow({
    required this.property,
    required this.endpoint,
    required this.busy,
    required this.deviceIsBle,
    required this.online,
    required this.onSetBrightness,
    required this.onTogglePower,
  });

  final ManagedProperty property;
  final ManagedEndpoint endpoint;
  final bool busy;
  final bool deviceIsBle;
  final bool online;
  final Future<bool> Function(ManagedEndpoint endpoint, int value)
  onSetBrightness;
  final void Function(ManagedEndpoint endpoint, bool value) onTogglePower;

  IconData _iconFor(String name) {
    return switch (name) {
      'temperature' => Icons.thermostat_rounded,
      'humidity' => Icons.water_drop_rounded,
      'illuminance' => Icons.light_mode_rounded,
      'brightness' => Icons.brightness_6_rounded,
      'power' => Icons.power_settings_new_rounded,
      _ => Icons.sensors_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    final unit = property.displayUnit.trim().isNotEmpty
        ? property.displayUnit.trim()
        : property.unit;
    if (deviceIsBle &&
        property.name == 'brightness' &&
        property.brightnessValue != null) {
      return SoftPanel(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
        child: _LanBrightnessControl(
          label: property.label,
          propertyName: property.name,
          unit: unit,
          value: property.brightnessValue!,
          busy: busy,
          online: online,
          onChanged: (value) => onSetBrightness(endpoint, value),
        ),
      );
    }
    return SoftPanel(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              _iconFor(property.name),
              size: 18,
              color: AppColors.accentBright,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  property.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.title.copyWith(fontSize: 14),
                ),
                const SizedBox(height: 2),
                Text(
                  '${property.name} · ${property.unit.isEmpty ? '无单位' : property.unit}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption.copyWith(fontSize: 11.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (property.name == 'power' && property.value is bool) ...[
            Text(
              property.formattedValue,
              style: AppTypography.label.copyWith(
                color: property.value == true
                    ? AppColors.accentBright
                    : AppColors.muted,
              ),
            ),
            const SizedBox(width: 6),
            Switch(
              value: property.value == true,
              activeThumbColor: AppColors.onAccent,
              activeTrackColor: AppColors.accent,
              onChanged: busy || !online
                  ? null
                  : (value) => onTogglePower(endpoint, value),
            ),
          ] else
            Text(
              unit.isEmpty
                  ? property.formattedValue
                  : '${property.formattedValue} $unit',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.monoText(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: AppColors.text,
              ),
            ),
        ],
      ),
    );
  }
}

class _LanBrightnessControl extends StatefulWidget {
  const _LanBrightnessControl({
    required this.label,
    required this.propertyName,
    required this.unit,
    required this.value,
    required this.busy,
    required this.online,
    required this.onChanged,
  });

  final String label;
  final String propertyName;
  final String unit;
  final int value;
  final bool busy;
  final bool online;
  final Future<bool> Function(int value) onChanged;

  @override
  State<_LanBrightnessControl> createState() => _LanBrightnessControlState();
}

class _LanBrightnessControlState extends State<_LanBrightnessControl> {
  double? _dragValue;
  bool _dragging = false;
  int? _lastNonZero;

  @override
  void didUpdateWidget(covariant _LanBrightnessControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value > 0) _lastNonZero = oldWidget.value;
    if (!_dragging &&
        (oldWidget.value != widget.value ||
            (oldWidget.busy && !widget.busy) ||
            !widget.online)) {
      _dragValue = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final displayValue = (_dragValue ?? widget.value.toDouble()).round();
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
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.label, style: AppTypography.label),
                  Text(
                    '${widget.propertyName} · ${widget.unit.isEmpty ? '%' : widget.unit}',
                    style: AppTypography.caption.copyWith(fontSize: 11.5),
                  ),
                ],
              ),
            ),
            Text(
              '$displayValue%',
              style: AppTypography.monoText(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.accentBright,
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: displayValue > 0 ? '关闭' : '恢复亮度',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 34, height: 34),
              padding: EdgeInsets.zero,
              onPressed: widget.busy || !widget.online
                  ? null
                  : () async {
                      final next = displayValue > 0 ? 0 : (_lastNonZero ?? 100);
                      setState(() {
                        if (displayValue > 0) {
                          _lastNonZero = displayValue;
                        }
                        _dragValue = next.toDouble();
                      });
                      final ok = await widget.onChanged(next);
                      if (mounted && !ok) {
                        setState(() => _dragValue = null);
                      }
                    },
              icon: Icon(
                displayValue > 0
                    ? Icons.power_settings_new_rounded
                    : Icons.lightbulb_rounded,
                size: 19,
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
            value: (_dragValue ?? widget.value.toDouble()).clamp(0, 100),
            min: 0,
            max: 100,
            divisions: 100,
            onChangeStart: widget.busy || !widget.online
                ? null
                : (_) => _dragging = true,
            onChanged: widget.busy || !widget.online
                ? null
                : (next) => setState(() {
                    _dragging = true;
                    _dragValue = next;
                  }),
            onChangeEnd: widget.busy || !widget.online
                ? null
                : (next) async {
                    _dragging = false;
                    final ok = await widget.onChanged(next.round());
                    if (mounted && !ok) setState(() => _dragValue = null);
                  },
          ),
        ),
        if (!widget.online) Text('设备离线，暂不可调光', style: AppTypography.caption),
      ],
    );
  }
}
