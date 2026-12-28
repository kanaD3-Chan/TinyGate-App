import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:nsd/nsd.dart' as nsd;

import '../models/lan_gateway.dart';

/// Discovers provisioned TinyGate gateways on the current Wi-Fi with mDNS.
class LanDiscoveryService extends ChangeNotifier {
  static const String serviceType = '_tinygate._tcp';

  nsd.Discovery? _discovery;
  List<LanGateway> _gateways = const [];
  bool _discovering = false;
  bool _disposed = false;
  String? _error;

  List<LanGateway> get gateways => _gateways;
  bool get discovering => _discovering;
  String? get error => _error;

  Future<void> start() async {
    if (_disposed) return;
    await _stopInternal();
    if (_disposed) return;
    _discovering = true;
    _error = null;
    _gateways = const [];
    _notify();
    try {
      final discovery = await nsd.startDiscovery(
        serviceType,
        ipLookupType: nsd.IpLookupType.v4,
      );
      if (_disposed) {
        unawaited(nsd.stopDiscovery(discovery).catchError((_) {}));
        return;
      }
      _discovery = discovery;
      discovery.addListener(_onDiscoveryChanged);
      _onDiscoveryChanged();
    } catch (error) {
      if (_disposed) return;
      _discovering = false;
      _error = '无法启动局域网发现：$error';
      _notify();
    }
  }

  Future<void> restart() => start();

  Future<void> stop() async {
    await _stopInternal();
    _discovering = false;
    _notify();
  }

  void _onDiscoveryChanged() {
    if (_disposed) return;
    final discovery = _discovery;
    if (discovery == null) return;
    final byKey = <String, LanGateway>{};
    for (final service in discovery.services) {
      final gateway = LanGateway.fromService(service);
      if (gateway != null) byKey[gateway.id] = gateway;
    }
    final gateways = byKey.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _gateways = gateways;
    _discovering = true;
    _error = null;
    _notify();
  }

  Future<void> _stopInternal() async {
    final discovery = _discovery;
    _discovery = null;
    if (discovery != null) {
      discovery.removeListener(_onDiscoveryChanged);
      try {
        await nsd.stopDiscovery(discovery);
      } catch (_) {}
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    final discovery = _discovery;
    _discovery = null;
    if (discovery != null) {
      discovery.removeListener(_onDiscoveryChanged);
      unawaited(nsd.stopDiscovery(discovery).catchError((_) {}));
    }
    super.dispose();
  }
}
