import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dakit_core/dakit_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/auth/web_session_controller.dart';
import '../../core/auth/personalized_session_status.dart';
import '../../core/auth/web_session_status.dart';
import '../../core/data/da_uri.dart';
import '../../core/diagnostics/app_logger.dart';
import '../../core/l10n/app_strings.dart';
import '../../shared/widgets/artwork_feed_grid.dart';
import '../../shared/widgets/skeleton.dart';
import '../notifications/notifications_providers.dart';
import 'home_feeds.dart';
import 'home_providers.dart';
import 'recommended_degraded_banner.dart';
import 'update_banner.dart';

/// Native home: two tabs, all rendered with the native feed UI.
///
/// - 推荐: the website-personalized `rfy/deviations` feed (web Cookie + CSRF).
/// - 每日精选: the official daily deviations (OAuth).
///
/// Deviations from watched artists live in the first-class "关注动态" tab
/// (see [WatchedFeedScreen]).
final class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = strings(ref.watch(appLanguageProvider));
    final auth = ref.watch(authControllerProvider);
    final oauthSignedIn = auth.oauthSignedIn;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(s.appTitle),
          actions: <Widget>[
            if (oauthSignedIn)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      CircleAvatar(
                        radius: 12,
                        backgroundColor: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                        foregroundImage: auth.account?.avatarUri == null
                            ? null
                            : CachedNetworkImageProvider(
                                auth.account!.avatarUri.toString(),
                              ),
                        child: const Icon(Icons.person, size: 14),
                      ),
                      const SizedBox(width: 6),
                      Text(auth.account?.username ?? ''),
                    ],
                  ),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Center(
                  child: FilledButton.tonal(
                    onPressed: () => context.push('/web-login'),
                    child: Text(s.login),
                  ),
                ),
              ),
            IconButton(
              tooltip: s.openLinkTooltip,
              onPressed: () => _showOpenLinkDialog(context, s),
              icon: const Icon(Icons.link),
            ),
            _NotificationsBell(),
            IconButton(
              tooltip: s.settings,
              onPressed: () => context.push('/settings'),
              icon: const Icon(Icons.settings_outlined),
            ),
          ],
          bottom: TabBar(
            tabs: <Widget>[
              Tab(text: s.home),
              Tab(text: s.daily),
            ],
          ),
        ),
        body: Column(
          children: <Widget>[
            const UpdateBanner(),
            const Expanded(
              child: TabBarView(
                children: <Widget>[PersonalizedFeed(), DailyFeed()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showOpenLinkDialog(BuildContext context, AppStrings s) async {
  final controller = TextEditingController();
  final route = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(s.openLinkTitle),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(
          hintText: s.openLinkHint,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.cancel),
        ),
        FilledButton(
          onPressed: () {
            final link = parseDeviantArtUrl(controller.text);
            Navigator.of(context).pop(link?.route);
          },
          child: Text(s.open),
        ),
      ],
    ),
  );
  if (route != null && context.mounted) {
    unawaited(context.push(route));
  }
}

/// The website-personalized `rfy/deviations` recommendation tab. Kept public
/// so the pull-to-refresh contract can be widget-tested in isolation.
final class PersonalizedFeed extends ConsumerStatefulWidget {
  const PersonalizedFeed({super.key});

  @override
  ConsumerState<PersonalizedFeed> createState() => PersonalizedFeedState();
}

final class PersonalizedFeedState extends ConsumerState<PersonalizedFeed>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  final ScrollController _scrollController = ScrollController();
  TabController? _homeTabs;
  Timer? _freshnessTimer;
  DateTime? _lastAutomaticAttempt;
  bool _automaticCheckQueued = false;
  bool _recoveryUiLogged = false;

  Future<void> _refreshFeed() async {
    final wasEmpty = ref.read(personalizedFeedProvider).items.isEmpty;
    final status = ref.read(webSessionStatusProvider);
    if (!status.isHealthy && !status.needsLogin) {
      // An explicit retry must not stop at the automatic verification cooldown.
      await ref.read(webSessionStatusProvider.notifier).check(force: true);
    }
    if (!mounted) return;
    if (wasEmpty && ref.read(personalizedFeedProvider).items.isNotEmpty) {
      return; // Verification recovery already loaded the initial page.
    }
    if (ref.read(personalizedFeedProvider).isLoading) {
      return; // Verification recovery already owns this request.
    }
    // An explicit user gesture (retry button, pull-to-refresh) must fetch even
    // though the current generation already has its first page: it is asking
    // for fresh content, not for the recovery the idempotent refresh() represents.
    await ref.read(personalizedFeedProvider.notifier).forceRefresh();
  }

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    AppLogger.instance.info('home', 'personalized widget created');
    WidgetsBinding.instance.addObserver(this);
    _scrollController.addListener(_queueAutomaticRefresh);
    _freshnessTimer = Timer.periodic(
      _automaticRetryInterval,
      (_) => _queueAutomaticRefresh(),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tabs = DefaultTabController.maybeOf(context);
    if (!identical(tabs, _homeTabs)) {
      _homeTabs?.removeListener(_queueAutomaticRefresh);
      _homeTabs = tabs;
      tabs?.addListener(_queueAutomaticRefresh);
    }
    // Register visibility dependencies so returning to this route or shell
    // branch also gets a check, not just an OS foreground transition.
    ModalRoute.isCurrentOf(context);
    TickerMode.valuesOf(context);
    _queueAutomaticRefresh();
  }

  @override
  void dispose() {
    AppLogger.instance.info('home', 'personalized widget disposed');
    WidgetsBinding.instance.removeObserver(this);
    _freshnessTimer?.cancel();
    _homeTabs?.removeListener(_queueAutomaticRefresh);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _queueAutomaticRefresh();
  }

  void _queueAutomaticRefresh() {
    if (!mounted || _automaticCheckQueued) return;
    _automaticCheckQueued = true;
    // Dependency changes and tab notifications may run during a build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _automaticCheckQueued = false;
      if (mounted) _refreshIfStaleAndVisible();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _refreshIfStaleAndVisible() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if ((lifecycle != null && lifecycle != AppLifecycleState.resumed) ||
        !TickerMode.valuesOf(context).enabled ||
        !ref.read(webSessionReadyProvider) ||
        ref.read(webSessionStatusProvider).needsLogin ||
        ref.read(webSessionControllerProvider).isLoggedIn != true) {
      return;
    }
    // A near-top drag is still user interaction, not a refresh opportunity.
    if (_scrollController.hasClients &&
        _scrollController.position.isScrollingNotifier.value) {
      return;
    }
    final feed = ref.read(personalizedFeedProvider);
    if (feed.isLoading) return;
    final now = ref.read(webSessionClockProvider)();
    final lastAttempt = _lastAutomaticAttempt;
    if (lastAttempt != null &&
        !now.isBefore(lastAttempt) &&
        now.difference(lastAttempt) < _automaticRetryInterval) {
      return;
    }
    final lastSuccess = feed.lastSuccessfulRefreshAt;
    final mayRetry = feed.error != null || feed.lastRefreshError != null;
    if (lastSuccess == null && !mayRetry) return;
    final age = mayRetry || lastSuccess == null
        ? _personalizedFeedAutoRefreshAge
        : now.difference(lastSuccess);
    if (!shouldRefreshPersonalizedFeedOnResume(
      backgroundDuration: age,
      routeIsCurrent: ModalRoute.isCurrentOf(context) ?? true,
      recommendedTabIsActive:
          (_homeTabs?.index ?? 0) == 0 && (_homeTabs?.indexIsChanging != true),
      scrollOffset: _scrollController.hasClients ? _scrollController.offset : 0,
    )) {
      return;
    }
    _lastAutomaticAttempt = now;
    unawaited(ref.read(personalizedFeedProvider.notifier).refreshSilently());
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // required by AutomaticKeepAliveClientMixin
    final s = strings(ref.watch(appLanguageProvider));
    if (!ref.watch(webSessionReadyProvider)) {
      return const SkeletonGrid();
    }
    // An authoritative anonymous verdict (real browser probe confirmed the
    // web Cookie is gone) must never be papered over by whatever generic
    // content an anonymous rfy request happens to return. The user chose the
    // recommendations tab: show the recovery state, not a different feed.
    final webSessionDead = ref.watch(
      webSessionStatusProvider.select((status) => status.needsLogin),
    );
    final recommendationDegraded = ref.watch(
      personalizedSessionStatusProvider.select(
        (status) => status.needsRecovery,
      ),
    );
    if (webSessionDead) {
      if (!_recoveryUiLogged) {
        _recoveryUiLogged = true;
        AppLogger.instance.warning(
          'home',
          'recovery UI shown status=needs-login '
              'claimed=${ref.read(webSessionControllerProvider).username}',
        );
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(s.recommendedSignInHint, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => context.push('/web-login'),
                child: Text(s.login),
              ),
            ],
          ),
        ),
      );
    }
    _recoveryUiLogged = false;
    final feed = ref.watch(personalizedFeedProvider);
    final needsWebLogin =
        feed.error is DAKitException &&
        (feed.error! as DAKitException).code == 'web.session.unavailable';
    final sessionUnverified =
        feed.error is DAKitException &&
        (feed.error! as DAKitException).code == 'rfy.session.unverified';

    // Recommendation capability is separate from website identity: while the
    // web session is healthy, a suspected-generic fallback batch is still
    // displayed (never cached as personalized), clearly labeled by the
    // banner below with a retry — it must not present itself as a login
    // problem (P0-B, REG-022).
    Widget content = ArtworkFeedGrid(
      scrollController: _scrollController,
      feed: feed,
      emptyMessage: s.noRecommendations,
      errorMessage: needsWebLogin
          ? s.recommendedSignInHint
          : sessionUnverified
          ? s.recommendedSessionUnverified
          : s.recommendedFeedLoadFailure,
      // Fresh confirmations reuse the lease; expiry first runs the shared
      // verification chain. A 200 feed response never confirms identity.
      onRefresh: _refreshFeed,
      onLoadMore: () => ref.read(personalizedFeedProvider.notifier).loadMore(),
      onRetryLoadMore: () =>
          ref.read(personalizedFeedProvider.notifier).retryLoadMore(),
      errorActionLabel: needsWebLogin ? s.login : null,
      errorOnAction: needsWebLogin ? () => context.push('/web-login') : null,
    );
    if (recommendationDegraded) {
      content = Column(
        children: <Widget>[
          RecommendedDegradedBanner(onRetry: _refreshFeed),
          Expanded(child: content),
        ],
      );
    }
    return content;
  }
}

