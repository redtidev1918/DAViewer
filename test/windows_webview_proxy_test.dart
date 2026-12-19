import 'package:daviewer/core/network/proxy_controller.dart';
import 'package:daviewer/core/network/system_proxy.dart';
import 'package:daviewer/core/network/webview_proxy_manager.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // #164, Windows v0.7.4+243, 2026-12-19. Same endpoint, different owner.
  const endpoint = SystemProxyConfig(host: '127.0.0.1', port: 7890);
  test('system and direct use native WebView2 proxy selection', () {
    expect(windowsWebViewProxyArgument(ProxySource.system, endpoint), isNull);
    expect(windowsWebViewProxyArgument(ProxySource.direct, null), isNull);
  });
  test('explicit routes retain their WebView2 proxy override', () {
    for (final source in [
      ProxySource.manual,
      ProxySource.environment,
      ProxySource.dartDefine,
    ]) {
      expect(
        windowsWebViewProxyArgument(source, endpoint),
        '--proxy-server=http://127.0.0.1:7890',
      );
    }
  });
}
