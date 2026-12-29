import 'package:dakit_flutter/dakit_flutter.dart';
import 'package:daviewer/app/router.dart';
import 'package:daviewer/core/auth/login_observation.dart';
import 'package:daviewer/core/auth/web_session_status.dart';
import 'package:daviewer/core/l10n/app_strings.dart';
import 'package:daviewer/shared/widgets/app_notice_host.dart';
import 'package:daviewer/features/artwork/artwork_detail_providers.dart';
import 'package:daviewer/features/artwork/artwork_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

List<Override> _detailOverrides({String? descriptionHtml}) {
  const user = UserProfile(id: 'user', username: 'artist');
  return <Override>[
    artworkDetailProvider.overrideWith((ref, id) async {
      return Artwork(
        id: id,
        title: 'Artwork $id',
        author: user,
        pageUri: Uri.parse('https://www.deviantart.com/artist/art/work-$id'),
        media: const <MediaAsset>[],
      );
    }),
    originalFileProvider.overrideWith((ref, id) async {
      return OriginalFileResolution(
        asset: MediaAsset(
          id: '$id:missing',
          kind: MediaKind.unknown,
          role: MediaRole.original,
          availability: MediaAvailability.missing,
        ),
      );
    }),
    artworkDescriptionProvider.overrideWith((ref, id) async => null),
    artworkDescriptionHtmlProvider.overrideWith(
      (ref, id) async => id == 'a' ? descriptionHtml : null,
    ),
    journalHtmlProvider.overrideWith((ref, id) async => null),
    additionalMediaProvider.overrideWith(
      (ref, id) async => const <MediaAsset>[],
    ),
    artworkTagsProvider.overrideWith((ref, id) async => const <String>[]),
    favouriteStatusProvider.overrideWith((ref, id) async => false),
    moreLikeThisProvider.overrideWith(
      (ref, id) async => const MoreLikeThisResult(artworks: <Artwork>[]),
    ),
  ];
}

void main() {
  test('artwork link author hints belong to an artwork and a route owner', () {
    final hints = ArtworkLinkAuthors();
    final closeFirst = hints.bind('123', 'first-artist');
    final closeOther = hints.bind('456', 'other-artist');
    final closeDuplicate = hints.bind('123', 'newer-artist');
    expect(hints.forArtwork('123'), 'newer-artist');
    expect(hints.forArtwork('456'), 'other-artist');

    closeDuplicate();
    expect(hints.forArtwork('123'), 'first-artist');
    closeFirst();
    final closeReopened = hints.bind('123', 'reopened-artist');
    closeFirst();
    expect(hints.forArtwork('123'), 'reopened-artist');
    closeReopened();
    closeOther();
    expect(hints.forArtwork('123'), isNull);
    expect(hints.forArtwork('456'), isNull);
  });

  testWidgets('detail route can navigate forward repeatedly with animation', (
    tester,
  ) async {
    final session = ArtworkBrowseSession(<String>['a', 'b', 'c']);
    final router = GoRouter(
      initialLocation: '/',
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () => context.push(
                '/artwork/a',
                extra: ArtworkRouteContext(session: session),
              ),
              child: const Text('open'),
            ),
          ),
        ),
        GoRoute(path: '/artwork/:id', pageBuilder: artworkDetailPage),
        GoRoute(
          path: '/web-login',
          builder: (context, state) =>
              const Scaffold(body: Text('Restore session')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: _detailOverrides(),
        child: MaterialApp.router(routerConfig: router),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Artwork a'), findsWidgets);

    await tester.drag(find.byType(ArtworkSwipeRegion), const Offset(-180, 0));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(SlideTransition), findsWidgets);
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/artwork/b');
    expect(find.text('Artwork b'), findsWidgets);

    await tester.drag(find.byType(ArtworkSwipeRegion), const Offset(-180, 0));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/artwork/c');
    expect(find.text('Artwork c'), findsWidgets);

    // Details live outside AppShell, but confirmed expired cookies must still
    // expose the same recovery action on the page where content is affected.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AppNoticeHost)),
    );
    // P3: only an account with prior-login evidence may be told the session
    // expired; a bare `anonymous` verdict has nothing to invalidate.
    container.read(loginObservationProvider(LoginChannel.web).notifier)
      ..begin('artist')
      ..finish(LoginCheckResult.authenticated);
    container.read(webSessionStatusProvider.notifier).state =
        const WebSessionStatus(state: WebSessionStatusState.anonymous);
    await tester.pump();
    final s = strings(container.read(appLanguageProvider));
    expect(find.text(s.webSessionInvalidated), findsOneWidget);
    await tester.tap(find.text(s.webSessionReloginAction));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/web-login');
  });

  testWidgets(
    'description links prefer in-app navigation for supported DA URLs',
    (tester) async {
      const launcher = MethodChannel('plugins.flutter.io/url_launcher');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final browserUrls = <String>[];
      messenger.setMockMethodCallHandler(launcher, (call) async {
        if (call.method == 'launch') {
          browserUrls.add(call.arguments['url'] as String);
        }
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));

      final router = GoRouter(
        initialLocation: '/artwork/a',
        routes: <RouteBase>[
          GoRoute(path: '/artwork/:id', pageBuilder: artworkDetailPage),
          GoRoute(
            path: '/artist/:username',
            builder: (_, state) => Scaffold(
              body: Text("Artist: ${state.pathParameters['username']}"),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: _detailOverrides(
            descriptionHtml: '''
<p><a href="https://www.deviantart.com/user/art/title-123456789">Related artwork</a></p>
<p><a href="/jointline-studios/gallery">Gallery</a></p>
<p><a href="https://example.test/portfolio">External site</a></p>
<p><a href="https://www.deviantart.com/user/gallery/123">Unsupported gallery folder</a></p>
''',
          ),
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tapLink(String label) async {
        final finder = find.text(label, findRichText: true);
        await tester.ensureVisible(finder);
        final paragraph = tester.renderObject<RenderParagraph>(finder);
        final box = paragraph
            .getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: label.length),
            )
            .first;
        await tester.tapAt(paragraph.localToGlobal(box.toRect().center));
        await tester.pumpAndSettle();
      }

      await tapLink('Related artwork');
      expect(router.state.uri.path, '/artwork/123456789');
      expect(router.state.uri.queryParameters['username'], 'user');
      expect(browserUrls, isEmpty);
      router.pop();
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/artwork/a');

      await tapLink('Gallery');
      expect(find.text('Artist: jointline-studios'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();

      await tapLink('External site');
      await tapLink('Unsupported gallery folder');
      expect(browserUrls, [
        'https://example.test/portfolio',
        'https://www.deviantart.com/user/gallery/123',
      ]);
      expect(router.state.uri.path, '/artwork/a');
    },
  );
}
