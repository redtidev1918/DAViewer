import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dakit_flutter/dakit_flutter.dart';
import 'package:daviewer/core/auth/auth_controller.dart';
import 'package:daviewer/core/auth/auth_state.dart';
import 'package:daviewer/core/auth/login_observation.dart';
import 'package:daviewer/core/auth/web_session_controller.dart';
import 'package:daviewer/core/auth/web_session_store.dart';
import 'package:daviewer/core/auth/web_session_status.dart';
import 'package:daviewer/core/data/web_session.dart' as web;
import 'package:daviewer/core/auth/webview_oauth_bridge.dart';
import 'package:daviewer/core/diagnostics/app_logger.dart';
import 'package:daviewer/core/l10n/app_strings.dart';
import 'package:daviewer/core/network/proxy_controller.dart' as network;
import 'package:daviewer/core/network/webview_proxy_manager.dart';
import 'package:daviewer/core/runtime/app_runtime.dart';
import 'package:daviewer/core/runtime/runtime_provider.dart';
import 'package:daviewer/features/web_login/web_login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:dio/dio.dart';
import 'package:daviewer/features/home/home_providers.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

final _sharedTransfers = BackgroundTransferManager(
  diagnostics: AppLogger.instance,
);

final class _LoginEnvironment extends PlatformWebViewEnvironment {
  _LoginEnvironment()
    : super.implementation(const PlatformWebViewEnvironmentCreationParams());

  final ready = Completer<void>();
  WebViewEnvironmentSettings? options;
  int attempts = 0;
  int clears = 0;
  Completer<bool>? clearResult;
  bool failFirst = false;

  @override
  Future<PlatformWebViewEnvironment> create({
    WebViewEnvironmentSettings? settings,
  }) async {
    attempts++;
    options = settings;
    await ready.future;
    if (failFirst && attempts == 1) throw StateError('synthetic failure');
    return this;
  }

  @override
  Future<void> dispose() async {}
}

final class _LoginCookiePlatform extends PlatformCookieManager {
  _LoginCookiePlatform(super.params) : super.implementation();

  @override
  Future<bool> deleteAllCookies() async {
    final environment = params.webViewEnvironment! as _LoginEnvironment;
    environment.clears++;
    return environment.clearResult?.future ?? true;
  }
}

final class _LifecyclePlatform extends InAppWebViewPlatform {
  final environment = _LoginEnvironment();

  @override
  PlatformWebViewEnvironment createPlatformWebViewEnvironmentStatic() =>
      environment;

  @override
  PlatformCookieManager createPlatformCookieManager(
    PlatformCookieManagerCreationParams params,
  ) => _LoginCookiePlatform(params);

  int controllerCreateCalls = 0;
  int reloadCalls = 0;
  bool webViewLoading = false;
  InAppWebViewController? controller;
  PlatformInAppWebViewWidgetCreationParams? params;
  InAppWebViewController? popupController;
  PlatformInAppWebViewWidgetCreationParams? popupParams;
  final Set<String> _activatedKeys = <String>{};
  bool challenge = true;
  String? username;
  WebUri url = WebUri('https://www.deviantart.com/users/login');
  final launches = <Uri>[];
  bool failAuthorize = false;
  bool failHome = false;
  Completer<void>? evidenceGate;
  bool evidenceReadStarted = false;
  int popupOpenerChecks = 0;

  bool activateOnce(Key? key) {
    final id = key?.toString() ?? '<none>';
    return _activatedKeys.add(id);
  }

  @override
  PlatformInAppWebViewController createPlatformInAppWebViewController(
    PlatformInAppWebViewControllerCreationParams params,
  ) {
    controllerCreateCalls += 1;
    return _LifecycleController(params, this);
  }

  @override
  PlatformInAppWebViewController createPlatformInAppWebViewControllerStatic() {
    return _LifecycleController(
      const PlatformInAppWebViewControllerCreationParams(id: 'static'),
      this,
    );
  }

  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    PlatformInAppWebViewWidgetCreationParams params,
  ) {
    return _LifecycleWidget(params, this);
  }

  Future<void> triggerLoadStop() async {
    final controller = this.controller;
    final params = this.params;
    if (controller == null || params == null) return;
    params.onLoadStop?.call(
      controller,
      WebUri('https://www.deviantart.com/users/login'),
    );
  }
}

final class _LoginTokens implements TokenStore {
  AuthTokens? value;
  @override
  Future<void> clear() async => value = null;
  @override
  Future<AuthTokens?> read() async => value;
  @override
  Future<void> write(AuthTokens tokens) async => value = tokens;
}

final class _LoginPending implements PendingAuthorizationStore {
  _LoginPending({this.writeGate});

  final Future<void>? writeGate;
  bool writeStarted = false;
  PendingAuthorization? value;
  @override
  Future<void> clear() async => value = null;
  @override
  Future<PendingAuthorization?> read() async => value;
  @override
  Future<void> write(PendingAuthorization pending) async {
    writeStarted = true;
    if (writeGate != null) await writeGate;
    value = pending;
  }
}

final class _LoginEndpoint implements OAuthEndpoint {
  int exchanges = 0;
  @override
  Future<Map<String, Object?>> postForm(
    Uri endpoint,
    Map<String, String> form,
  ) async {
    if (form['grant_type'] == 'authorization_code') {
      exchanges++;
      expect(form['code_verifier'], isNotEmpty);
      expect(form['code'], 'synthetic-code');
      return {
        'access_token': 'synthetic-new-token',
        'refresh_token': 'synthetic-new-refresh',
        'token_type': 'Bearer',
        'expires_in': 3600,
      };
    }
    return {};
  }
}

final class _LoginNativeCallbacks implements InitialCallbackUriSource {
  final events = StreamController<Uri>.broadcast(sync: true);

  @override
  Future<Uri?> initialUri() async => null;

  @override
  Stream<Uri> get uris => events.stream;
}

final class _LoginCookies extends Fake implements CookieManager {
  final values = <String, String>{
    'userinfo': '{"username":"artist"}',
    'auth': 'old',
  };
  @override
  Future<bool> deleteAllCookies() async {
    values.clear();
    return true;
  }

  @override
  Future<List<Cookie>> getCookies({
    required WebUri url,
    InAppWebViewController? webViewController,
    InAppWebViewController? iosBelow11WebViewController,
  }) async => [
    for (final entry in values.entries)
      Cookie(name: entry.key, value: entry.value),
  ];
}

