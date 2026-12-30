import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dakit_core/dakit_core.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../data/request_gate.dart';
import '../diagnostics/app_logger.dart';

enum FeedRequestPhase { idle, loading, refreshing, paginating, stopped }

enum FeedPaginationStatus { hasMore, loading, failed, exhausted, unknown }

final class ArtworkFeedState {
  const ArtworkFeedState({
    this.items = const <Artwork>[],
    this.nextCursor,
    this.isLoading = false,
    this.error,
    this.lastRefreshError,
    this.phase = FeedRequestPhase.idle,
    this.lastSuccessfulRefreshAt,
    this.paginationExhausted = false,
  });

  final List<Artwork> items;
  final String? nextCursor;
  final bool isLoading;
  final Object? error;
  final Object? lastRefreshError;
  final FeedRequestPhase phase;
  final bool paginationExhausted;
  FeedPaginationStatus get paginationStatus {
    if (phase == FeedRequestPhase.paginating) {
      return FeedPaginationStatus.loading;
    }
    if (error != null || lastRefreshError != null) {
      return FeedPaginationStatus.failed;
    }
    if (hasMore) return FeedPaginationStatus.hasMore;
    return paginationExhausted
        ? FeedPaginationStatus.exhausted
        : FeedPaginationStatus.unknown;
  }

  /// When the current items were last served by a successful first-page
  /// fetch (or by a cache hydration, whose value is the cache's save time).
  /// Retained across refresh failures so the UI can label stale-but-visible
  /// content with its age instead of presenting it as live.
  final DateTime? lastSuccessfulRefreshAt;

  bool get hasMore => nextCursor?.isNotEmpty == true;
}

/// A paged artwork feed that loads its first page automatically when created
/// (so screens never sit on a spinner), then supports pull-to-refresh and
/// infinite scroll via [refresh] / [loadMore].
final class ArtworkFeedController extends StateNotifier<ArtworkFeedState> {
  ArtworkFeedController(
    this._fetch, {
    bool autoLoad = true,
    this.pageSize = 24,
    this.requestTimeout = const Duration(seconds: 30),
    DateTime Function()? now,
    List<Duration>? paginationBackoff,
    this.sessionContextKey,
    this.onRequestStarted,
    this.cancelRequests,
    this.cancelRequest,
  }) : _now = now ?? DateTime.now,
       _paginationBackoff =
           paginationBackoff ??
           const <Duration>[
             Duration(seconds: 10),
             Duration(seconds: 30),
             Duration(minutes: 1),
           ],
       super(const ArtworkFeedState(isLoading: true)) {
    if (autoLoad) {
      unawaited(refresh());
    }
  }

  /// Identifies the web-session context (CSRF + Cookie header) a first page was
  /// fetched under. Feeds that can be re-authenticated pass it so [refresh]
  /// can tell "already loaded" from "loaded, but the session context rotated
  /// since" — a rotated Cookie must refetch even though the page count is
  /// unchanged. `null` (feeds without a web session) disables the check.
  final Future<String> Function()? sessionContextKey;
  final void Function(String reason)? onRequestStarted;
  final void Function(String reason)? cancelRequests;
  final void Function(PageRequest request, String reason)? cancelRequest;

  final Future<Page<Artwork>> Function(PageRequest request) _fetch;

  /// Items requested per page. Feeds whose first page should surface more
  /// distinct authors (e.g. the watched feed's avatar strip) use a larger size.
  final int pageSize;

  /// Hard cap on one page fetch (headers + body + decode). dio's receiveTimeout
  /// only covers waiting for the response header, so a stalled body stream can
  /// otherwise keep a feed permanently in-flight with no spinner or backoff.
  final Duration requestTimeout;
  final DateTime Function() _now;
  final List<Duration> _paginationBackoff;
  final RepositoryRequestGate<Page<Artwork>> _requestGate =
      RepositoryRequestGate<Page<Artwork>>();
  Future<void>? _activeFirstPageFetch;

  /// Set once the current session generation has a first page fetched from the
  /// network. Cache hydration never sets it (a cold start must still fetch)
  /// and every failure clears it (a retry must always refetch).
  bool _firstPageFetched = false;

