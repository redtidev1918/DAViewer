import 'dart:async';

import 'package:dakit_api/dakit_api.dart';
import 'package:dakit_core/dakit_core.dart';
import 'package:daviewer/core/auth/webview_oauth_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Browser implements ExternalUriLauncher {
  final requests = <Uri>[];
  Completer<void>? wait;
  bool fail = false;

  @override
  Future<void> launch(Uri uri) async {
    requests.add(uri);
    if (fail) throw StateError('synthetic launcher error');
    await wait?.future;
  }
}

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
  test(
    'browser continuation keeps one PKCE owner across retries and replacement',
    () async {
      final browser = _Browser();
      final bridge = WebViewOAuthBridge(fallback: browser);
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
      expect(bridge.canContinueInBrowser(null), isFalse);
      await bridge.launch(first);
      expect(bridge.canContinueInBrowser(first), isTrue);
      expect(
        await bridge.continueInBrowser(Uri.parse(first.toString())),
        isFalse,
      );
      browser.fail = true;
      expect(await bridge.continueInBrowser(first), isFalse);
      expect(bridge.canContinueInBrowser(first), isTrue);
      browser.fail = false;
      final gate = browser.wait = Completer<void>();
      final opening = bridge.continueInBrowser(first);
      expect(await bridge.continueInBrowser(first), isFalse);
      await bridge.launch(next);
      expect(await bridge.continueInBrowser(first), isFalse);
      final nextGate = browser.wait = Completer<void>();
      final nextOpening = bridge.continueInBrowser(next);
      gate.complete();
      expect(await opening, isFalse);
      expect(bridge.canContinueInBrowser(next), isFalse);
      nextGate.complete();
      expect(await nextOpening, isTrue);
      expect(browser.requests, [first, first, next]);
      expect(browser.requests.last, same(next));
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
      expect(bridge.canContinueInBrowser(next), isTrue);
      expect(bridge.addCallback(callback(next), authorize: next), isTrue);
      expect(await bridge.continueInBrowser(next), isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(launches, [first, next]);
      expect(callbacks, [callback(next)]);
      expect(homes, [next]);
      await bridge.launch(next);
      bridge.abandon(next);
      expect(await bridge.continueInBrowser(next), isFalse);
      expect(browser.requests, hasLength(3));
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
