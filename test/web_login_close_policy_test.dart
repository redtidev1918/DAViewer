import 'package:daviewer/features/web_login/web_login_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('shouldCloseWebLoginAfterWebSession', () {
    test('accepts the same OAuth and persisted Web account', () {
      expect(
        shouldCloseWebLoginAfterWebSession(
          oauthUsername: 'Artist',
          pageUsername: 'artist',
          reportedUsername: 'artist',
        ),
        isTrue,
      );
    });

    test('rejects a different OAuth account', () {
      expect(
        shouldCloseWebLoginAfterWebSession(
          oauthUsername: 'different-artist',
          pageUsername: 'artist',
          reportedUsername: 'artist',
        ),
        isFalse,
      );
    });

    test('waits for OAuth when only the web Cookie was confirmed', () {
      expect(
        shouldCloseWebLoginAfterWebSession(
          oauthUsername: null,
          pageUsername: 'artist',
          reportedUsername: 'artist',
        ),
        isFalse,
      );
    });

    test('rejects a page without a persisted identity', () {
      expect(
        shouldCloseWebLoginAfterWebSession(
          oauthUsername: 'artist',
          pageUsername: 'artist',
          reportedUsername: '',
        ),
        isFalse,
      );
    });
  });
}
