import 'dart:io';

import 'package:dakit_flutter/dakit_flutter.dart';
import 'package:daviewer/core/auth/auth_controller.dart';
import 'package:daviewer/core/auth/auth_state.dart';
import 'package:daviewer/core/auth/login_observation.dart';
import 'package:daviewer/core/auth/webview_oauth_bridge.dart';
import 'package:daviewer/core/diagnostics/app_logger.dart';
import 'package:daviewer/core/runtime/app_runtime.dart';
import 'package:daviewer/core/runtime/runtime_provider.dart';
import 'package:daviewer/core/settings/app_preferences.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// Synthetic OAuth fixtures based on https://deviantart.readme.io/docs/authentication
// and RFC 6749 §4.1.2.1 (checked 2026-12-19). DAKit generates each PKCE request.
final class _Tokens implements TokenStore {
  AuthTokens? value;

  @override
  Future<AuthTokens?> read() async => value;
  @override
  Future<void> write(AuthTokens tokens) async => value = tokens;
  @override
  Future<void> clear() async => value = null;
}

final class _Pending implements PendingAuthorizationStore {
  PendingAuthorization? value;

  @override
  Future<PendingAuthorization?> read() async => value;
  @override
  Future<void> write(PendingAuthorization pending) async => value = pending;
  @override
  Future<void> clear() async => value = null;
}

final class _Link implements InitialCallbackUriSource {
  const _Link(this.uri);
  final Uri? uri;

  @override
  Future<Uri?> initialUri() async => uri;
  @override
  Stream<Uri> get uris => const Stream.empty();
}

final class _Endpoint implements OAuthEndpoint {
  int exchanges = 0;

  @override
  Future<Map<String, Object?>> postForm(
    Uri endpoint,
    Map<String, String> form,
  ) async {
    exchanges++;
    expect(form['grant_type'], 'authorization_code');
    expect(form['code_verifier'], isNotEmpty);
    return {
      'access_token': 'synthetic-access',
      'refresh_token': 'synthetic-refresh',
      'token_type': 'Bearer',
      'expires_in': 3600,
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final transfers = BackgroundTransferManager(diagnostics: AppLogger.instance);
  final config = OAuthConfig(
    clientId: 'test-client',
    redirectUri: Uri.parse('dakit://oauth/callback'),
  );
  late _Tokens tokens;
  late _Pending pending;
  late _Endpoint endpoint;
  late LoginHistoryStore history;
  late List<AuthStatus> statuses;

  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('daviewer-cold-login-');
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(paths, (_) async => dir.path);
    history = LoginHistoryStore(directory: () async => dir);
    addTearDown(() async {
      await history.flush();
      messenger.setMockMethodCallHandler(paths, null);
      await dir.delete(recursive: true);
    });
    tokens = _Tokens();
    pending = _Pending();
    endpoint = _Endpoint();
    statuses = [];
  });

  Uri callback({bool denied = false, bool expired = false}) {
    final transaction = PkceFlow().start(
      config,
      now: DateTime.now().subtract(
        expired ? const Duration(minutes: 6) : Duration.zero,
      ),
    );
    pending.value = transaction;
    return config.redirectUri.replace(
      queryParameters: {
        'state': transaction.state,
        if (denied) 'error': 'access_denied' else 'code': 'synthetic-code',
      },
    );
  }

  // Recreate the SDK and controller per launch, keeping only persisted state.
  Future<AuthState> start([Uri? initial]) async {
    final bridge = WebViewOAuthBridge();
    final oauth = DAKitOAuthClient(
      config: config,
      timeout: const Duration(minutes: 5),
      pendingStore: pending,
      tokenStore: tokens,
      callbacks: bridge.callbacksWithNative(
        native: _Link(initial),
        pendingStore: pending,
      ),
      endpoint: endpoint,
      launcher: bridge,
    );
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          // Same synthetic profile as web_login_lifecycle_test.dart.
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: 200,
              data: {
                'userid': 'synthetic-user',
                'username': 'artist',
                'usericon': 'https://example.test/icon.png',
              },
            ),
          );
        },
      ),
    );
    final runtime = AppRuntime(
      clientId: config.clientId,
      oauth: oauth,
      transport: OfficialApiClient(session: oauth.session, dio: dio),
      transfers: transfers,
      webViewOAuthBridge: bridge,
    );
    final container = ProviderContainer(
      overrides: [
        runtimeProvider.overrideWithValue(runtime),
        loginHistoryStoreProvider.overrideWithValue(history),
      ],
    );
    try {
      container.listen(
        authControllerProvider,
        (_, next) => statuses.add(next.status),
      );
      final auth = container.read(authControllerProvider.notifier);
      await auth.initialize();
      await auth.accountLoad;
      return container.read<AuthState>(authControllerProvider);
    } finally {
      container.dispose();
      await bridge.dispose();
      dio.close();
    }
  }

  test('browser callback after logout survives a second cold start', () async {
    await AppPreferences.saveOAuthSessionKnown(false);
    expect((await start(callback())).account?.username, 'artist');
    expect(pending.value, isNull);
    expect((await start()).account?.username, 'artist');
    expect(endpoint.exchanges, 1);
    expect(
      await AppPreferences.loadOAuthSessionEvidence(),
      OAuthSessionEvidence.signedIn,
    );
  });

  for (final expired in [true, false]) {
    test(
      '${expired ? "expired" : "denied"} browser callback cannot create a session',
      () async {
        // A failed native delete can leave usable credentials behind. The
        // previous logout must still win when no new exchange succeeded.
        tokens.value = AuthTokens(
          accessToken: 'synthetic-old',
          tokenType: 'Bearer',
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
        );
        await AppPreferences.saveOAuthSessionKnown(false);
        final auth = await start(callback(expired: expired, denied: !expired));
        expect(statuses, isNot(contains(AuthStatus.signedIn)));
        expect(auth.status, AuthStatus.signedOut);
        expect(auth.account, isNull);
        expect(tokens.value, isNull);
        expect(endpoint.exchanges, 0);
        expect(
          await AppPreferences.loadOAuthSessionEvidence(),
          OAuthSessionEvidence.signedOut,
        );
      },
    );
  }

  test(
    'denied first login never reports a transient signed-in state',
    () async {
      final auth = await start(callback(denied: true));
      expect(auth.status, AuthStatus.signedOut);
      expect(statuses, isNot(contains(AuthStatus.signedIn)));
      expect(endpoint.exchanges, 0);
    },
  );

  test(
    'a denied callback does not discard an existing valid session',
    () async {
      expect((await start(callback())).account?.username, 'artist');
      final saved = tokens.value;
      expect((await start(callback(denied: true))).account?.username, 'artist');
      expect(tokens.value, same(saved));
      expect(endpoint.exchanges, 1);
    },
  );
}
