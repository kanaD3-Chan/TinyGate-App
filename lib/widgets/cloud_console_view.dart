import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../theme/app_theme.dart';
import 'app_buttons.dart';
import 'glass_card.dart';

/// Thin controller allowing the parent screen to reload or navigate back inside
/// the embedded system WebView without owning platform state directly.
class CloudConsoleController {
  Future<void> Function()? _reload;
  Future<bool> Function()? _goBack;

  Future<void> reload() async => _reload?.call();
  Future<bool> tryGoBack() async => await _goBack?.call() ?? false;
}

/// Lightweight Android/iOS system WebView hosting `ysx`'s responsive TinyGate
/// web console. Zero bundled browser engine; falls back cleanly to LAN mode on
/// network errors.
class CloudConsoleView extends StatefulWidget {
  const CloudConsoleView({
    super.key,
    required this.url,
    required this.controller,
    required this.onSwitchToLan,
    required this.onConfigureUrl,
  });

  final String url;
  final CloudConsoleController controller;
  final VoidCallback onSwitchToLan;
  final VoidCallback onConfigureUrl;

  @override
  State<CloudConsoleView> createState() => _CloudConsoleViewState();
}

class _CloudConsoleViewState extends State<CloudConsoleView> {
  late final WebViewController _web;
  int _progress = 0;
  String? _errorDescription;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(AppColors.bg)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (mounted) {
              setState(() => _progress = progress);
            }
          },
          onPageStarted: (_) {
            if (mounted) {
              setState(() {
                _errorDescription = null;
                _progress = 10;
              });
            }
          },
          onPageFinished: (_) {
            if (mounted) {
              setState(() => _progress = 100);
            }
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true && mounted) {
              setState(() {
                _progress = 100;
                _errorDescription = error.description.isNotEmpty
                    ? error.description
                    : '无法连接云端控制台';
              });
            }
          },
        ),
      );
    _bindController();
    unawaited(_loadCurrentUrl());
  }

  void _bindController() {
    widget.controller._reload = _reload;
    widget.controller._goBack = () async {
      if (await _web.canGoBack()) {
        await _web.goBack();
        return true;
      }
      return false;
    };
  }

  Future<void> _loadCurrentUrl() async {
    final uri = Uri.tryParse(widget.url);
    if (uri == null) {
      if (mounted) {
        setState(() => _errorDescription = '云端地址无效：${widget.url}');
      }
      return;
    }
    if (mounted) {
      setState(() {
        _errorDescription = null;
        _progress = 10;
      });
    }
    await _web.loadRequest(uri);
  }

  Future<void> _reload() async {
    if (_errorDescription != null) {
      await _loadCurrentUrl();
    } else {
      await _web.reload();
    }
  }

  @override
  void didUpdateWidget(covariant CloudConsoleView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _bindController();
    }
    if (oldWidget.url != widget.url) {
      unawaited(_loadCurrentUrl());
    }
  }

  @override
  void dispose() {
    widget.controller._reload = null;
    widget.controller._goBack = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_errorDescription != null) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: GlassCard(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(
                    Icons.cloud_off_rounded,
                    size: 46,
                    color: AppColors.accentBright,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '云端控制台暂不可达',
                    textAlign: TextAlign.center,
                    style: AppTypography.title.copyWith(fontSize: 17),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${widget.url}\n$_errorDescription',
                    textAlign: TextAlign.center,
                    style: AppTypography.caption,
                  ),
                  const SizedBox(height: 18),
                  PrimaryButton(
                    label: '切换到局域网直连',
                    icon: Icons.lan_rounded,
                    onPressed: widget.onSwitchToLan,
                  ),
                  const SizedBox(height: 10),
                  SecondaryButton(
                    label: '重试连接云端',
                    icon: Icons.refresh_rounded,
                    onPressed: () => unawaited(_loadCurrentUrl()),
                  ),
                  const SizedBox(height: 10),
                  SecondaryButton(
                    label: '修改云端控制台地址',
                    icon: Icons.dns_rounded,
                    onPressed: widget.onConfigureUrl,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        if (_progress > 0 && _progress < 100)
          LinearProgressIndicator(
            value: _progress / 100.0,
            minHeight: 2.5,
            backgroundColor: Colors.transparent,
            color: AppColors.accentBright,
          ),
        Expanded(child: WebViewWidget(controller: _web)),
      ],
    );
  }
}