final class _LoginAdapter implements HttpClientAdapter {
  int rfyCalls = 0;
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Object response;
    if (options.uri.path.endsWith('/user/whoami')) {
      response = {
        'userid': 'synthetic-user',
        'username': 'artist',
        'usericon': 'https://example.test/icon.png',
      };
    } else if (options.uri.path.endsWith('/rfy/deviations')) {
      rfyCalls++;
      response = {
        'deviations': [
          {
            'deviationId': 12345,
            'title': 'Synthetic art',
            'author': {'username': 'artist'},
            'url': 'https://www.deviantart.com/artist/art/test-12345',
          },
        ],
      };
    } else {
      response = {};
    }
    return ResponseBody.fromString(
      jsonEncode(response),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

final class _LifecycleWidget extends PlatformInAppWebViewWidget {
  _LifecycleWidget(super.params, this.platform) : super.implementation();

  final _LifecyclePlatform platform;
  @override
  Widget build(BuildContext context) {
    if (platform.activateOnce(context.widget.key)) {
      final controller = params.controllerFromPlatform!(
        platform.createPlatformInAppWebViewController(
          PlatformInAppWebViewControllerCreationParams(
            id: 'webview',
            webviewParams: params,
          ),
        ),
      );
      // Android constructs one wrapper for onWebViewCreated and caches a
      // second wrapper around the same platform controller for later events.
      final eventController = params.controllerFromPlatform!(
        controller.platform,
      );
      if (params.windowId == null) {
        platform.controller = eventController;
        platform.params = params;
      } else {
        platform.popupController = eventController;
        platform.popupParams = params;
      }
      params.onWebViewCreated?.call(controller);
    }
    return const SizedBox.expand();
  }

  @override
  T controllerFromPlatform<T>(PlatformInAppWebViewController controller) {
    return params.controllerFromPlatform!(controller) as T;
  }

  @override
  void dispose() {}
}

final class _LifecycleController extends PlatformInAppWebViewController {
  _LifecycleController(super.params, this.platform) : super.implementation();

  final _LifecyclePlatform platform;

  @override
  Future<dynamic> evaluateJavascript({
    required String source,
    ContentWorld? contentWorld,
  }) async {
    if (source == '!!window.opener' &&
        identical(platform.popupController?.platform, this)) {
      platform.popupOpenerChecks++;
      return true;
    }
    if (source.contains('JSON.stringify')) {
      final gate = platform.evidenceGate;
      if (gate != null) {
        platform.evidenceReadStarted = true;
        await gate.future;
      }
      return jsonEncode({
        'origin': 'https://www.deviantart.com',
        'csrf': 'synthetic-csrf',
        'username': platform.username,
        'initialized': platform.username != null,
        'challenge': platform.challenge,
      });
    }
    if (source.contains('document.body')) {
      return platform.challenge ? 'Max challenge attempts exceeded' : '';
    }
    return '{"csrf":"fake-token"}';
  }

  @override
  Future<WebUri?> getUrl() async => platform.url;

  @override
  Future<bool> isLoading() async => platform.webViewLoading;

  @override
  Future<String?> getHtml() async => '<html></html>';

  @override
  Future<void> loadUrl({
    required URLRequest urlRequest,
    WebUri? allowingReadAccessTo,
    Uri? iosAllowingReadAccessTo,
  }) async {
    if ((platform.failAuthorize &&
            urlRequest.url!.path == '/oauth2/authorize') ||
        (platform.failHome && urlRequest.url!.path == '/')) {
      platform.failAuthorize = false;
      platform.failHome = false;
      throw PlatformException(
        code: 'native_load_failed',
        message: 'synthetic-private-query',
      );
    }
    platform.url = urlRequest.url!;
    platform.launches.add(platform.url.uriValue);
  }

  @override
  Future<void> reload() async {
    platform.reloadCalls += 1;
  }
}

Future<void> _expectWindowsPermissionDenied(
  PlatformInAppWebViewWidgetCreationParams params,
  InAppWebViewController controller,
) async {
  expect(params.onPermissionRequest, isNotNull);
  final response = await params.onPermissionRequest!(
    controller,
    PermissionRequest(
      origin: WebUri('https://www.deviantart.com'),
      resources: [PermissionResourceType.CAMERA],
    ),
  );
  expect(response, isNotNull);
  expect(response!.action, PermissionResponseAction.DENY);
  expect(response.resources, isEmpty);
}

Uri _loginCallback(Uri authorize) => Uri(
  scheme: 'dakit',
  host: 'oauth',
  path: '/callback',
  queryParameters: {
    'state': authorize.queryParameters['state']!,
    'code': 'synthetic-code',
  },
);

void registerLogoutLoginTest(String failure) {
  final windowsHome403 = failure == 'windows_home_403';
  final cancelBeforeLaunch = failure == 'windows_cancel_before_launch';
  final windowsTimeout = failure.startsWith('windows_timeout');
  final windowsNavigation = failure == 'windows_navigation';
  final windowsPopup = failure == 'windows_popup';
  final popupCallback = failure == 'popup' || windowsPopup;
  final nativePopup =
      failure == 'windows_native_popup' || failure == 'android_native_popup';
  final nativeCallback =
      failure == 'native_callback' ||
      failure == 'windows_retry' ||
      windowsHome403 ||
      nativePopup;
  final androidSocial403 = failure == 'android_social_403';
  final verifyWeb =
      windowsHome403 || failure == 'windows_verify_timeout' || androidSocial403;
  final windows = failure.startsWith('windows');
  final platformKey = windows ? 'windows' : 'android';
  testWidgets(
    cancelBeforeLaunch
        ? 'closing the login page during a pending PKCE write cancels authorization'
        : 'explicit logout then PKCE login restores account, closes and owns one RFY: $failure',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('daviewer-login-'),
      ))!;
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      const secure = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      final values = <String, String>{};
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(paths, (_) async => directory.path);
      messenger.setMockMethodCallHandler(secure, (call) async {
        final args = call.arguments as Map;
        if (call.method == 'read') return values[args['key']];
        if (call.method == 'write') values[args['key']] = args['value'];
        if (call.method == 'delete') values.remove(args['key']);
        return null;
      });
      final logger = (await tester.runAsync(
        () => AppLogger.initialize(fileName: 'login.log'),
      ))!;
      final bridge = WebViewOAuthBridge();
      final native = _LoginNativeCallbacks();
      final pendingWrite = cancelBeforeLaunch ? Completer<void>() : null;
      final pendingStore = _LoginPending(writeGate: pendingWrite?.future);
      final tokens = _LoginTokens();
      final endpoint = _LoginEndpoint();
      final oauth = DAKitOAuthClient(
        timeout: const Duration(minutes: 5),
        config: OAuthConfig(
          clientId: 'synthetic-client',
          redirectUri: Uri.parse('dakit://oauth/callback'),
        ),
        tokenStore: tokens,
        pendingStore: pendingStore,
        launcher: bridge,
        callbacks: bridge.callbacksWithNative(
          native: native,
          pendingStore: pendingStore,
        ),
        endpoint: endpoint,
        diagnostics: logger,
      );
      final adapter = _LoginAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final cookies = _LoginCookies();
      final proxy = network.ProxyController();
      final manager = windows ? WebViewProxyManager(proxy) : null;
      addTearDown(() async {
        await manager?.dispose();
        proxy.dispose();
      });
      final runtime = AppRuntime(
        clientId: 'synthetic-client',
        oauth: oauth,
        transport: OfficialApiClient(
          session: oauth.session,
          dio: dio,
          diagnostics: logger,
        ),
        transfers: _sharedTransfers,
        dio: dio,
        webViewOAuthBridge: bridge,
        webViewProxyManager: manager,
      );
      // Build the store outside the widget test's fake-async zone: its write
      // queue registers continuations in the zone it was created in, and this
      // test drains that queue from tearDown so the history file is closed
      // before the directory is removed.
      final history = Zone.root.run(
        () => LoginHistoryStore(directory: () async => directory),
      );
      final sessionStore = WebSessionStore(
        directoryFactory: () async => directory,
      );
      final container = ProviderContainer(
        overrides: [
          runtimeProvider.overrideWithValue(runtime),
          webSessionProvider.overrideWithValue(web.WebSession(() => cookies)),
          webSessionControllerProvider.overrideWith(
            (ref) => WebSessionController(
              ref,
              store: sessionStore,
              cookieManager: () => cookies,
            ),
          ),
          loginHistoryStoreProvider.overrideWithValue(history),
        ],
      );
      addTearDown(() async {
        await _runWithWidgetMicrotasks(
          tester,
          oauth.authorization.cancelPending,
        );
        await tester.pump(const Duration(milliseconds: 5));
        container.dispose();
        // Drain the history write queue before removing its directory: a
        // still-open history file makes the recursive delete fail on Windows.
        // Continue pumping the widget zone while native and file operations
        // complete so both queues can finish during parallel suite runs.
        await _runWithWidgetMicrotasks(tester, history.flush);
        await _runWithWidgetMicrotasks(tester, bridge.dispose);
        await _runWithWidgetMicrotasks(tester, () async {
          await native.events.close();
        });
        await _runWithWidgetMicrotasks(tester, logger.dispose);
        await tester.runAsync(() async {
          messenger.setMockMethodCallHandler(paths, null);
          messenger.setMockMethodCallHandler(secure, null);
          await directory.delete(recursive: true);
        });
      });
      final auth = container.read(authControllerProvider.notifier);
      // Settle constructor microtasks in the widget zone before awaiting
      // real filesystem work in runAsync. SDK persistence is serialized.
      await tester.pump();
      await oauth.session.save(
        AuthTokens(
          accessToken: 'synthetic-old-token',
          tokenType: 'Bearer',
          refreshToken: 'synthetic-old-refresh',
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
        ),
      );
      auth.state = const AuthState(status: AuthStatus.signedIn);
      await _runWithWidgetMicrotasks(tester, auth.logout);
      expect(auth.state.oauthSignedIn, isFalse);
      expect(tokens.value, isNull);
      expect(cookies.values, isEmpty);
      final platform = _LifecyclePlatform()
        ..challenge = false
        ..failAuthorize = failure == 'authorize'
        ..failHome = failure == 'home';
      InAppWebViewPlatform.instance = platform;
      if (windows && !cancelBeforeLaunch && failure != 'windows_retry') {
        // Runtime preparation can still be pending after the startup budget.
        unawaited(manager!.prepare());
      } else if (failure == 'windows_retry') {
        platform.environment.failFirst = true;
      }
      final navigator = GlobalKey<NavigatorState>();
      if (androidSocial403 || failure == 'android_native_popup') {
        await tester.binding.setSurfaceSize(const Size(360, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));
      } else if (windowsHome403) {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
      }
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: navigator,
            home: const Scaffold(body: Text('home')),
          ),
        ),
      );
      unawaited(
        navigator.currentState!.push(
          MaterialPageRoute<void>(builder: (_) => const WebLoginScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));
      // Login starts automatically in the only view sharing the web
      // session needed for personalized recommendations.
      expect(find.byKey(const ValueKey('login-use-browser')), findsNothing);
      expect(find.byKey(const ValueKey('login-use-embedded')), findsNothing);
      expect(find.byKey(ValueKey('$platformKey-browser-login')), findsNothing);
      if (pendingWrite != null) {
        for (var i = 0; i < 100 && !pendingStore.writeStarted; i++) {
          await tester.pump(const Duration(milliseconds: 5));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
        }
        expect(pendingStore.writeStarted, isTrue);
        expect(oauth.isAuthorizing, isTrue);
        expect(platform.launches, isEmpty);
        navigator.currentState!.pop();
        await tester.pumpAndSettle();
        expect(find.byType(WebLoginScreen), findsNothing);
        pendingWrite.complete();
        platform.environment.ready.complete();
        for (var i = 0; i < 100 && auth.state.isLoggingIn; i++) {
          await tester.pump(const Duration(milliseconds: 10));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
        }
        await tester.pump(const Duration(seconds: 1));
        expect(oauth.isAuthorizing, isFalse);
        expect(auth.state.isLoggingIn, isFalse);
        expect(auth.state.oauthSignedIn, isFalse);
        expect(pendingStore.value, isNull);
        expect(platform.launches, isEmpty);
        expect(platform.controllerCreateCalls, 0);
        expect(endpoint.exchanges, 0);
        return;
      }
      if (windows) {
        // Logout queued native cookie work in the real I/O zone. Wait for
        // that barrier before testing the independent WebView2 barrier.
        Future<void> settleCookies() => _runWithWidgetMicrotasks(
          tester,
          () => container
              .read(webSessionControllerProvider.notifier)
              .cookieMutations,
        );
        await settleCookies();
        await tester.pump(const Duration(milliseconds: 350));
        expect(platform.controllerCreateCalls, 0);
        expect(platform.environment.attempts, 1);
        expect(manager!.cookieManager, isNull);
        platform.environment.ready.complete();
        await tester.pump();
        await tester.pump();
        if (failure == 'windows_retry') {
          expect(platform.controllerCreateCalls, 0);
          expect(manager.state, WebViewProxyState.failed);
          final s = strings(container.read(appLanguageProvider));
          expect(find.text(s.loginWebView2Unavailable), findsOneWidget);
          expect(find.text(s.loginBrowserOpenFailed), findsNothing);
          await tester.tap(find.byIcon(Icons.refresh));
          await settleCookies();
          await tester.pump();
          expect(find.text(s.loginWebView2Unavailable), findsNothing);
        }
        expect(
          platform.environment.attempts,
          failure == 'windows_retry' ? 2 : 1,
        );
        expect(platform.controllerCreateCalls, 1);
        expect(platform.params!.webViewEnvironment, same(platform.environment));
        expect(manager.environment!.platform, same(platform.environment));
        expect(
          manager.cookieManager?.platform.params.webViewEnvironment,
          same(platform.environment),
        );
      }
      // Real I/O/logger flushes interleave with the OAuth and platform callbacks.
      await tester.runAsync(() async {
        for (var i = 0; i < 100 && platform.launches.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      });
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      });
      await tester.pump();
      if (failure == 'authorize') {
        await tester.pump(const Duration(milliseconds: 350));
        expect(
          find.text(
            strings(container.read(appLanguageProvider)).loginBrowserOpenFailed,
          ),
          findsOneWidget,
        );
        expect(endpoint.exchanges, 0);
        final refresh = find.descendant(
          of: find.byType(AppBar),
          matching: find.byIcon(Icons.refresh),
        );
        await tester.tap(refresh);
        await tester.pump();
      }
      expect(platform.launches, hasLength(1));
      expect(platform.controllerCreateCalls, 1);
      final hints = strings(container.read(appLanguageProvider));
      if (windowsTimeout || windowsNavigation) {
        // REG-031, Windows candidate R3, 2026-12-19. Refresh after the
        // authorization deadline must never reload the expired page first.
        final original = platform.launches.single;
        final expired = WebUri(original.toString());
        final main = platform.controller!;
        final params = platform.params!;
        params.onLoadStart!(main, expired);
        void abortOldLoad() {
          params.onReceivedError!(
            main,
            WebResourceRequest(url: expired, isForMainFrame: true),
            WebResourceError(
              type: WebResourceErrorType.CONNECTION_ABORTED,
              description: 'CONNECTION_ABORTED',
            ),
          );
        }

        if (windowsNavigation || failure == 'windows_timeout_error') {
          abortOldLoad();
          await tester.pump();
          await tester.pump();
          expect(find.text(hints.loginBrowserOpenFailed), findsOneWidget);
        }
        if (windowsNavigation) {
          // A new main-frame navigation supersedes an earlier failure.
          // Its UI and observation window must survive late old events.
          final current = WebUri('https://www.deviantart.com/join');
          platform.webViewLoading = true;
          platform.url = current;
          params.onLoadStart!(main, current);
          abortOldLoad();
          params.onLoadStop!(main, expired);
          await tester.pump();
          await tester.pump();
          expect(find.text(hints.loginBrowserOpenFailed), findsNothing);
          expect(find.byType(LinearProgressIndicator), findsOneWidget);
          platform.webViewLoading = false;
          params.onLoadStop!(main, current);
          await tester.pump();
          expect(find.byType(LinearProgressIndicator), findsNothing);
        } else {
          if (failure == 'windows_timeout_popup') {
            expect(
              await params.onCreateWindow!(
                main,
                CreateWindowAction(
                  request: URLRequest(url: WebUri('about:blank')),
                  isForMainFrame: true,
                  hasGesture: true,
                  windowId: 75,
                ),
              ),
              isTrue,
            );
            await tester.pump();
            expect(
              find.byKey(const ValueKey('web-login-popup-75')),
              findsOneWidget,
            );
          }
          await tester.pump(const Duration(minutes: 5, seconds: 1));
          // Let the SDK finish cancelling both callback subscriptions. Tap
          // immediately when the timeout first becomes visible to the user.
          for (var i = 0; i < 100 && auth.state.isLoggingIn; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 5)),
            );
            await tester.pump();
          }
          await tester.pump();
          expect(auth.state.isLoggingIn, isFalse);
          expect(
            auth.state.error,
            isA<DAKitException>().having(
              (error) => error.code,
              'code',
              'oauth.callback.timeout',
            ),
          );
          expect(oauth.isAuthorizing, isFalse);
          expect(pendingStore.value, isNull);
          expect(find.text(hints.loginCallbackTimeout), findsOneWidget);
          expect(find.text(hints.loginBrowserOpenFailed), findsNothing);
          expect(find.byType(LinearProgressIndicator), findsNothing);
          final refresh = find.descendant(
            of: find.byType(AppBar),
            matching: find.byIcon(Icons.refresh),
          );
          await tester.tap(refresh);
          await tester.tap(refresh);
          await tester.pump();
          expect(platform.reloadCalls, 0);
          for (var i = 0; i < 100 && platform.launches.length < 2; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 5)),
            );
            await tester.pump();
          }
          expect(platform.launches.length, 2);
          final current = platform.launches.last;
          for (final key in ['state', 'code_challenge']) {
            expect(current.queryParameters[key], isNotEmpty);
            expect(
              current.queryParameters[key] != original.queryParameters[key],
              isTrue,
              reason: 'Refresh must start a new PKCE transaction',
            );
          }
          expect(
            find.byKey(const ValueKey('web-login-popup-75')),
            findsNothing,
          );
          expect(find.text(hints.loginBrowserOpenFailed), findsNothing);
          final oldCallback = Uri.parse('dakit://oauth/callback').replace(
            queryParameters: {
              'state': original.queryParameters['state']!,
              'code': 'expired-code',
            },
          );
          native.events.add(oldCallback);
          params.onUpdateVisitedHistory!(
            main,
            WebUri(oldCallback.toString()),
            false,
          );
          await tester.pump();
          expect(endpoint.exchanges, 0);
          expect(platform.launches, [original, current]);
          expect(platform.controller, same(main));
        }
      }
      final authorize = platform.launches.last;
      expect(
        platform.controllerCreateCalls,
        failure == 'windows_timeout_popup' ? 2 : 1,
      );
      expect(oauth.isAuthorizing, isTrue);
      expect(authorize.origin, 'https://www.deviantart.com');
      expect(authorize.queryParameters['code_challenge'], isNotEmpty);
      expect(authorize.queryParameters['state'], pendingStore.value!.state);
      expect(authorize.path, '/oauth2/authorize');
      expect(
        platform.params!.initialSettings!.useShouldOverrideUrlLoading,
        !windows,
      );
      expect(find.text(hints.verificationHint), findsOneWidget);
      expect(find.text(hints.socialSignInRejected), findsNothing);
      expect(find.byKey(ValueKey('$platformKey-browser-login')), findsNothing);
      if (windows) {
        await _expectWindowsPermissionDenied(
          platform.params!,
          platform.controller!,
        );
        final registration =
            platform.environment.options!.customSchemeRegistrations!.single;
        expect(registration.scheme, 'dakit');
        expect(registration.hasAuthorityComponent, isTrue);
        expect(registration.treatAsSecure, isNot(isTrue));
        expect(registration.allowedOrigins, isNull);
      }
      final callback = _loginCallback(authorize);
      if (androidSocial403) {
        // REG-030, Android device 2026-12-10. The primary DeviantArt frame
        // reported an HTTP 403 XHR after the Google child closed.
        await tester.pump(const Duration(milliseconds: 350));
        const path = '/_puppy/dasignupsignin/signin_social';
        const site = 'https://www.deviantart.com';
        final controller = platform.controller!;
        final params = platform.params!;
        params.onLoadStart!(controller, WebUri('$site/join'));
        void httpError(String url, {int status = 403, bool main = false}) {
          params.onReceivedHttpError!(
            controller,
            WebResourceRequest(url: WebUri(url), isForMainFrame: main),
            WebResourceResponse(statusCode: status),
          );
        }

        httpError('https://www.deviantart.com.example.org$path');
        httpError('http://www.deviantart.com$path');
        httpError('$site:444$path');
        httpError('$site$path/other');
        httpError('$site$path', status: 429);
        httpError('$site$path', main: true);
        await tester.pump();
        expect(find.text(hints.socialSignInRejected), findsNothing);
        httpError('$site$path?ignored=synthetic-private-query');
        await tester.pump();
        expect(find.text(hints.socialSignInRejected), findsOneWidget);
        expect(find.text(hints.verificationHint), findsNothing);
        expect(platform.reloadCalls, 0);
        expect(platform.launches, [authorize]);
        expect(platform.controller, same(controller));
        expect(endpoint.exchanges, 0);
      }
      if (windowsPopup) {
        // flutter_inappwebview_windows 0.6.0 NewWindowRequested falls back
        // to navigating the original page unless the child is attached.
        final opener = platform.controller!;
        final create = platform.params!.onCreateWindow;
        expect(create, isNotNull);
        final child = CreateWindowAction(
          request: URLRequest(
            url: WebUri('https://accounts.google.com/v3/signin/accountchooser'),
          ),
          isForMainFrame: true,
          hasGesture: true,
          windowId: 72,
        );
        expect(await create!(opener, child), isTrue);
        await tester.pump();
        final previous = platform.popupController!;
        final params = platform.popupParams!;
        expect(params.windowId, 72);
        expect(params.webViewEnvironment, same(platform.environment));
        expect(params.initialUrlRequest, isNull);
        expect(params.initialSettings!.javaScriptEnabled, isTrue);
        expect(params.initialSettings!.useShouldOverrideUrlLoading, isFalse);
        await _expectWindowsPermissionDenied(params, previous);
        params.onLoadStop!(
          previous,
          WebUri('https://accounts.google.com/gsi/transform'),
        );
        await tester.pump();
        expect(platform.popupOpenerChecks, 1);
        params.onCloseWindow!(previous);
        await tester.pump();
        expect(find.byKey(const ValueKey('web-login-popup-72')), findsNothing);
        // Late navigation on a disposed child cannot claim a valid redirect.
        params.onLoadStart!(previous, WebUri(callback.toString()));
        await tester.pump();
        expect(platform.launches, [authorize]);
        expect(platform.controller, same(opener));
        expect(endpoint.exchanges, 0);
      }
      if (popupCallback || nativePopup) {
        final opener = platform.controller!;
        final params = platform.params!;
        final createWindow = params.onCreateWindow;
        expect(createWindow, isNotNull);
        final popup = CreateWindowAction(
          request: URLRequest(url: WebUri('about:blank')),
          isForMainFrame: true,
          hasGesture: true,
          windowId: 73,
        );
        expect(await createWindow!(opener, popup), isTrue);
        await tester.pump();
        expect(platform.popupParams?.windowId, 73);
        expect(platform.popupParams?.initialUrlRequest, isNull);
        if (!windows) expect(platform.popupParams!.onPermissionRequest, isNull);
        expect(platform.controller, same(opener));
        expect(await createWindow(opener, popup), isFalse);
        expect(endpoint.exchanges, 0);
        expect(platform.launches, [authorize]);
      }
      if (failure == 'web_unconfirmed') {
        for (final url in [
          WebUri('https://accounts.google.com/v3/signin/accountchooser'),
          WebUri('https://accounts.google.com/signin/oauth/v3/consent'),
        ]) {
          platform.url = url;
          platform.params!.onLoadStart!(platform.controller!, url);
          platform.params!.onUpdateVisitedHistory!(
            platform.controller!,
            url,
            false,
          );
          platform.params!.onLoadStop!(platform.controller!, url);
        }
        // The browser observation budget may expire while the user is still
        // entering credentials. That is not failed post-OAuth verification.
        await tester.pump(const Duration(seconds: 21));
        final s = strings(container.read(appLanguageProvider));
        expect(auth.state.oauthSignedIn, isFalse);
        expect(find.text(s.recommendedSessionUnverified), findsNothing);
        expect(
          find.text('${s.loginSuccess} ${s.recommendedSessionUnverified}'),
          findsNothing,
        );
        expect(find.text(s.syncingAfterLogin), findsNothing);
      }
      if (failure == 'web_first') {
        cookies.values.addAll({
          'userinfo': '{"username":"artist"}',
          'auth': 'synthetic-cookie',
        });
        platform.username = 'artist';
        platform.url = WebUri('https://www.deviantart.com/');
        platform.params!.onLoadStop!(platform.controller!, platform.url);
        await tester.pump(const Duration(milliseconds: 10));
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        });
        expect(
          container.read(webSessionControllerProvider).isLoggedIn,
          isFalse,
        );
      }
      if (failure == 'windows') {
        // WebView2 159.0.4402.55, local 302 probe (REG-031). A registered
        // scheme without a document ends with status 9 and the *previous*
        // HTTP source. A late redirect cannot break the current login.
        final previous = WebUri(authorize.toString());
        final params = platform.params!;
        final controller = platform.controller!;
        params.onLoadStart!(controller, previous);
        params.onLoadStart!(
          controller,
          WebUri('dakit://oauth/callback?state=obsolete&code=probe'),
        );
        params.onReceivedError!(
          controller,
          WebResourceRequest(url: previous, isForMainFrame: true),
          WebResourceError(
            type: WebResourceErrorType.CONNECTION_ABORTED,
            description: 'CONNECTION_ABORTED',
          ),
        );
        await tester.pump(const Duration(milliseconds: 350));
        expect(
          find.text(
            strings(container.read(appLanguageProvider)).loginBrowserOpenFailed,
          ),
          findsNothing,
        );
        expect(endpoint.exchanges, 0);
        expect(platform.launches, hasLength(1));
        // REG-031, 2026-12-19 16:17:46. NavigationCompleted used the
        // preceding HTTP source when /oauth2/authorize was aborted.
        // Only a terminal failure of the current navigation may stop the UI.
        final source = WebUri('https://www.deviantart.com/join');
        platform.url = source;
        params.onLoadStart!(controller, previous);
        void aborted() => params.onReceivedError!(
          controller,
          WebResourceRequest(url: source, isForMainFrame: true),
          WebResourceError(
            type: WebResourceErrorType.CONNECTION_ABORTED,
            description: 'CONNECTION_ABORTED',
          ),
        );
        platform.webViewLoading = true;
        aborted();
        await tester.pump();
        expect(find.text(hints.loginBrowserOpenFailed), findsNothing);
        platform.webViewLoading = false;
        aborted();
        params.onLoadStart!(controller, previous);
        await tester.pump();
        expect(find.text(hints.loginBrowserOpenFailed), findsNothing);
        aborted();
        await tester.pump();
        await tester.pump();
        expect(find.text(hints.loginBrowserOpenFailed), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(platform.launches, [authorize]);
        expect(endpoint.exchanges, 0);
        params.onLoadStart!(controller, previous);
        await tester.pump();
        expect(find.text(hints.loginBrowserOpenFailed), findsNothing);
        platform.url = previous;
      }
      await tester.runAsync(() async {
        final controller = popupCallback
            ? platform.popupController!
            : platform.controller!;
        final params = popupCallback ? platform.popupParams! : platform.params!;
        final stale = callback.replace(
          queryParameters: {
            ...callback.queryParameters,
            'state': 'synthetic-old-transaction',
          },
        );
        params.onUpdateVisitedHistory!(
          controller,
          WebUri(stale.toString()),
          false,
        );
        native.events.add(stale);
        final authorizePaths = [
          if (windowsTimeout) '/oauth2/authorize',
          '/oauth2/authorize',
        ];
        expect(platform.launches.map((uri) => uri.path), authorizePaths);
        final subframePolicy = await params.shouldOverrideUrlLoading!(
          controller,
          NavigationAction(
            request: URLRequest(url: WebUri(callback.toString())),
            isForMainFrame: false,
          ),
        );
        expect(subframePolicy, NavigationActionPolicy.CANCEL);
        expect(platform.launches.map((uri) => uri.path), authorizePaths);
        final url = WebUri(callback.toString());
        if (nativeCallback) {
          // Prove that the OS route works on its own, without a WebView event.
          native.events.add(callback);
        } else if (windows) {
          // WebView2 sends NavigationStarting for a 302 to the registered
          // scheme. No Fetch.requestPaused or history event is required.
          params.onLoadStart!(controller, url);
          params.onLoadStart!(controller, url);
        } else {
          final policy = await platform.params!.shouldOverrideUrlLoading!(
            platform.controller!,
            NavigationAction(
              request: URLRequest(url: url),
              isForMainFrame: true,
            ),
          );
          expect(policy, NavigationActionPolicy.CANCEL);
          params.onLoadStart!(controller, url);
          params.onUpdateVisitedHistory!(controller, url, false);
        }
        if (failure == 'web_first') {
          params.onLoadStop!(controller, platform.url);
        }
      });
      // A token save and the account read span real file I/O and the widget
      // zone. A fixed delay inside runAsync can starve the widget continuation.
      // Wait for the actual terminal state while advancing both queues.
      final accountResult = Completer<void>();
      final accountListener = container.listen(authControllerProvider, (
        _,
        next,
      ) {
        if (!accountResult.isCompleted &&
            (next.account != null || next.error != null || !next.isLoggingIn)) {
          accountResult.complete();
        }
      }, fireImmediately: true);
      try {
        await _runWithWidgetMicrotasks(tester, () => accountResult.future);
      } finally {
        accountListener.close();
      }
      expect(endpoint.exchanges, 1);
      expect(auth.state.account?.username, 'artist');
      expect(auth.state.oauthSignedIn, isTrue);
      native.events.add(callback);
      if (nativeCallback) {
        // A late duplicate from the embedded page must not trigger another
        // exchange or a second navigation back to the DeviantArt homepage.
        platform.params!.onLoadStart!(
          platform.controller!,
          WebUri(callback.toString()),
        );
      }
      await tester.pump();
      if (popupCallback || nativePopup) {
        expect(find.byKey(const ValueKey('web-login-popup-73')), findsNothing);
      }
      if (verifyWeb) {
        final main = platform.controller!;
        final params = platform.params!;
        final home = platform.url;
        expect(home.toString(), 'https://www.deviantart.com/');
        params.onLoadStart!(main, home);
        await tester.pump();
        expect(find.text(hints.verificationHint), findsNothing);
        final verify = find.byKey(ValueKey('$platformKey-verify-web'));
        expect(verify, findsNothing);
        final homeBlocked = find.byKey(const ValueKey('web-session-home-403'));
        if (windowsHome403) {
          // Windows R5, 2026-12-19. OAuth and account succeeded at 16:51:11.
          // The WebView2 home document then returned HTTP 403 at 16:51:13.
          // NavigationCompleted reports an HTTP error instead of onLoadStop.
          params.onReceivedHttpError!(
            main,
            WebResourceRequest(url: home, isForMainFrame: false),
            WebResourceResponse(statusCode: 403),
          );
          await tester.pump();
          expect(homeBlocked, findsNothing);
          expect(verify, findsNothing);
          final savedTokens = tokens.value;
          expect(savedTokens, isNotNull);
          params.onReceivedHttpError!(
            main,
            WebResourceRequest(url: home, isForMainFrame: true),
            WebResourceResponse(statusCode: 403),
          );
          await tester.pump();
          expect(homeBlocked, findsOneWidget);
          expect(
            find.descendant(
              of: homeBlocked,
              matching: find.textContaining('403'),
              matchRoot: true,
            ),
            findsOneWidget,
          );
          expect(auth.state.oauthSignedIn, isTrue);
          expect(auth.state.account?.username, 'artist');
          expect(tokens.value, same(savedTokens));
          expect(endpoint.exchanges, 1);
          expect(platform.launches.map((u) => u.path), [
            '/oauth2/authorize',
            '/',
          ]);
          expect(platform.reloadCalls, 0);
          expect(platform.controllerCreateCalls, 1);
          expect(find.byType(LinearProgressIndicator), findsNothing);
        } else {
          params.onLoadStop!(main, platform.url);
          await tester.pump(const Duration(seconds: 21));
          expect(homeBlocked, findsNothing);
          expect(find.text(hints.verifyWebSessionHint), findsOneWidget);
        }
        expect(verify, findsOneWidget);
        expect(find.text(hints.socialSignInRejected), findsNothing);
        expect(cookies.values, isEmpty);
        expect(adapter.rfyCalls, 0);
        expect(container.read(webSessionStatusProvider).isHealthy, isFalse);
        await tester.tap(verify);
        await tester.pump();
        expect(platform.controller, same(main));
        if (windowsHome403) {
          expect(homeBlocked, findsNothing);
          // Late completion of the old homepage must not mask the current
          // verification page or cause an automatic reload.
          params.onReceivedHttpError!(
            main,
            WebResourceRequest(url: home, isForMainFrame: true),
            WebResourceResponse(statusCode: 403),
          );
          await tester.pump();
          expect(homeBlocked, findsNothing);
          expect(auth.state.oauthSignedIn, isTrue);
          expect(platform.reloadCalls, 0);
          expect(endpoint.exchanges, 1);
          expect(adapter.rfyCalls, 0);
        }
        expect(platform.launches.map((u) => u.path), [
          '/oauth2/authorize',
          '/',
          '/users/login',
        ]);
        final create = platform.params!.onCreateWindow!;
        final opener = platform.controller!;
        final popup = CreateWindowAction(
          request: URLRequest(url: WebUri('about:blank')),
          isForMainFrame: true,
          hasGesture: true,
          windowId: 74,
        );
        expect(await create(opener, popup), isTrue);
        await tester.pump();
        expect(platform.popupParams?.windowId, 74);
        platform.popupParams!.onCloseWindow!(platform.popupController!);
        await tester.pump();
        expect(platform.controller, same(opener));
        expect(endpoint.exchanges, 1);
      }
      expect(
        platform.launches.where((uri) => uri.path == '/'),
        hasLength(failure == 'home' ? 0 : 1),
      );
      if (failure == 'home_transport' || failure == 'renderer') {
        final previousController = platform.controller!;
        final params = platform.params!;
        final refresh = find.descendant(
          of: find.byType(AppBar),
          matching: find.byIcon(Icons.refresh),
        );
        final s = strings(container.read(appLanguageProvider));
        if (failure == 'home_transport') {
          final error = WebResourceError(
            type: WebResourceErrorType.CANNOT_CONNECT_TO_HOST,
            description: 'net::ERR_CONNECTION_CLOSED synthetic-private-error',
          );
          final request = WebResourceRequest(
            url: platform.url,
            isForMainFrame: false,
          );
          params.onReceivedError!(previousController, request, error);
          await tester.pump();
          expect(find.text(s.loginBrowserOpenFailed), findsNothing);
          request.isForMainFrame = true;
          params.onReceivedError!(previousController, request, error);
        } else {
          params.onRenderProcessGone!(
            previousController,
            RenderProcessGoneDetail(didCrash: true),
          );
        }
        await tester.pump(const Duration(milliseconds: 450));
        expect(find.text(s.loginBrowserOpenFailed), findsOneWidget);
        await tester.tap(refresh);
        await tester.pump();
        expect(platform.launches.map((url) => url.path), [
          '/oauth2/authorize',
          '/',
          '/',
        ]);
        if (failure == 'renderer') {
          expect(platform.controller, isNot(same(previousController)));
          params.onUpdateVisitedHistory!(
            previousController,
            WebUri(callback.toString()),
            false,
          );
          expect(platform.launches, hasLength(3));
        }
        expect(endpoint.exchanges, 1);
      }
      if (failure == 'web_unconfirmed') {
        final s = strings(container.read(appLanguageProvider));
        expect(find.text(s.syncingAfterLogin), findsOneWidget);
        final pendingEvidence = Completer<void>();
        platform.evidenceGate = pendingEvidence;
        platform.params!.onLoadStop!(platform.controller!, platform.url);
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        expect(platform.evidenceReadStarted, isTrue);
        await tester.pump(const Duration(seconds: 21));
        expect(find.text(s.syncingAfterLogin), findsNothing);
        expect(
          find.text('${s.loginSuccess} ${s.recommendedSessionUnverified}'),
          findsOneWidget,
        );
        expect(auth.state.oauthSignedIn, isTrue);
        expect(tokens.value, isNotNull);
        expect(adapter.rfyCalls, 0);
        expect(cookies.values, isEmpty);
        // A native read completing after the observation window is stale.
        // It must not close the login route or initiate RFY. Keep the new
        // Cookies intact; only a fresh document observation can accept them.
        cookies.values.addAll({
          'userinfo': '{"username":"artist"}',
          'auth': 'synthetic-cookie',
        });
        platform.username = 'artist';
        pendingEvidence.complete();
        await tester.pump(const Duration(milliseconds: 10));
        expect(find.byType(WebLoginScreen), findsOneWidget);
        expect(
          container.read(webSessionStatusProvider).state,
          isNot(WebSessionStatusState.healthy),
        );
        expect(adapter.rfyCalls, 0);
        expect(cookies.values['auth'], 'synthetic-cookie');
        final refresh = find.descendant(
          of: find.byType(AppBar),
          matching: find.byIcon(Icons.refresh),
        );
        await tester.tap(refresh);
        await tester.pump();
        expect(platform.reloadCalls, 1);
        expect(endpoint.exchanges, 1);
      }
      if (failure == 'home') {
        await tester.pump(const Duration(milliseconds: 350));
        expect(
          find.text(
            strings(container.read(appLanguageProvider)).loginBrowserOpenFailed,
          ),
          findsOneWidget,
        );
        expect(
          find.text(strings(container.read(appLanguageProvider)).loginSuccess),
          findsNothing,
        );
        expect(platform.url.path, '/oauth2/authorize');
        final refresh = find.descendant(
          of: find.byType(AppBar),
          matching: find.byIcon(Icons.refresh),
        );
        await tester.tap(refresh);
        await tester.pump();
        expect(platform.url.path, '/');
        expect(endpoint.exchanges, 1);
      }
      if (failure != 'web_first') {
        expect(
          find.byType(WebLoginScreen),
          findsOneWidget,
        ); // OAuth alone cannot close
        if (failure == 'none') {
          platform.username = 'artist';
          platform.params!.onLoadStop!(platform.controller!, platform.url);
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.byType(WebLoginScreen), findsOneWidget);
          expect(container.read(webSessionStatusProvider).isHealthy, isFalse);
        }
        cookies.values.addAll({
          'userinfo': '{"username":"artist"}',
          'auth': 'synthetic-cookie',
        });
        platform.username = 'artist';
        platform.url = WebUri('https://www.deviantart.com/');
        if (failure == 'none') {
          // The live cookie store can catch up without another page event.
          await tester.pump(const Duration(milliseconds: 500));
        } else if (windowsHome403) {
          // Windows R6, 2026-12-19. After website verification, the main
          // document returned to / at 17:38:15. Done at 17:38:17 disposed
          // the observer before WebView2 had even delivered the load stop.
          final main = platform.controller!;
          final params = platform.params!;
          final pendingEvidence = Completer<void>();
          platform.evidenceGate = pendingEvidence;
          final done = find.descendant(
            of: find.byType(AppBar),
            matching: find.byIcon(Icons.check),
          );
          Future<void> tapDoneWhilePending() async {
            await tester.tap(done);
            await tester.pump(const Duration(milliseconds: 350));
            expect(find.text(hints.leaveBeforeVerification), findsOneWidget);
            expect(navigator.currentState!.canPop(), isTrue);
            expect(find.byType(WebLoginScreen), findsOneWidget);
            expect(platform.controller, same(main));
            expect(platform.reloadCalls, 0);
            expect(platform.launches.map((u) => u.path), [
              '/oauth2/authorize',
              '/',
              '/users/login',
            ]);
            expect(auth.state.oauthSignedIn, isTrue);
            expect(endpoint.exchanges, 1);
            expect(container.read(webSessionStatusProvider).isHealthy, isFalse);
            expect(adapter.rfyCalls, 0);
          }

          platform.webViewLoading = true;
          params.onLoadStart!(main, platform.url);
          await tester.pump(const Duration(seconds: 2));
          await tapDoneWhilePending();
          expect(platform.evidenceReadStarted, isFalse);

          // A late load stop still has to read the page identity. Keep the
          // same document alive until the asynchronous read completes.
          platform.webViewLoading = false;
          params.onLoadStop!(main, platform.url);
          await tester.pump();
          expect(platform.evidenceReadStarted, isTrue);
          await tapDoneWhilePending();
          pendingEvidence.complete();
          await tester.pump();
        } else {
          platform.params!.onLoadStop!(platform.controller!, platform.url);
        }
      }
      await tester.runAsync(() async {
        for (
          var i = 0;
          i < 100 &&
              container.read(webSessionControllerProvider).isLoggedIn != true;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      });
      for (
        var i = 0;
        i < 100 &&
            container.read(webSessionStatusProvider).state !=
                WebSessionStatusState.healthy;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 5));
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        });
      }
      await tester.pumpAndSettle();
      expect(find.byType(WebLoginScreen), findsNothing);
      expect(
        container.read(webSessionStatusProvider).state,
        WebSessionStatusState.healthy,
      );
      // Read back the persisted identity in the real I/O zone. The store's
      // static queue must outlive this widget test's fake clock when several
      // login scenarios share an isolate.
      await _runWithWidgetMicrotasks(tester, () async {
        final saved = await sessionStore.read();
        expect(saved['username'], 'artist');
        expect(saved['cookies'], isNotEmpty);
      });
      container.read(personalizedFeedProvider.notifier);
      for (
        var i = 0;
        i < 100 && container.read(personalizedFeedProvider).items.isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 5));
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        });
      }
      expect(adapter.rfyCalls, 1);
      expect(container.read(personalizedFeedProvider).items, hasLength(1));
      var flushed = false;
      unawaited(logger.flush().then((_) => flushed = true));
      for (var i = 0; i < 1000 && !flushed; i++) {
        await tester.pump(const Duration(milliseconds: 5));
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        });
      }
      expect(flushed, isTrue);
      final log = await tester.runAsync(
        () => File('${logger.logsDirectory}/login.log').readAsString(),
      );
      expect(
        log,
        contains('authorize dispatched target=login_screen listener=true'),
      );
      expect(log, contains('callback received path=/callback'));
      expect('callback received path=/callback'.allMatches(log!).length, 1);
      expect(
        'authorize dispatched target=login_screen'.allMatches(log).length,
        windowsTimeout ? 2 : 1,
      );
      if (windowsTimeout) {
        expect(log, isNot(contains('expired-code')));
      }
      final callbackChannel = nativeCallback ? 'native' : 'embedded';
      expect(log, contains('native redirect observed'));
      expect(log, isNot(contains('synthetic-old-transaction')));
      expect(log, isNot(contains('synthetic-code')));
      if (windowsPopup) {
        expect(log, contains('Google return popup opener=true'));
      }
      if (androidSocial403) {
        expect(log, isNot(contains('synthetic-private-query')));
        expect('social sign-in rejected http=403'.allMatches(log).length, 1);
      }
      expect(
        log,
        contains('callback received path=/callback channel=$callbackChannel'),
      );
      expect(log, contains('oauth.callback.validated'));
      expect(log, contains('oauth.session.saved'));
      expect(log, contains('reason=login_completed'));
      expect(log, contains('phase=accepted'));
      if (failure == 'authorize' || failure == 'home') {
        expect(log, contains('navigation failed source=oauth_'));
        expect(log, isNot(contains('synthetic-private-query')));
      }
      if (failure == 'home_transport') {
        expect(log, contains('load error mainFrame=false'));
        expect(log, contains('load error mainFrame=true'));
        expect(log, contains('chromium=net::ERR_CONNECTION_CLOSED'));
        expect(log, isNot(contains('synthetic-private-error')));
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: windows
        ? TargetPlatformVariant.only(TargetPlatform.windows)
        : const DefaultTestVariant(),
  );
}

