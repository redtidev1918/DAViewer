import 'package:dakit_core/dakit_core.dart';
import 'package:daviewer/core/auth/web_session_status.dart';
import 'package:daviewer/core/feed/artwork_feed_controller.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:daviewer/core/auth/web_session_controller.dart';
import 'package:daviewer/features/home/home_providers.dart';
import 'package:daviewer/features/home/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('personalized feed session identity', () {
    test('ignores CSRF rotation', () {
      const before = WebSessionState(
        csrf: 'old-token',
        isLoggedIn: true,
        username: 'sample',
      );
      const after = WebSessionState(
        csrf: 'new-token',
        isLoggedIn: true,
        username: 'sample',
      );

      expect(
        personalizedFeedSessionIdentity(after),
        personalizedFeedSessionIdentity(before),
      );
    });

    test('changes when the signed-in identity changes', () {
      const signedOut = WebSessionState(isLoggedIn: false);
      const signedIn = WebSessionState(
        csrf: 'token',
        isLoggedIn: true,
        username: 'sample',
      );

      expect(
        personalizedFeedSessionIdentity(signedIn),
        isNot(personalizedFeedSessionIdentity(signedOut)),
      );
    });
  });

  testWidgets('refreshes a stale feed on visibility without manual input', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 12, 31);
    var fetches = 0;
    final shellVisible = ValueNotifier(true);
    final retries = <String>[];
    final container = ProviderContainer(
      overrides: [
        webSessionReadyProvider.overrideWith((ref) => true),
        webSessionClockProvider.overrideWithValue(() => now),
        personalizedFeedProvider.overrideWith(
          (ref) => ArtworkFeedController(
            (_) async {
              fetches++;
              return const Page<Artwork>(items: [], hasMore: false);
            },
            now: () => now,
            onRequestStarted: retries.add,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(shellVisible.dispose);
    container
        .read(webSessionControllerProvider.notifier)
        .state = const WebSessionState(
      csrf: 'demo',
      isLoggedIn: true,
      username: 'artist',
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: shellVisible,
            builder: (context, visible, child) => TickerMode(
              enabled: visible,
              child: const DefaultTabController(
                length: 2,
                child: Scaffold(
                  body: TabBarView(
                    children: [PersonalizedFeed(), Text('daily')],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(fetches, 1);

    shellVisible.value = false;
    now = now.add(const Duration(minutes: 15));
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(fetches, 1, reason: 'do not re-fetch on an offstage shell branch');

    shellVisible.value = true;
    await tester.pumpAndSettle();
    expect(fetches, 2);
    expect(retries, ['initial_load', 'resume_refresh']);

    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(fetches, 2, reason: 'fresh results must not be fetched again');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('personalized feed foreground refresh', () {
    bool shouldRefresh({
      Duration backgroundDuration = const Duration(minutes: 10),
      bool routeIsCurrent = true,
      bool recommendedTabIsActive = true,
      double scrollOffset = 0,
    }) => shouldRefreshPersonalizedFeedOnResume(
      backgroundDuration: backgroundDuration,
      routeIsCurrent: routeIsCurrent,
      recommendedTabIsActive: recommendedTabIsActive,
      scrollOffset: scrollOffset,
    );

    test('refreshes a stale visible recommendation feed near the top', () {
      expect(shouldRefresh(scrollOffset: 120), isTrue);
    });

    test('keeps the list after a short app switch', () {
      expect(
        shouldRefresh(backgroundDuration: const Duration(minutes: 9)),
        isFalse,
      );
    });

    test('keeps the list while artwork detail covers the route', () {
      expect(shouldRefresh(routeIsCurrent: false), isFalse);
    });

    test('keeps the list while another home tab is visible', () {
      expect(shouldRefresh(recommendedTabIsActive: false), isFalse);
    });

    test('keeps the list when the reader is deep in the feed', () {
      expect(shouldRefresh(scrollOffset: 121), isFalse);
    });
  });
}
