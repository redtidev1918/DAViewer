import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as webview;

import '../diagnostics/app_logger.dart';
import 'proxy_controller.dart';
import 'system_proxy.dart';

enum WebViewProxyState { system, applied, unsupported, failed, direct }

/// WebView2 already follows Windows proxy changes. Adding an override for the
/// same endpoint would pin it and change the shared browser process options.
String? windowsWebViewProxyArgument(
  ProxySource source,
  SystemProxyConfig? proxy,
) {
  if (proxy == null || source == ProxySource.system) return null;
  return '--proxy-server=http://${proxy.host}:${proxy.port}';
}

/// Keeps browser traffic on the same network path as API and download traffic.
///
/// Android supports a process-wide WebView proxy override. Windows requires a
/// WebView2 environment created with browser arguments. macOS uses a small
/// native bridge backed by WKWebsiteDataStore on macOS 14 and later; older
/// versions can still use the OS system proxy.
final class WebViewProxyManager {
  WebViewProxyManager(this._proxyController);

  static const MethodChannel _macChannel = MethodChannel(
    'daviewer/webview_proxy',
  );

  final ProxyController _proxyController;
  webview.WebViewEnvironment? _windowsEnvironment;
  String? _windowsArguments;
  WebViewProxyState _state = WebViewProxyState.direct;
  Future<void>? _preparing;
  bool _windowsLogoutPending = false;

  // The profile is private until the last explicit logout has succeeded,
  // even if creating the environment or deleting its cookies failed earlier.
  webview.WebViewEnvironment? get environment =>
      _windowsLogoutPending ? null : _windowsEnvironment;

  bool get requiresEnvironment =>
      defaultTargetPlatform == TargetPlatform.windows;

  webview.CookieManager? get cookieManager {
    // A null ID creates a *new* default environment in the Windows plugin.
    // Never let a startup race or proxy failure silently select that route.
    if (requiresEnvironment && environment == null) return null;
    return webview.CookieManager.instance(
      webViewEnvironment: _windowsEnvironment,
    );
  }

  WebViewProxyState get state => _state;

  Future<webview.WebViewEnvironment?> prepare({
    bool clearForLogout = false,
  }) async {
    // Hide even a profile whose creation is already in flight. The queued
    // preparation below owns the deletion in that case.
    if (requiresEnvironment && clearForLogout) _windowsLogoutPending = true;
    final active = _preparing;
    if (active != null) {
      await active;
      return prepare();
    }
    final completion = Completer<void>();
    _preparing = completion.future;
    try {
      return await _prepareNow();
    } finally {
      completion.complete();
      if (identical(_preparing, completion.future)) _preparing = null;
    }
  }

  Future<webview.WebViewEnvironment?> _prepareNow() async {
    final proxy = _proxyController.config;
    try {
      if (requiresEnvironment) {
        await _prepareWindows(proxy);
      } else if (Platform.isAndroid) {
        await _prepareAndroid(proxy);
      } else if (Platform.isMacOS) {
        await _prepareMacOS(proxy);
      } else {
        _state = proxy == null
            ? WebViewProxyState.direct
            : _proxyController.source == ProxySource.system
            ? WebViewProxyState.system
            : WebViewProxyState.unsupported;
      }
    } on Object catch (error, stack) {
      _state = WebViewProxyState.failed;
      AppLogger.instance.warning(
        'webview-proxy',
        'failed to prepare WebView proxy',
        error,
        stack,
      );
    }
    return environment;
  }

  Future<void> _prepareAndroid(SystemProxyConfig? proxy) async {
    final controller = webview.ProxyController.instance();
    if (proxy == null || _proxyController.source == ProxySource.system) {
      await controller.clearProxyOverride();
      _state = proxy == null
          ? WebViewProxyState.direct
          : WebViewProxyState.system;
      return;
    }
    await controller.setProxyOverride(
      settings: webview.ProxySettings(
        proxyRules: <webview.ProxyRule>[
          webview.ProxyRule(url: 'http://${proxy.host}:${proxy.port}'),
        ],
      ),
    );
    _state = WebViewProxyState.applied;
  }

  Future<void> _prepareMacOS(SystemProxyConfig? proxy) async {
    if (proxy == null || _proxyController.source == ProxySource.system) {
      final supported = await _macChannel.invokeMethod<bool>('clearProxy');
      _state = proxy == null
          ? WebViewProxyState.direct
          : WebViewProxyState.system;
      AppLogger.instance.info(
        'webview-proxy',
        'macOS native proxy bridge supported=${supported ?? false}',
      );
      return;
    }
    final supported = await _macChannel.invokeMethod<bool>('setProxy', {
      'host': proxy.host,
      'port': proxy.port,
    });
    _state = supported == true
        ? WebViewProxyState.applied
        : WebViewProxyState.unsupported;
  }

  Future<void> _prepareWindows(SystemProxyConfig? proxy) async {
    final clearOnOpen = _windowsLogoutPending;
    final arguments = windowsWebViewProxyArgument(
      _proxyController.source,
      proxy,
    );
    if (_windowsEnvironment == null || arguments != _windowsArguments) {
      final previous = _windowsEnvironment;
      _windowsEnvironment = null;
      if (previous != null) await previous.dispose();
      _windowsEnvironment = await webview.WebViewEnvironment.create(
        settings: webview.WebViewEnvironmentSettings(
          additionalBrowserArguments: arguments,
          // Keep the OAuth redirect inside WebView2. The shared browser
          // process requires identical registrations for every controller.
          customSchemeRegistrations: [
            webview.CustomSchemeRegistration(
              scheme: 'dakit',
              hasAuthorityComponent: true,
            ),
          ],
        ),
      );
      _windowsArguments = arguments;
    }
    if (clearOnOpen) {
      final cookies = webview.CookieManager.instance(
        webViewEnvironment: _windowsEnvironment!,
      );
      if (!await cookies.deleteAllCookies()) {
        throw StateError('WebView2 failed to clear cookies on logout');
      }
      _windowsLogoutPending = false;
    }
    _state = proxy == null
        ? WebViewProxyState.direct
        : arguments == null
        ? WebViewProxyState.system
        : WebViewProxyState.applied;
  }

  Future<void> dispose() async {
    final environment = _windowsEnvironment;
    _windowsEnvironment = null;
    if (environment != null) await environment.dispose();
  }
}