  /// The session context the page in [_firstPageFetched] was fetched under;
  /// `null` when unknown, which makes the next [refresh] fetch again.
  String? _firstPageContextKey;
  int _paginationFailures = 0;
  DateTime? _paginationBackoffUntil;
  int _revision = 0;
  final _consumedCursors = <String>{};
  void _paginationTrace(String stage, [String detail = '']) {
    final cursor = state.nextCursor;
    final fingerprint = cursor == null
        ? 'absent'
        : sha256.convert(utf8.encode(cursor)).toString().substring(0, 12);
    AppLogger.instance.info(
      'feed',
      'pagination stage=$stage revision=$_revision cursorPresent=${state.hasMore} cursorFingerprint=$fingerprint items=${state.items.length} $detail',
    );
  }

  List<Artwork> _uniqueItems(Iterable<Artwork> items) {
    final seen = <String>{};
    return items.where((item) => seen.add(item.id)).toList();
  }

  bool get _inPaginationBackoff {
    final until = _paginationBackoffUntil;
    return until != null && _now().isBefore(until);
  }

  void _resetPaginationBackoff() {
    _paginationFailures = 0;
    _paginationBackoffUntil = null;
  }

  void _enterPaginationBackoff() {
    _paginationFailures += 1;
    final index = (_paginationFailures - 1).clamp(
      0,
      _paginationBackoff.length - 1,
    );
    _paginationBackoffUntil = _now().add(_paginationBackoff[index]);
  }

  Future<Page<Artwork>> _fetchPage(PageRequest request) {
    final key = '$_revision:${request.cursor ?? 'first'}:${request.limit}';
    final gate = _requestGate;
    return gate
        .load(key, () => _fetch(request), cache: false)
        .timeout(
          requestTimeout,
          onTimeout: () {
            // Cancel only this page. An old pagination deadline must not cancel
            // a newer first-page owner running concurrently.
            gate.cancel(key);
            final cancel = cancelRequest;
            if (cancel != null) {
              cancel(request, 'request_timeout');
            } else {
              cancelRequests?.call('request_timeout');
            }
            throw const DAKitException(
              kind: DAKitFailureKind.network,
              code: 'feed.request.timeout',
              message: 'The feed request timed out.',
            );
          },
        );
  }

  /// Ensures the current session generation has its first page.
  ///
  /// This is the *idempotent* entry point: the healthy-transition recovery and
  /// an explicit retry triggered by the same verification are one transaction,
  /// not two refreshes, so a repeat call never issues a second request — it
  /// joins the in-flight fetch, and it is a no-op while the page already
  /// fetched still belongs to the live session context ([sessionContextKey]).
  /// Use [forceRefresh] for a user gesture that must always refetch
  /// (pull-to-refresh).
  Future<void> refresh() async {
    final active = _activeFirstPageFetch;
    if (active != null) return active;
    if (_firstPageFetched &&
        state.error == null &&
        state.lastRefreshError == null) {
      final key = sessionContextKey;
      // Only a feed that can prove the page still belongs to the live session
      // context skips the fetch; without that identity every call fetches, so
      // a plain list feed keeps refetching on refresh as it always did.
      if (key != null) {
        final live = await key();
        if (!mounted || live == _firstPageContextKey) return;
      }
    }
    return _runFirstPageFetch(
      reason: _firstPageFetched ? 'cookie_context_changed' : 'initial_load',
    );
  }

  /// Starts a new first-page fetch unconditionally, for an explicit user
  /// gesture (pull-to-refresh, reload) that expects fresh content even though
  /// the current page already loaded.
  Future<void> forceRefresh() => _runFirstPageFetch(reason: 'user_refresh');

  /// Seeds the feed with a persisted first page so a cold start can render
  /// the last good content while the refresh runs. A live result takes
  /// precedence even if that result contains no items.
  bool hydrate(List<Artwork> items, DateTime refreshedAt) {
    if (!mounted ||
        items.isEmpty ||
        state.items.isNotEmpty ||
        _firstPageFetched) {
      return false;
    }
    // The disk read can finish after verification failed. Represent that
    // failure just like a failed refresh over an already visible preview,
    // so the next healthy transition still requests a live first page.
    final failure = state.lastRefreshError ?? state.error;
    final refreshing = _activeFirstPageFetch != null && failure == null;
    _resetPaginationBackoff();
    state = ArtworkFeedState(
      items: List<Artwork>.unmodifiable(items),
      lastSuccessfulRefreshAt: refreshedAt,
      lastRefreshError: failure,
      isLoading: refreshing,
      phase: refreshing
          ? FeedRequestPhase.refreshing
          : failure != null
          ? FeedRequestPhase.stopped
          : FeedRequestPhase.idle,
    );
    return true;
  }

