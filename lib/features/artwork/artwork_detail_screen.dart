import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dakit_flutter/dakit_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../shared/widgets/app_feedback.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/da_uri.dart';
import '../../core/diagnostics/error_text.dart';
import '../../core/history/visit_history_store.dart';
import '../../core/auth/media_session_signal.dart';
import '../../core/auth/web_session_refresher.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/runtime/runtime_provider.dart';
import '../../core/sharing/app_share.dart';
import '../../shared/widgets/app_error_state.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/app_notice_host.dart';
import '../../shared/widgets/artwork_favourite_button.dart';
import '../downloads/download_helpers.dart';
import '../history/history_providers.dart';
import 'artwork_detail_providers.dart';
import 'artwork_access_controller.dart';
import 'artwork_detail_sections.dart';
import 'artwork_navigation.dart';
import 'artwork_store.dart';
import 'download_section.dart';
import 'download_planner.dart';
import 'download_reason.dart';
import 'favourite_actions.dart';
import 'media_viewer.dart';
import 'collection_sections.dart';
import 'more_from_artist.dart';
import 'more_like_this.dart';
import 'similar_artists.dart';

final class ArtworkDetailScreen extends ConsumerStatefulWidget {
  const ArtworkDetailScreen({
    required this.artworkId,
    this.username,
    this.browseSession,
    super.key,
  });

  final String artworkId;

  /// The artwork's author when opened from a pasted link, so the numeric-id
  /// resolver can find the deviation without a cached feed item.
  final String? username;
  final ArtworkBrowseSession? browseSession;

  @override
  ConsumerState<ArtworkDetailScreen> createState() =>
      _ArtworkDetailScreenState();
}

