import 'dart:convert';

import 'package:daviewer/core/auth/web_session_controller.dart';
import 'package:daviewer/core/data/web_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';

/// Minimal CookieManager stub: returns a fixed cookie list (or throws to
/// simulate the manager being unavailable early in startup).
class _FakeCookieManager extends Fake implements CookieManager {
  _FakeCookieManager(this._cookies);

  final List<Cookie>? _cookies;

  @override
  Future<List<Cookie>> getCookies({
    required WebUri url,
    InAppWebViewController? webViewController,
    @Deprecated('Use webViewController instead')
    InAppWebViewController? iosBelow11WebViewController,
  }) async {
    final cookies = _cookies;
    if (cookies == null) throw StateError('unavailable');
    return cookies;
  }
}

/// A DeviantArt `userinfo` cookie value carrying [username].
String _userInfo(String username) => Uri.encodeComponent(
  'irrelevant;${jsonEncode(<String, String>{'username': username})}',
);

void main() {
  test(
    'restore repairs missing auth cookies while preserving rotated values',
    () {
      final now = DateTime(2026, 10, 11);
      final missing = missingSavedWebCookies(
        saved: [
          const PersistedWebCookie(name: 'userinfo', value: 'artist'),
          const PersistedWebCookie(name: 'auth', value: 'saved'),
          const PersistedWebCookie(name: 'csrf', value: 'old'),
          PersistedWebCookie(name: 'expired', value: 'dead', expiresDate: now),
        ],
        current: const [
          PersistedWebCookie(name: 'userinfo', value: 'artist'),
          PersistedWebCookie(name: 'csrf', value: 'rotated'),
        ],
        now: now,
      );
      expect(missing.map((cookie) => cookie.name), ['auth']);
    },
  );
  group('WebSession.cookies', () {
    // Offline WebView2 159.0.4402.55, 2026-12-19. Network.getCookies
    // returned 1797760068 for the 24h sample and -1 for the session cookie.
    // flutter_inappwebview_windows 0.6.0 passes both through unmodified.
    testWidgets('Windows CDP expiry uses seconds and a session sentinel', (
      tester,
    ) async {
      final persistent = PersistedWebCookie.fromBrowserCookie(
        Cookie(
          name: 'sample',
          value: 'x',
          expiresDate: 1797760068,
          isSessionOnly: false,
        ),
      );
      expect(persistent.expiresDate?.millisecondsSinceEpoch, 1797760068000);
      final session = PersistedWebCookie.fromBrowserCookie(
        Cookie(
          name: 'session',
          value: 'x',
          expiresDate: -1,
          isSessionOnly: true,
        ),
      );
      expect(session.expiresDate, isNull);
      expect(session.isSessionOnly, isTrue);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets(
      'Windows local snapshot written before the seconds fix recovers the original instant',
      (tester) async {
        final raw = [
          for (final t in [1797760068, -1, 1797760068000])
            PersistedWebCookie(
              name: 'sample',
              value: 'x',
              domain: '.deviantart.com',
              expiresDate: DateTime.fromMillisecondsSinceEpoch(t),
              isSessionOnly: t == -1,
            ).toJson(),
        ];
        expect(
          parsePersistedCookies(raw).first.expiresDate?.millisecondsSinceEpoch,
          1797760068,
        );
        final restored = parsePersistedCookies(raw, localWindowsSnapshot: true);
        expect(
          restored.first.expiresDate?.millisecondsSinceEpoch,
          1797760068000,
        );
        expect(restored[1].expiresDate, isNull);
        expect(
          restored.last.expiresDate?.millisecondsSinceEpoch,
          1797760068000,
        );
        expect(
          missingSavedWebCookies(
            saved: restored,
            current: const [],
            now: DateTime.fromMillisecondsSinceEpoch(1797760068001),
          ),
          [restored[1]],
        );
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

    test('returns the deviantart cookies with their metadata', () async {
      final expires = DateTime.fromMillisecondsSinceEpoch(2000000000000);
      final session = WebSession(
        () => _FakeCookieManager(<Cookie>[
          Cookie(
            name: 'userinfo',
            value: 'abc',
            domain: '.deviantart.com',
            path: '/',
            expiresDate: 2000000000000,
            isSecure: true,
            isHttpOnly: true,
          ),
          Cookie(name: 'csrf', value: 'tok'),
        ]),
      );

      final cookies = await session.cookies();
      expect(cookies, hasLength(2));
      final userinfo = cookies.firstWhere(
        (cookie) => cookie.name == 'userinfo',
      );
      expect(userinfo.value, 'abc');
      expect(userinfo.domain, '.deviantart.com');
      expect(userinfo.path, '/');
      expect(userinfo.expiresDate, expires);
      expect(userinfo.isSecure, isTrue);
      expect(userinfo.isHttpOnly, isTrue);
    });

    test('serializes into a Cookie header value', () async {
      final session = WebSession(
        () => _FakeCookieManager(<Cookie>[
          Cookie(name: 'a', value: '1'),
          Cookie(name: 'b', value: '2'),
        ]),
      );

      expect(await session.cookieHeader(), 'a=1; b=2');
    });

    test('different names are stable without changing same-name precedence', () {
      // 2026-12-19, Windows REG-031. flutter_inappwebview_windows 0.6.0
      // forwards Network.getCookies in the order returned by Chromium.
      // CookieRetrieverNetworkService iterates an absl::flat_hash_map.
      // https://github.com/chromium/chromium/blob/main/content/browser/devtools/protocol/network_handler.cc#L370-L392
      // https://abseil.io/docs/cpp/guides/container#iteration-order-instability
      const host = PersistedWebCookie(
        name: 'auth',
        value: 'z=host',
        domain: 'www.deviantart.com',
      );
      const parent = PersistedWebCookie(
        name: 'auth',
        value: 'a=parent',
        domain: '.deviantart.com',
      );
      const csrf = PersistedWebCookie(name: 'csrf', value: 'token');
      const user = PersistedWebCookie(name: 'userinfo', value: 'artist');
      const expected =
          'auth=z=host; auth=a=parent; csrf=token; userinfo=artist';
      expect(
        WebSession.cookieHeaderFrom(const [user, host, csrf, parent]),
        expected,
      );
      expect(
        WebSession.cookieHeaderFrom(const [host, parent, user, csrf]),
        expected,
      );
      expect(
        WebSession.cookieHeaderFrom(const [parent, csrf, host, user]),
        'auth=a=parent; auth=z=host; csrf=token; userinfo=artist',
      );
    });

    test('returns empty list/header when the cookie manager throws', () async {
      final session = WebSession(() => _FakeCookieManager(null));

      expect(await session.cookies(), isEmpty);
      expect(await session.cookieHeader(), '');
    });
  });

  group('PersistedWebCookie round trip', () {
    test('keeps duplicate names from different domains/paths distinct', () {
      final cookie = PersistedWebCookie(
        name: 'auth',
        value: 'www-value',
        domain: '.www.deviantart.com',
        path: '/',
        expiresDate: DateTime.utc(2030, 1, 1),
        isSecure: true,
        isHttpOnly: true,
      );
      final restored = parsePersistedCookies(<Object?>[cookie.toJson()]);
      expect(restored, hasLength(1));
      expect(restored.single.name, 'auth');
      expect(restored.single.value, 'www-value');
      expect(restored.single.domain, '.www.deviantart.com');
      expect(restored.single.path, '/');
      expect(restored.single.expiresDate, DateTime.utc(2030, 1, 1));
      expect(restored.single.isSecure, isTrue);
      expect(restored.single.isHttpOnly, isTrue);
    });

    test('migrates a legacy name-value map snapshot', () {
      final migrated = parsePersistedCookies(<String, String>{
        'userinfo': 'abc',
        'csrf': 'tok',
      });
      expect(migrated, hasLength(2));
      expect(
        migrated.firstWhere((cookie) => cookie.name == 'userinfo').value,
        'abc',
      );
      expect(
        migrated.firstWhere((cookie) => cookie.name == 'csrf').domain,
        null,
      );
    });
  });

  group('WebSession.usernameFromUserInfo', () {
    test('reads the username from a real-looking userinfo cookie', () {
      expect(
        WebSession.usernameFromUserInfo(_userInfo('CoolArtist')),
        'CoolArtist',
      );
    });

    test('returns empty for anonymous, malformed, or missing values', () {
      expect(WebSession.usernameFromUserInfo(null), '');
      expect(WebSession.usernameFromUserInfo(''), '');
      expect(WebSession.usernameFromUserInfo('not-a-cookie'), '');
      expect(WebSession.usernameFromUserInfo('a=1; b=2'), '');
    });
  });

  group('formatCookieExport / parseImportedCookies', () {
    test('exported JSON round-trips back to the same cookie map', () {
      final cookies = <String, String>{
        'userinfo': _userInfo('Artist'),
        'csrf': 'tok',
      };

      final exported = formatCookieExport(cookies);
      expect(exported.contains('userinfo'), isTrue);
      expect(parseImportedCookies(exported), cookies);
    });

    test('parses a Cookie header form', () {
      expect(parseImportedCookies('a=1; b=two; x'), <String, String>{
        'a': '1',
        'b': 'two',
      });
    });

    test('parses a browser-extension JSON array, skipping other domains', () {
      final text = jsonEncode(<Map<String, String>>[
        <String, String>{
          'domain': '.deviantart.com',
          'name': 'userinfo',
          'value': 'v1',
        },
        <String, String>{
          'domain': '.example.com',
          'name': 'tracker',
          'value': 'x',
        },
        <String, String>{'name': 'csrf', 'value': 'tok'},
      ]);

      expect(parseImportedCookies(text), <String, String>{
        'userinfo': 'v1',
        'csrf': 'tok',
      });
    });

    test('returns null for empty or unrecognizable input', () {
      expect(parseImportedCookies(''), isNull);
      expect(parseImportedCookies('   '), isNull);
      expect(parseImportedCookies('garbage without equals'), isNull);
      expect(parseImportedCookies('{"unexpected": 123}'), <String, String>{});
      expect(parseImportedCookies('[]'), isNull);
    });
  });

  group('shouldRestoreSavedWebSession', () {
    test('restores for a signed-in OAuth account that matches', () {
      expect(
        shouldRestoreSavedWebSession(
          oauthSignedIn: true,
          oauthUsername: 'Artist',
          savedUsername: 'artist',
        ),
        isTrue,
      );
    });

    test('restores a preserved session while the account is unknown', () {
      expect(
        shouldRestoreSavedWebSession(
          oauthSignedIn: true,
          oauthUsername: null,
          savedUsername: 'Artist',
        ),
        isTrue,
      );
    });

    test('never restores for a signed-out user or a different account', () {
      expect(
        shouldRestoreSavedWebSession(
          oauthSignedIn: false,
          oauthUsername: null,
          savedUsername: 'Artist',
        ),
        isFalse,
      );
      expect(
        shouldRestoreSavedWebSession(
          oauthSignedIn: true,
          oauthUsername: 'other',
          savedUsername: 'Artist',
        ),
        isFalse,
      );
    });
  });

  group('shouldPreserveSignedInSessionOnAnonymousProbe', () {
    test(
      'keeps a signed-in session when a hidden probe sees an anonymous page',
      () {
        expect(
          shouldPreserveSignedInSessionOnAnonymousProbe(
            currentlySignedIn: true,
            probeUsername: '',
          ),
          isTrue,
        );
      },
    );

    test('still records an anonymous probe when no session is signed in', () {
      expect(
        shouldPreserveSignedInSessionOnAnonymousProbe(
          currentlySignedIn: false,
          probeUsername: '',
        ),
        isFalse,
      );
    });

    test('never overrides a signed-in probe result', () {
      expect(
        shouldPreserveSignedInSessionOnAnonymousProbe(
          currentlySignedIn: true,
          probeUsername: 'Artist',
        ),
        isFalse,
      );
      expect(
        shouldPreserveSignedInSessionOnAnonymousProbe(
          currentlySignedIn: false,
          probeUsername: 'Artist',
        ),
        isFalse,
      );
    });
  });

  group('isValidCookieSnapshot', () {
    test('requires userinfo for the claimed account', () {
      final valid = <String, String>{'userinfo': _userInfo('Artist')};
      expect(
        isValidCookieSnapshot(
          cookies: parsePersistedCookies(valid),
          username: 'artist',
        ),
        isTrue,
      );
      expect(
        isValidCookieSnapshot(
          cookies: parsePersistedCookies(<String, String>{
            'userinfo': _userInfo('Other'),
          }),
          username: 'artist',
        ),
        isFalse,
      );
      expect(
        isValidCookieSnapshot(
          cookies: parsePersistedCookies(<String, String>{'csrf': 'token'}),
          username: 'artist',
        ),
        isFalse,
      );
      expect(
        isValidCookieSnapshot(
          cookies: parsePersistedCookies(valid),
          username: '',
        ),
        isFalse,
      );
    });
  });

  group('isUnchangedSessionReimport', () {
    test('an app-exported session is an unchanged re-import', () {
      final cookies = <String, String>{
        'userinfo': _userInfo('Artist'),
        'csrf': 'tok',
      };
      expect(
        isUnchangedSessionReimport(
          previous: parsePersistedCookies(cookies),
          imported: cookies,
        ),
        isTrue,
      );
    });

    test('different userinfo or no previous userinfo is not unchanged', () {
      expect(
        isUnchangedSessionReimport(
          previous: parsePersistedCookies(<String, String>{
            'userinfo': _userInfo('A'),
          }),
          imported: <String, String>{'userinfo': _userInfo('B')},
        ),
        isFalse,
      );
      expect(
        isUnchangedSessionReimport(
          previous: parsePersistedCookies(<String, String>{'csrf': 'tok'}),
          imported: <String, String>{'userinfo': _userInfo('A'), 'csrf': 'x'},
        ),
        isFalse,
      );
      expect(
        isUnchangedSessionReimport(
          previous: parsePersistedCookies(<String, String>{'userinfo': ''}),
          imported: <String, String>{'userinfo': _userInfo('A')},
        ),
        isFalse,
      );
    });
  });

  group('export -> import round trip', () {
    test('an app-exported session passes the import identity gate', () {
      // Export the app's own session, parse it back, and check the identity
      // gate used by importCookies accepts it for the same account.
      final cookies = <String, String>{
        'userinfo': _userInfo('Artist'),
        'csrf': 'tok',
      };
      final imported = parseImportedCookies(formatCookieExport(cookies));
      expect(imported, isNotNull);
      final importedUsername = WebSession.usernameFromUserInfo(
        imported!['userinfo'],
      );
      expect(importedUsername, 'Artist');
      expect(
        evaluateCookieImportIdentity(
          importedUsername: importedUsername,
          oauthUsername: 'artist',
          currentWebUsername: 'ARTIST',
        ),
        isNull,
      );
    });
  });

  group('evaluateCookieImportIdentity', () {
    test('allows import when no identity exists yet', () {
      expect(
        evaluateCookieImportIdentity(
          importedUsername: 'artist',
          oauthUsername: null,
          currentWebUsername: '',
        ),
        isNull,
      );
    });

    test('allows import when every existing identity matches', () {
      expect(
        evaluateCookieImportIdentity(
          importedUsername: 'Artist',
          oauthUsername: 'artist',
          currentWebUsername: 'ARTIST',
        ),
        isNull,
      );
    });

    test('rejects cookies without a signed-in userinfo session', () {
      expect(
        evaluateCookieImportIdentity(
          importedUsername: '',
          oauthUsername: null,
          currentWebUsername: '',
        ),
        CookieImportOutcome.anonymous,
      );
    });

    test('rejects import that conflicts with the OAuth account', () {
      expect(
        evaluateCookieImportIdentity(
          importedUsername: 'other',
          oauthUsername: 'artist',
          currentWebUsername: '',
        ),
        CookieImportOutcome.accountConflict,
      );
    });

    test('rejects import that conflicts with the live web session', () {
      expect(
        evaluateCookieImportIdentity(
          importedUsername: 'other',
          oauthUsername: null,
          currentWebUsername: 'artist',
        ),
        CookieImportOutcome.accountConflict,
      );
    });
  });
}