  /// Resume a failed load after its session prerequisite recovers.
  ///
  /// Recovers the initial page when the previous attempt errored, and also
  /// resumes a refresh whose failure left stale (cached) content on screen:
  /// the healthy transition is exactly the signal that the retry can now
  /// succeed. Content whose last refresh succeeded is never touched.
  Future<void>? _pendingFirstPageRecovery;

  Future<void> recoverInitialPage() {
    if (!mounted) return Future<void>.value();
    return _pendingFirstPageRecovery ??= _recoverAfterActiveFetch()
        .whenComplete(() => _pendingFirstPageRecovery = null);
  }

  Future<void> _recoverAfterActiveFetch() async {
    // Verification can recover before the request using the previous
    // credentials reports its failure. Do not lose that one recovery signal.
    final active = _activeFirstPageFetch;
    if (active != null) await active;
    if (!mounted || state.isLoading) return;
    final staleContent =
        state.items.isNotEmpty && state.lastRefreshError != null;
    final failedInitialLoad = state.items.isEmpty && state.error != null;
    if (!staleContent && !failedInitialLoad) {
      return;
    }
    await _runFirstPageFetch(reason: 'session_recovered');
  }

  Future<void> _runFirstPageFetch({String reason = 'initial_load'}) {
    final active = _activeFirstPageFetch;
    if (active != null) return active;
    onRequestStarted?.call(reason);
    late final Future<void> tracked;
    tracked = _performFirstPageFetch().whenComplete(() {
      if (identical(_activeFirstPageFetch, tracked)) {
        _activeFirstPageFetch = null;
      }
    });
    _activeFirstPageFetch = tracked;
    return tracked;
  }

  Future<void> _performFirstPageFetch() async {
    if (!mounted) return;
    final revision = ++_revision;
    final hasItems = state.items.isNotEmpty;
    state = ArtworkFeedState(
      items: state.items,
      nextCursor: state.nextCursor,
      isLoading: true,
      phase: hasItems ? FeedRequestPhase.refreshing : FeedRequestPhase.loading,
    );
    try {
      final page = await _fetchPage(PageRequest(limit: pageSize));
      if (!mounted || revision != _revision) return;
      if (page.hasMore && page.nextCursor?.isNotEmpty != true) {
        throw const DAKitException(
          kind: DAKitFailureKind.parsing,
          code: 'feed.pagination.missing_cursor',
          message: 'The next page could not be confirmed. Refresh to retry.',
        );
      }
      _resetPaginationBackoff();
      _consumedCursors.clear();
      _firstPageFetched = true;
      final contextKey = sessionContextKey;
      if (contextKey != null) {
        try {
          // Recorded BEFORE the state lands so a refresh arriving right after
          // this page can recognise it as the same context and stay a no-op.
          _firstPageContextKey = await contextKey();
        } on Object {
          _firstPageContextKey = null;
        }
        if (!mounted || revision != _revision) return;
      }
      state = ArtworkFeedState(
        items: _uniqueItems(page.items),
        nextCursor: page.hasMore ? page.nextCursor : null,
        paginationExhausted: !page.hasMore,
        phase: FeedRequestPhase.idle,
        lastSuccessfulRefreshAt: _now(),
      );
      _paginationTrace('first_page', 'hasMore=${page.hasMore}');
    } catch (error) {
      if (!mounted || revision != _revision) return;
      // Ownership of the first page is released on failure so the recovery
      // listener and a user retry can both request it again.
      _firstPageFetched = false;
      _firstPageContextKey = null;
      if (state.items.isNotEmpty) {
        state = ArtworkFeedState(
          items: state.items,
          nextCursor: state.nextCursor,
          lastRefreshError: error,
          phase: FeedRequestPhase.stopped,
          // Keep the age label of whatever the user is still looking at.
          lastSuccessfulRefreshAt: state.lastSuccessfulRefreshAt,
        );
      } else {
        state = ArtworkFeedState(
          error: error,
          phase: FeedRequestPhase.stopped,
          lastSuccessfulRefreshAt: state.lastSuccessfulRefreshAt,
        );
      }
    }
  }