final class _ArtworkDetailScreenState extends ConsumerState<ArtworkDetailScreen>
    with SingleTickerProviderStateMixin {
  StreamSubscription<TransferSnapshot>? _subscription;
  TransferSnapshot? _transfer;
  bool _downloading = false;
  bool _favourite = false;
  bool _favBusy = false;
  bool _navigatingArtwork = false;
  String? _recordedVisitId;
  String? _reportedTransferFailure;
  late VoidCallback _releaseLinkAuthor;

  late final AnimationController _heartController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );
  late final Animation<double> _heartScale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 1,
        end: 1.4,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 50,
    ),
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 1.4,
        end: 1,
      ).chain(CurveTween(curve: Curves.easeInBack)),
      weight: 50,
    ),
  ]).animate(_heartController);

  @override
  void initState() {
    super.initState();
    _bindLinkAuthor();
    // Warm the image cache for the adjacent artworks so swiping to them is
    // instant instead of flashing a placeholder while their media loads.
    WidgetsBinding.instance.addPostFrameCallback((_) => _prefetchNeighbors());
  }

  void _bindLinkAuthor() {
    _releaseLinkAuthor = ref
        .read(artworkLinkAuthorsProvider)
        .bind(widget.artworkId, widget.username);
  }

  void _prefetchNeighbors() {
    final session = widget.browseSession;
    if (session == null || !mounted) return;
    final store = ref.read(artworkStoreProvider);
    for (final id in <String?>[
      session.previousOf(widget.artworkId),
      session.nextOf(widget.artworkId),
    ]) {
      if (id == null) continue;
      final neighbor = store[id];
      if (neighbor == null) continue;
      // Prefetch only a static image; feeding a video URL to the image codec
      // would fail (and waste a download). Video neighbours load their own
      // poster when opened.
      final uri = _displayImageUri(neighbor.media);
      if (uri == null) continue;
      unawaited(
        precacheImage(
          CachedNetworkImageProvider(uri.toString(), maxWidth: 1080),
          context,
        ),
      );
    }
  }

  /// The largest available preview image in [media], or null when the artwork
  /// is video/animation-only (there is no static image to prefetch).
  Uri? _displayImageUri(List<MediaAsset> media) {
    MediaAsset? best;
    for (final asset in media) {
      if (asset.kind != MediaKind.image ||
          asset.availability != MediaAvailability.available ||
          asset.uri == null) {
        continue;
      }
      if (best == null || (asset.width ?? 0) > (best.width ?? 0)) best = asset;
    }
    return best?.uri;
  }

  @override
  void dispose() {
    _releaseLinkAuthor();
    _heartController.dispose();
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ArtworkDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artworkId != widget.artworkId ||
        oldWidget.username != widget.username) {
      _releaseLinkAuthor();
      _bindLinkAuthor();
    }
    if (oldWidget.artworkId == widget.artworkId) return;
    _recordedVisitId = null;
    unawaited(_subscription?.cancel());
    _subscription = null;
    _transfer = null;
    _downloading = false;
    _favourite = false;
    _favBusy = false;
    _navigatingArtwork = false;
    _reportedTransferFailure = null;
  }

  Future<void> _recordVisit(Artwork artwork) async {
    await VisitHistoryStore.record(artwork);
    if (mounted) ref.invalidate(visitHistoryProvider);
  }

  Future<void> _toggleFavourite() async {
    if (_favBusy) return;
    setState(() => _favBusy = true);
    try {
      final isFavourite = await setArtworkFavourite(
        ref,
        widget.artworkId,
        !_favourite,
      );
      if (!mounted) return;
      setState(() => _favourite = isFavourite);
      _heartController.forward(from: 0);
      final s = strings(ref.read(appLanguageProvider));
      showFeedback(
        context,
        isFavourite ? s.favouritedToast : s.unfavouritedToast,
        source: 'favourite-toggle',
      );
    } on Object catch (error) {
      if (mounted) {
        showFeedback(
          context,
          friendlyErrorMessage(error),
          source: 'favourite-toggle',
          severity: AppNoticeSeverity.error,
        );
      }
    } finally {
      if (mounted) setState(() => _favBusy = false);
    }
  }

  Future<void> _openLink(String? url, Uri pageUri) async {
    final href = url?.trim();
    if (href == null || href.isEmpty || href.startsWith('#')) return;
    final reference = Uri.tryParse(href);
    if (reference == null) return;
    final uri = pageUri.resolveUri(reference);

    if ((uri.isScheme('http') || uri.isScheme('https')) &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty) {
      final link = parseDeviantArtUrl(uri.toString());
      if (link != null) {
        unawaited(context.push<void>(link.route));
        return;
      }
    } else if (!uri.isScheme('mailto') && !uri.isScheme('tel')) {
      // Do not hand arbitrary schemes from artwork markup to the OS.
      return;
    }

    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on PlatformException {
      // A launcher may report failure as false or as a platform error.
    }
    if (!mounted) return;
    showFeedback(
      context,
      strings(ref.read(appLanguageProvider)).openLinkFailed,
      source: 'artwork-link',
      severity: AppNoticeSeverity.error,
    );
  }

  Future<void> _download(
    MediaAsset original, {
    String? id,
    bool track = true,
    List<MediaAsset> pages = const <MediaAsset>[],
  }) async {
    if (_downloading) return;
    setState(() => _downloading = true);
    try {
      final manager = ref.read(runtimeProvider).transfers;
      final transferId = id ?? 'artwork-${widget.artworkId}-original';
      await manager.initialize();
      final existing = (await manager.records())
          .where((record) => record.id == transferId)
          .firstOrNull;
      if (existing != null) {
        if (const <TransferState>{
          TransferState.failed,
          TransferState.notFound,
          TransferState.cancelled,
        }.contains(existing.state)) {
          await manager.remove(transferId);
        } else {
          if (!mounted) return;
          _showTransferMessage(existing);
          if (track) await _trackTransfer(manager, existing);
          return;
        }
      }
      final snapshot = await manager.enqueue(
        TransferRequest(
          id: transferId,
          asset: original,
          filename: original.filename,
        ),
      );
      if (!mounted) return;
      _showTransferMessage(snapshot);
      // 多图作品：主图之后把每一附加页的原图也入队（一键下载全部页）
      if (pages.isNotEmpty) {
        final existingIds = (await manager.records())
            .map((record) => record.id)
            .toSet();
        for (var index = 0; index < pages.length; index++) {
          final page = pages[index];
          if (!page.canTransfer) continue;
          final pageId = imageTransferId(
            widget.artworkId,
            page.id.isEmpty ? 'page:${index + 1}' : page.id,
          );
          if (existingIds.contains(pageId)) continue;
          existingIds.add(pageId);
          await manager.enqueue(
            TransferRequest(id: pageId, asset: page, filename: page.filename),
          );
        }
      }
      if (!track) return;
      await _trackTransfer(manager, snapshot);
    } on Object catch (error) {
      if (mounted) {
        MediaSessionSignal.report(context, error, 'media-transfer-403');
        final s = strings(ref.read(appLanguageProvider));
        final reason = immediateDownloadFailureReason(s, error);
        showFeedback(
          context,
          s.downloadFailed(reason),
          source: 'download-start',
          severity: AppNoticeSeverity.error,
        );
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _confirmAndDownloadImage(MediaAsset asset, int page) async {
    final confirmed = await confirmImageDownload(
      context,
      strings: strings(ref.read(appLanguageProvider)),
    );
    if (!confirmed || !mounted) return;
    await _download(
      asset,
      id: imageTransferId(
        widget.artworkId,
        asset.id.isEmpty ? 'page:${page + 1}' : asset.id,
      ),
      track: false,
    );
  }

  void _showTransferMessage(TransferSnapshot snapshot) {
    final s = strings(ref.read(appLanguageProvider));
    showFeedback(
      context,
      transferStatusMessage(s, snapshot),
      source: 'download-status',
    );
  }

  Future<void> _trackTransfer(
    TransferManager manager,
    TransferSnapshot snapshot,
  ) async {
    setState(() => _transfer = snapshot);
    _reportTransferFailure(snapshot);
    final previous = _subscription;
    _subscription = null;
    await previous?.cancel();
    if (!mounted) return;
    final transferId = snapshot.id;
    _subscription = manager.updates
        .where((update) => update.id == transferId)
        .listen((update) {
          if (!mounted) return;
          setState(() => _transfer = update);
          _reportTransferFailure(update);
        });
  }

  void _reportTransferFailure(TransferSnapshot snapshot) {
    if (!mounted ||
        (snapshot.state != TransferState.failed &&
            snapshot.state != TransferState.notFound)) {
      return;
    }
    final signature =
        '${snapshot.id}:${snapshot.state.name}:${snapshot.failureCode}:${snapshot.failureMessage}';
    if (_reportedTransferFailure == signature) return;
    _reportedTransferFailure = signature;
    final s = strings(ref.read(appLanguageProvider));
    final reason = transferFailureReason(s, snapshot);
    MediaSessionSignal.report(
      context,
      '${snapshot.failureCode ?? ''} ${snapshot.failureMessage ?? ''}',
      'media-transfer-403',
    );
    showFeedback(
      context,
      s.downloadFailed(reason),
      source: 'download-failure',
      severity: AppNoticeSeverity.error,
    );
  }

  Future<void> _retryDownload(MediaAsset asset) async {
    final previous = _transfer;
    if (previous != null && previous.isFinal) {
      try {
        await ref.read(runtimeProvider).transfers.remove(previous.id);
      } on Object {
        // A failed record without a usable local file must not block retrying.
      }
    }
    if (!mounted) return;
    setState(() {
      _transfer = null;
      _reportedTransferFailure = null;
    });
    await _download(asset);
  }

  Future<void> _retryDownloadAvailability() async {
    try {
      if (isNumericDeviationId(widget.artworkId)) {
        await ref.read(webSessionRefresherProvider).refresh();
      }
    } on Object {
      // The provider below retains a failed refresh as a retryable lookup
      // state, so the detail page still stays usable.
    }
    if (!mounted) return;
    ref.invalidate(deviationInitProvider(widget.artworkId));
    ref.invalidate(artworkUuidProvider(widget.artworkId));
    ref.invalidate(originalFileProvider(widget.artworkId));
  }

  Future<void> _pause() async {
    final transfer = _transfer;
    if (transfer == null) return;
    await ref.read(runtimeProvider).transfers.pause(transfer.id);
  }

  Future<void> _resume() async {
    final transfer = _transfer;
    if (transfer == null) return;
    await ref.read(runtimeProvider).transfers.resume(transfer.id);
  }

  Future<void> _cancel() async {
    final transfer = _transfer;
    if (transfer == null) return;
    await ref.read(runtimeProvider).transfers.cancel(transfer.id);
  }

  void _navigateArtwork(int offset) {
    if (_navigatingArtwork) return;
    final session = widget.browseSession;
    final target = session?.target(
      widget.artworkId,
      offset < 0
          ? ArtworkNavigationDirection.previous
          : ArtworkNavigationDirection.next,
    );
    if (target == null) return;
    _navigatingArtwork = true;
    context.pushReplacement(
      '/artwork/${target.artworkId}',
      extra: target.routeContext,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = strings(ref.watch(appLanguageProvider));
    final artwork = ref.watch(artworkDetailProvider(widget.artworkId));
    final original = ref.watch(originalFileProvider(widget.artworkId));
    final description = ref.watch(artworkDescriptionProvider(widget.artworkId));
    final descriptionHtml = ref.watch(
      artworkDescriptionHtmlProvider(widget.artworkId),
    );
    final descriptionResolution = ref.watch(
      artworkDescriptionResolutionProvider(widget.artworkId),
    );
    final journalHtml = ref.watch(journalHtmlProvider(widget.artworkId));
    final additionalMedia = ref.watch(
      additionalMediaProvider(widget.artworkId),
    );
    final additionalOriginals = ref.watch(
      additionalOriginalsProvider(widget.artworkId),
    );
    final tags = ref.watch(artworkTagsProvider(widget.artworkId));
    final dates = ref.watch(artworkDatesProvider(widget.artworkId));
    final transfer = _transfer;
    final previousArtwork = widget.browseSession?.previousOf(widget.artworkId);
    final nextArtwork = widget.browseSession?.nextOf(widget.artworkId);

    final cachedFavourite = ref.watch(
      artworkStoreProvider.select(
        (items) => items[widget.artworkId]?.isFavourited,
      ),
    );
    _favourite = cachedFavourite ?? artwork.value?.isFavourited ?? _favourite;
    final favouriteBusy =
        _favBusy || ref.watch(favouriteBusyProvider(widget.artworkId));

    // Record once after the artwork actually resolves, so failed loads and
    // transient rebuilds do not pollute local history.
    final loadedArtwork = artwork.value;
    if (loadedArtwork != null && _recordedVisitId != widget.artworkId) {
      _recordedVisitId = widget.artworkId;
      unawaited(_recordVisit(loadedArtwork));
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(artwork.value?.title ?? s.artworkDetail),
        actions: <Widget>[
          IconButton(
            tooltip: s.previousArtwork,
            visualDensity: VisualDensity.compact,
            onPressed: previousArtwork == null
                ? null
                : () => _navigateArtwork(-1),
            icon: const Icon(Icons.chevron_left),
          ),
          IconButton(
            tooltip: s.nextArtwork,
            visualDensity: VisualDensity.compact,
            onPressed: nextArtwork == null ? null : () => _navigateArtwork(1),
            icon: const Icon(Icons.chevron_right),
          ),
          IconButton(
            tooltip: s.share,
            onPressed: artwork.value == null
                ? null
                : () => shareDeviantArtLink(
                    context,
                    uri: artwork.value!.pageUri,
                    title: artwork.value!.title,
                    strings: s,
                  ),
            icon: const Icon(Icons.share_outlined),
          ),
          IconButton(
            tooltip: _favourite ? s.unfavourite : s.favourite,
            onPressed: favouriteBusy || artwork.value == null
                ? null
                : _toggleFavourite,
            icon: favouriteBusy
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : ScaleTransition(
                    scale: _heartScale,
                    child: Icon(
                      _favourite ? Icons.favorite : Icons.favorite_border,
                      color: _favourite
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
          ),
        ],
      ),
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: artwork.when(
                loading: () =>
                    const SkeletonDetail(key: ValueKey('skeleton-art')),
                error: (error, stackTrace) => AppErrorState(
                  key: const ValueKey('error-art'),
                  message: friendlyErrorMessage(error),
                  onRetry: () =>
                      ref.invalidate(artworkDetailProvider(widget.artworkId)),
                ),
                data: (artwork) => KeyedSubtree(
                  key: const ValueKey('content'),
                  child: _buildBody(
                    artwork,
                    original,
                    transfer,
                    description: description.value,
                    descriptionHtml: descriptionHtml.value,
                    descriptionLoading: descriptionResolution.isLoading,
                    descriptionError:
                        descriptionResolution.hasError ||
                        descriptionResolution.value?.failureCategory != null,
                    descriptionExcerpt:
                        descriptionResolution.value?.isExcerpt ?? false,
                    journalHtml: journalHtml.value,
                    additionalMedia:
                        additionalMedia.value ?? const <MediaAsset>[],
                    additionalOriginals:
                        additionalOriginals.value ?? const <MediaAsset>[],
                    tags: tags.value ?? const <String>[],
                    dates: dates.value ?? const ArtworkDates(),
                    hasPreviousArtwork: previousArtwork != null,
                    hasNextArtwork: nextArtwork != null,
                  ),
                ),
              ),
            ),
          ),
          const Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: AppNoticeHost(),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    Artwork artwork,
    AsyncValue<OriginalFileResolution> originalResolution,
    TransferSnapshot? transfer, {
    String? description,
    String? descriptionHtml,
    bool descriptionLoading = false,
    bool descriptionError = false,
    bool descriptionExcerpt = false,
    String? journalHtml,
    List<MediaAsset> additionalMedia = const <MediaAsset>[],
    List<MediaAsset> additionalOriginals = const <MediaAsset>[],
    List<String> tags = const <String>[],
    ArtworkDates dates = const ArtworkDates(),
    bool hasPreviousArtwork = false,
    bool hasNextArtwork = false,
  }) {
    final s = strings(ref.read(appLanguageProvider));
    final media = artwork.media;
    // Journals/literature are rendered as text (with any embedded thumbs shown
    // above), never as an image with a bogus "original deleted" download row.
    // Literature deviations use `/art/...` URLs, so the fetched text body —
    // not the URL shape — is the deciding signal (REG-012).
    final isTextWork =
        artwork.pageUri.path.contains('/journal/') ||
        (journalHtml?.trim().isNotEmpty ?? false);
    // The detail screen is a thin composition of self-contained sections. To
    // add another related-content block (e.g. Suggested Deviants / Collections),
    // drop a new widget below; each section owns its provider, its loading /
    // error / empty handling, and hides itself when it has nothing to show.
    return ArtworkSwipeRegion(
      onPrevious: hasPreviousArtwork ? () => _navigateArtwork(-1) : null,
      onNext: hasNextArtwork ? () => _navigateArtwork(1) : null,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          if (media.isNotEmpty) ...[
            MediaViewer(
              media: media,
              additionalMedia: additionalMedia,
              heroTag: 'artwork-${artwork.id}',
              onPreviousArtwork: hasPreviousArtwork
                  ? () => _navigateArtwork(-1)
                  : null,
              onNextArtwork: hasNextArtwork ? () => _navigateArtwork(1) : null,
              onDownloadImage: (asset, page) =>
                  unawaited(_confirmAndDownloadImage(asset, page)),
            ),
            const SizedBox(height: 16),
          ],
          ArtworkHeader(
            artwork: artwork,
            s: s,
            accessState: ref.watch(
              artworkAccessControllerProvider.select(
                (states) => states[artwork.id],
              ),
            ),
            onRetry: () {
              ref.invalidate(artworkMediaHydrationProvider(artwork.id));
              ref.invalidate(artworkDetailProvider(artwork.id));
            },
          ),
          Row(
            children: [
              Expanded(
                child: ArtworkDateSection(
                  publishedAt: dates.publishedAt ?? artwork.publishedAt,
                  updatedAt: dates.updatedAt,
                  s: s,
                ),
              ),
              const SizedBox(width: 8),
              ArtworkFavouriteButton(artwork: artwork, showLabel: true),
            ],
          ),
          const Divider(),
          ArtworkDescriptionSection(
            isJournal: isTextWork,
            s: s,
            journalHtml: journalHtml,
            descriptionHtml: descriptionHtml,
            description: description,
            isLoading: descriptionLoading,
            hasError: descriptionError,
            isExcerpt: descriptionExcerpt,
            onRetry: () {
              ref.invalidate(webArtworkInitPayloadProvider(widget.artworkId));
              ref.invalidate(
                artworkDescriptionResolutionProvider(widget.artworkId),
              );
            },
            onOpenLink: (url) => unawaited(_openLink(url, artwork.pageUri)),
          ),
          if (tags.isNotEmpty) ArtworkTagsSection(tags: tags),
          if (!isTextWork && media.isNotEmpty) ...[
            const SizedBox(height: 8),
            originalResolution.when(
              loading: () => Row(
                children: <Widget>[
                  const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(s.checkingDownloadAvailability),
                ],
              ),
              error: (error, stackTrace) => Row(
                children: <Widget>[
                  Expanded(child: Text(s.downloadAvailabilityCheckFailed)),
                  TextButton(
                    onPressed: () => unawaited(_retryDownloadAvailability()),
                    child: Text(s.retry),
                  ),
                ],
              ),
              data: (resolution) => _buildDownloadSection(
                s,
                media,
                resolution,
                transfer,
                additionalOriginals,
              ),
            ),
          ],
          const Divider(),
          MoreFromArtistSection(artworkId: widget.artworkId),
          MoreLikeThisSection(artworkId: widget.artworkId),
          SimilarArtistsSection(artworkId: widget.artworkId),
          FeaturedInCollectionsSection(artworkId: widget.artworkId),
          SuggestedCollectionsSection(artworkId: widget.artworkId),
        ],
      ),
    );
  }

  Widget _buildDownloadSection(
    AppStrings s,
    List<MediaAsset> media,
    OriginalFileResolution resolution,
    TransferSnapshot? transfer,
    List<MediaAsset> additionalOriginals,
  ) {
    final plan = planDownload(original: resolution.asset, media: media);
    final original = plan.original;
    final downloadable = plan.downloadable;
    return DownloadSection(
      s: s,
      original: original,
      downloadable: downloadable,
      transfer: transfer,
      downloading: _downloading,
      lookupFailed: resolution.lookupError != null,
      onDownload: () => _download(downloadable, pages: additionalOriginals),
      onRetryAvailability: () => unawaited(_retryDownloadAvailability()),
      onPause: _pause,
      onResume: _resume,
      onCancel: _cancel,
      onRetry: () => _retryDownload(downloadable),
    );
  }
}
