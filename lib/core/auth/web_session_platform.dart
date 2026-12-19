import 'package:dakit_web/dakit_web.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// flutter_inappwebview_windows 0.6.0 dereferences a null permission
/// response before it can apply its default denial (REG-031). No login or
/// session probe needs device permissions. Keep other platforms unchanged.
Future<PermissionResponse?> Function(InAppWebViewController, PermissionRequest)?
get webSessionPermissionHandler =>
    defaultTargetPlatform == TargetPlatform.windows
    ? (_, _) async => PermissionResponse(
        action: PermissionResponseAction.DENY,
        resources: const [],
      )
    : null;

/// The User-Agent for embedded DeviantArt WebViews (visible login and the
/// headless CSRF browser). Android must present its real WebView UA: a desktop
/// Chrome UA from Android makes PerimeterX treat the WebView as an emulated
/// browser and server-side loop `/users/login` into a challenge lock. Desktop
/// keeps the desktop UA so deviantart.com serves its full login page.
String? webLoginUserAgent({required bool isAndroid}) =>
    isAndroid ? null : webUserAgent;