  Future<void> loadMore() async {
    if (!mounted) return;
    _paginationTrace('requested');
    final skip =
        state.isLoading ||
            state.phase == FeedRequestPhase.loading ||
            state.phase == FeedRequestPhase.refreshing
        ? 'loading'
        : !state.hasMore
        ? 'no_cursor'
        : _inPaginationBackoff
        ? 'backoff'
        : null;
    if (skip != null) {
      _paginationTrace('skipped', 'reason=$skip');
      return;
    }
    _paginationTrace('gate_passed');
    final revision = _revision;
    final cursor = state.nextCursor;
    onRequestStarted?.call('pagination');
    state = ArtworkFeedState(
      items: state.items,
      nextCursor: state.nextCursor,
      isLoading: true,
      phase: FeedRequestPhase.paginating,
      lastSuccessfulRefreshAt: state.lastSuccessfulRefreshAt,
    );
    try {
      final page = await _fetchPage(
        PageRequest(cursor: cursor, limit: pageSize),
      );
      if (!mounted || revision != _revision) {
        if (mounted) _paginationTrace('discarded', 'reason=newer_revision');
        return;
      }
      final invalid =
          page.hasMore &&
          (page.nextCursor?.isNotEmpty != true ||
              page.nextCursor == cursor ||
              _consumedCursors.contains(page.nextCursor));
      if (invalid) {
        _enterPaginationBackoff();
        state = ArtworkFeedState(
          items: _uniqueItems([...state.items, ...page.items]),
          nextCursor: cursor,
          phase: FeedRequestPhase.stopped,
          lastSuccessfulRefreshAt: state.lastSuccessfulRefreshAt,
          error: const DAKitException(
            kind: DAKitFailureKind.parsing,
            code: 'feed.pagination.invalid_progress',
            message: 'The next page could not be confirmed. Retry or refresh the feed.',
          ),
        );
        _paginationTrace(
          'protocol_error',
          'reason=${page.nextCursor?.isNotEmpty != true
              ? 'missing_cursor'
              : page.nextCursor == cursor
              ? 'repeated_cursor'
              : 'cursor_cycle'} nextCursorPresent=${page.nextCursor?.isNotEmpty == true}',
        );
        return;
      }
      if (cursor != null) _consumedCursors.add(cursor);
      _resetPaginationBackoff();
      state = ArtworkFeedState(
        items: _uniqueItems(<Artwork>[...state.items, ...page.items]),
        nextCursor: page.hasMore ? page.nextCursor : null,
        paginationExhausted: !page.hasMore,
        phase: FeedRequestPhase.idle,
        lastSuccessfulRefreshAt: state.lastSuccessfulRefreshAt,
      );
      _paginationTrace(
        page.hasMore ? 'appended' : 'exhausted',
        'responseItems=${page.items.length}',
      );
    } catch (error) {
      if (!mounted || revision != _revision) return;
      _enterPaginationBackoff();
      state = ArtworkFeedState(
        items: state.items,
        nextCursor: cursor,
        error: error,
        phase: FeedRequestPhase.stopped,
        lastSuccessfulRefreshAt: state.lastSuccessfulRefreshAt,
      );
      _paginationTrace('failed');
    }
  }

  /// Retries a failed pagination page. A user tap is an explicit retry, so it
  /// resets the backoff that would otherwise keep a scroll-triggered [loadMore]
  /// from firing.
  Future<void> retryLoadMore() {
    _resetPaginationBackoff();
    return loadMore();
  }

  /// Re-fetches the first page without clearing the current items, so the feed
  /// updates in place without a spinner flicker (e.g. when the app resumes).
  Future<void> refreshSilently() async {
    if (!mounted || state.isLoading) return;
    await _runFirstPageFetch(reason: 'resume_refresh');
  }

  @override
  void dispose() {
    _revision++;
    cancelRequests?.call('provider_disposed');
    super.dispose();
  }
}
