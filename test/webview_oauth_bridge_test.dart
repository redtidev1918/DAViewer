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
