import 'dart:async';

import 'package:dakit_api/dakit_api.dart';
import 'package:dakit_core/dakit_core.dart';
import 'package:daviewer/core/auth/webview_oauth_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

final class _InitialLink implements InitialCallbackUriSource {
  Uri? link;

  @override
  Future<Uri?> initialUri() async => link;

  @override
  Stream<Uri> get uris => const Stream.empty();
}

final class _PendingStore implements PendingAuthorizationStore {
  PendingAuthorization? pending;
  int reads = 0;

  @override
  Future<PendingAuthorization?> read() async {
    reads++;
    return pending;
  }

  @override
  Future<void> write(PendingAuthorization value) async => pending = value;

  @override
  Future<void> clear() async => pending = null;
}

void main() {
  test('an absent login screen cancels the launch', () async {
    final bridge = WebViewOAuthBridge();
    addTearDown(bridge.dispose);
    final config = OAuthConfig(
      clientId: 'test',
      redirectUri: Uri.parse('dakit://oauth/callback'),
    );
    final uri = PkceFlow().start(config).authorizationUri;
    await expectLater(
      bridge.launch(uri),
      throwsA(
        isA<DAKitException>().having(
          (e) => e.kind,
          'kind',
          DAKitFailureKind.cancelled,
        ),
      ),
    );
    expect(bridge.ownsPendingAuthorization(uri), isFalse);
  });

  test(
    'only the current embedded launch can complete and return home once',
    () async {
      final bridge = WebViewOAuthBridge();
      addTearDown(bridge.dispose);
      final launches = <Uri>[];
      final callbacks = <Uri>[];
      final homes = <Uri>[];
      addTearDown(bridge.launchRequests.listen(launches.add).cancel);
      addTearDown(bridge.callbacks.uris.listen(callbacks.add).cancel);
      addTearDown(bridge.returnHomeRequests.listen(homes.add).cancel);
      final config = OAuthConfig(
        clientId: 'test',
        redirectUri: Uri.parse('dakit://oauth/callback'),
      );
      final first = PkceFlow().start(config).authorizationUri;
      final next = PkceFlow().start(config).authorizationUri;
      expect(bridge.ownsPendingAuthorization(null), isFalse);
      await bridge.launch(first);
      expect(bridge.ownsPendingAuthorization(first), isTrue);
      expect(
        bridge.ownsPendingAuthorization(Uri.parse(first.toString())),
        isFalse,
      );
      await bridge.launch(next);
      expect(bridge.ownsPendingAuthorization(first), isFalse);
      expect(bridge.abandon(first), isFalse);
      Uri callback(Uri uri) => config.redirectUri.replace(
        queryParameters: {
          'state': uri.queryParameters['state']!,
          'code': 'synthetic',
        },
      );
      expect(bridge.addCallback(callback(first), authorize: next), isFalse);
      final ambiguous = config.redirectUri.replace(
        queryParameters: {
          'state': [
            first.queryParameters['state']!,
            next.queryParameters['state']!,
          ],
          'code': 'synthetic',
        },
      );
      expect(bridge.addCallback(ambiguous, authorize: next), isFalse);
      expect(bridge.ownsPendingAuthorization(next), isTrue);
      expect(bridge.addCallback(callback(next), authorize: next), isTrue);
      expect(bridge.addCallback(callback(next), authorize: next), isFalse);
      expect(bridge.ownsPendingAuthorization(next), isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(launches, [first, next]);
      expect(callbacks, [callback(next)]);
      expect(homes, [next]);
      await bridge.launch(next);
      bridge.abandon(next);
      expect(bridge.ownsPendingAuthorization(next), isFalse);
      expect(bridge.addCallback(callback(next), authorize: next), isFalse);
    },
  );

  test(
    'cold-start redirect must own the persisted authorization state',
    () async {
      final bridge = WebViewOAuthBridge();
      addTearDown(bridge.dispose);
      final native = _InitialLink();
      final store = _PendingStore();
      final source = bridge.callbacksWithNative(
        native: native,
        pendingStore: store,
      );
      expect(await source.initialUri(), isNull);
      expect(store.reads, 0);
      final pending = PendingAuthorization(
        authorizationUri: Uri.https('www.deviantart.com', '/oauth2/authorize'),
        state: 'current',
        codeVerifier: 'synthetic-verifier',
        createdAt: DateTime.now(),
      );
      await store.write(pending);
      native.link = Uri.parse(
        'dakit://oauth/callback?state=old&code=synthetic-code',
      );
      expect(await source.initialUri(), isNull);
      native.link = native.link!.replace(
        queryParameters: {
          'state': ['old', pending.state],
          'code': 'synthetic-code',
        },
      );
      expect(await source.initialUri(), isNull);
      native.link = native.link!.replace(
        queryParameters: {'state': pending.state, 'code': 'synthetic-code'},
      );
      expect(await source.initialUri(), native.link);
    },
  );

  test(
    'abandoned and superseded launch owners cannot deliver a callback',
    () async {
      Uri authorize(String state) => Uri.https(
        'www.deviantart.com',
        '/oauth2/authorize',
        {'state': state},
      );
      Uri callback(String state) => Uri(
        scheme: 'dakit',
        host: 'oauth',
        path: '/callback',
        queryParameters: {'state': state, 'code': 'synthetic-code'},
      );
      final bridge = WebViewOAuthBridge();
      addTearDown(bridge.dispose);
      final launches = bridge.launchRequests.listen((_) {});
      addTearDown(launches.cancel);
      final accepted = <Uri>[];
      final callbacks = bridge.callbacks.uris.listen(accepted.add);
      addTearDown(callbacks.cancel);

      final abandoned = authorize('first');
      await bridge.launch(abandoned);
      expect(bridge.abandon(abandoned), isTrue);
      expect(
        bridge.addCallback(callback('first'), authorize: abandoned),
        isFalse,
      );

      final current = authorize('second');
      await bridge.launch(current);
      expect(bridge.abandon(abandoned), isFalse);
      expect(
        bridge.addCallback(callback('second'), authorize: abandoned),
        isFalse,
      );
      expect(
        bridge.addCallback(callback('first'), authorize: current),
        isFalse,
      );
      expect(
        bridge.addCallback(callback('second'), authorize: current),
        isTrue,
      );
      expect(
        bridge.addCallback(callback('second'), authorize: current),
        isFalse,
      );
      await Future<void>.delayed(Duration.zero);
      expect(accepted, [callback('second')]);
    },
  );
}