Future<void> _runWithWidgetMicrotasks(
  WidgetTester tester,
  Future<void> Function() action,
) async {
  late Future<void> operation;
  await tester.runAsync(() async {
    operation = action();
  });
  var settled = false;
  Object? failure;
  unawaited(
    operation.then(
      (_) => settled = true,
      onError: (Object error) {
        failure = error;
        settled = true;
      },
    ),
  );
  // Native/filesystem futures use real I/O; SDK persistence queues also carry
  // widget-zone continuations. Advance both without blocking the widget zone
  // inside an awaited runAsync action.
  for (var i = 0; i < 1000 && !settled; i++) {
    await tester.pump(const Duration(milliseconds: 5));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  expect(settled, isTrue, reason: 'the mixed I/O/widget operation must settle');
  if (failure != null) throw failure!;
}

void registerWindowsLogoutTest({bool failAtLogout = false}) {
  testWidgets(
    failAtLogout
        ? 'failed Windows logout keeps the profile private until native deletion succeeds'
        : 'logout during Windows startup clears the shared store before next login',
    (tester) async {
      final platform = _LifecyclePlatform();
      InAppWebViewPlatform.instance = platform;
      final proxy = network.ProxyController();
      final manager = WebViewProxyManager(proxy);
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('daviewer-logout-'),
      ))!;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (_) async => null,
      );
      final history = Zone.root.run(
        () => LoginHistoryStore(directory: () async => directory),
      );
      final container = ProviderContainer(
        overrides: [
          loginHistoryStoreProvider.overrideWithValue(history),
          runtimeProvider.overrideWithValue(
            AppRuntime(
              clientId: 'synthetic-client',
              oauth: null,
              transport: null,
              transfers: _sharedTransfers,
              webViewProxyManager: manager,
            ),
          ),
          webSessionControllerProvider.overrideWith(
            (ref) => WebSessionController(
              ref,
              store: WebSessionStore(directoryFactory: () async => directory),
            ),
          ),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await _runWithWidgetMicrotasks(tester, history.flush);
        await manager.dispose();
        proxy.dispose();
        await directory.delete(recursive: true);
      });
      final startupDeletion = Completer<bool>();
      WebViewEnvironment? publishedBeforeDeletion;
      if (failAtLogout) {
        platform.environment.failFirst = true;
      } else {
        platform.environment.clearResult = startupDeletion;
        unawaited(
          manager.prepare().then((environment) {
            if (!startupDeletion.isCompleted) {
              publishedBeforeDeletion = environment;
            }
          }),
        );
      }
      final controller = container.read(webSessionControllerProvider.notifier);
      late final Future<void> logout;
      await tester.runAsync(() async {
        logout = controller.clear();
      });
      await tester.pump();
      expect(platform.environment.clears, 0);
      platform.environment.ready.complete();
      if (!failAtLogout) {
        await tester.pump();
        expect(publishedBeforeDeletion, isNull);
        expect(manager.cookieManager, isNull);
        startupDeletion.complete(true);
      }
      await _runWithWidgetMicrotasks(tester, () => logout);
      expect(platform.environment.attempts, 1);
      if (!failAtLogout) {
        expect(platform.environment.clears, 1);
        return;
      }
      expect(platform.environment.clears, 0);
      expect(manager.state, WebViewProxyState.failed);
      expect(manager.environment, isNull);
      expect(manager.cookieManager, isNull);

      // WebView2 can start again, but the explicit logout still owns a
      // deletion. Neither callers nor the cookie reader may see this profile.
      final deletion = platform.environment.clearResult = Completer<bool>();
      final pending = manager.prepare();
      await tester.pump();
      expect(platform.environment.attempts, 2);
      expect(platform.environment.clears, 1);
      expect(manager.environment, isNull);
      expect(manager.cookieManager, isNull);
      deletion.complete(false);
      expect(await pending, isNull);
      expect(manager.state, WebViewProxyState.failed);
      expect(manager.environment, isNull);
      expect(manager.cookieManager, isNull);

      platform.environment.clearResult = null;
      final recovered = await manager.prepare();
      expect(recovered?.platform, same(platform.environment));
      expect(
        manager.cookieManager?.platform.params.webViewEnvironment,
        same(platform.environment),
      );
      expect(platform.environment.clears, 2);
      expect(await manager.prepare(), same(recovered));
      expect(platform.environment.clears, 2);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}

void main() {
  registerLogoutLoginTest('none');
  testWidgets(
    'rebuild and challenge banner never recreate or reload the WebView',
    (tester) async {
      final platform = _LifecyclePlatform();
      InAppWebViewPlatform.instance = platform;
      final rebuild = ValueNotifier<int>(0);
      addTearDown(rebuild.dispose);
      final runtime = AppRuntime(
        clientId: '',
        oauth: null,
        transport: null,
        transfers: _sharedTransfers,
        webViewOAuthBridge: WebViewOAuthBridge(),
      );

      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: <Override>[runtimeProvider.overrideWithValue(runtime)],
          child: ValueListenableBuilder<int>(
            valueListenable: rebuild,
            builder: (context, value, child) =>
                MaterialApp(home: WebLoginScreen()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(platform.controllerCreateCalls, 1);
      await platform.triggerLoadStop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.textContaining('Max challenge attempts exceeded'),
        findsOneWidget,
      );

      rebuild.value += 1;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(platform.controllerCreateCalls, 1);
      expect(platform.reloadCalls, 0);
    },
  );
}