const _personalizedFeedAutoRefreshAge = Duration(minutes: 10);
const _automaticRetryInterval = Duration(minutes: 1);
const _personalizedFeedTopThreshold = 120.0;

/// Automatic refresh is intentionally conservative: keep the current list
/// while another route or tab is visible, while the data is fresh, or when the
/// reader has scrolled far enough that replacing the feed would be disruptive.
bool shouldRefreshPersonalizedFeedOnResume({
  required Duration backgroundDuration,
  required bool routeIsCurrent,
  required bool recommendedTabIsActive,
  required double scrollOffset,
}) {
  return backgroundDuration >= _personalizedFeedAutoRefreshAge &&
      routeIsCurrent &&
      recommendedTabIsActive &&
      scrollOffset <= _personalizedFeedTopThreshold;
}

/// The notification entry point: a bell that opens the message center and
/// shows an unread-count badge (server `isNew` minus locally read ids).
/// Signed-out users or feed failures simply show no dot.
final class _NotificationsBell extends ConsumerWidget {
  const _NotificationsBell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = strings(ref.watch(appLanguageProvider));
    final unread = ref.watch(notificationsUnreadCountProvider);
    final count = unread.value ?? 0;
    return IconButton(
      tooltip: s.notifications,
      onPressed: () => context.push('/notifications'),
      icon: Badge(
        isLabelVisible: count > 0,
        label: Text('$count'),
        child: const Icon(Icons.notifications_outlined),
      ),
    );
  }
}
