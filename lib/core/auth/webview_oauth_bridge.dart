import 'dart:async';

import 'package:dakit_api/dakit_api.dart' show PendingAuthorizationStore;
import 'package:dakit_core/dakit_core.dart';

import '../network/desktop_uri_launcher.dart';
import '../diagnostics/app_logger.dart';

/// Routes every DAKit OAuth transaction through the embedded WebView so a
/// single login establishes both the deviantart.com web Cookie/CSRF session and
/// the OAuth account — the user signs in once on the DeviantArt login page and
/// gets both, regardless of which provider (DeviantArt / Google / Apple) they
/// pick on that page.
///
/// An explicit browser handoff reuses the SDK request and callback listener.
/// Its browser cookies are separate from the embedded Web Session.
final class WebViewOAuthBridge implements ExternalUriLauncher {
  WebViewOAuthBridge({ExternalUriLauncher? fallback})
    : _fallback = fallback ?? const DesktopUriLauncher();

  final ExternalUriLauncher _fallback;
  final StreamController<Uri> _launchController =
      StreamController<Uri>.broadcast();
  final StreamController<Uri> _callbackController =
      StreamController<Uri>.broadcast();
  final StreamController<Uri> _returnHomeController =
      StreamController<Uri>.broadcast();
  Uri? _embeddedAuthorize;
  String? _pendingState;
  int _launchGeneration = 0;
  int? _openingBrowser;

  bool canContinueInBrowser(Uri? authorize) =>
      authorize != null &&
      identical(authorize, _embeddedAuthorize) &&
      _openingBrowser == null &&
      _pendingState?.isNotEmpty == true &&
      _callbackController.hasListener &&
      authorize.scheme == 'https' &&
      authorize.host == 'www.deviantart.com' &&
      authorize.port == 443 &&
      authorize.userInfo.isEmpty &&
      authorize.path == '/oauth2/authorize';

  /// Only an explicit user action may open the original DAKit authorization.
  /// Never forward a provider popup, current WebView URL or a new transaction.
  Future<bool> continueInBrowser(Uri authorize) async {
    if (!canContinueInBrowser(authorize)) return false;
    final generation = _launchGeneration;
    _openingBrowser = generation;
    try {
      await _fallback.launch(authorize);
      return generation == _launchGeneration;
    } on Object catch (error) {
      // Launcher exceptions may include the full authorization URL.
      AppLogger.instance.warning(
        'oauthBridge',
        'browser handoff failed errorType=${error.runtimeType}',
      );
      return false;
    } finally {
      if (_openingBrowser == generation) _openingBrowser = null;
    }
  }

  /// Authorize URLs that should be loaded in the login WebView.
  Stream<Uri> get launchRequests => _launchController.stream;

  /// Identifies the embedded launch that successfully received a callback,
  /// regardless of which callback channel delivered it first.
  Stream<Uri> get returnHomeRequests => _returnHomeController.stream;

  /// OAuth callbacks captured from the login WebView.
  CallbackUriSource get callbacks =>
      _StreamCallbackSource(_callbackController.stream);

  InitialCallbackUriSource callbacksWithNative({
    required InitialCallbackUriSource native,
    required PendingAuthorizationStore pendingStore,
  }) => MergedCallbackUriSource(
    initial: _NativeCallbacks(this, native, pendingStore),
    others: [callbacks],
  );

  /// Only the WebView that received the current launch can deliver its
  /// callback. DAKit still owns redirect validation and code exchange.
  bool addCallback(Uri uri, {required Uri authorize}) {
    if (!identical(authorize, _embeddedAuthorize) ||
        !_callbackController.hasListener ||
        !_claimCallback(uri, channel: 'embedded')) {
      return false;
    }
    _callbackController.add(uri);
    return true;
  }

  static bool _matchesRedirect(Uri uri) =>
      uri.scheme == 'dakit' &&
      uri.host == 'oauth' &&
      uri.userInfo.isEmpty &&
      uri.port == 0 &&
      uri.path == '/callback';

  bool _claimCallback(Uri uri, {required String channel}) {
    final state = _pendingState;
    if (state == null ||
        !_matchesRedirect(uri) ||
        uri.queryParameters['state'] != state) {
      return false;
    }
    _pendingState = null;
    AppLogger.instance.info(
      'oauthBridge',
      'callback received path=/callback channel=$channel',
    );
    final authorize = _embeddedAuthorize;
    if (authorize != null &&
        !uri.queryParameters.containsKey('error') &&
        uri.queryParameters['code']?.isNotEmpty == true) {
      _returnHomeController.add(authorize);
    }
    return true;
  }

  bool abandon(Uri? authorize) {
    if (authorize == null || !identical(authorize, _embeddedAuthorize)) {
      return false;
    }
    invalidate();
    return true;
  }

  void invalidate() {
    _launchGeneration++;
    _openingBrowser = null;
    _embeddedAuthorize = null;
    _pendingState = null;
  }

  @override
  Future<void> launch(Uri uri) async {
    invalidate();
    final generation = _launchGeneration;
    // The WebLoginScreen subscribes in initState right after its route is
    // pushed, so give it a short grace period before falling back to the
    // system browser. Falling back too eagerly would leave the embedded web
    // session out of sync with the OAuth account.
    for (var i = 0; i < 25 && !_launchController.hasListener; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      if (generation != _launchGeneration) return;
    }
    _pendingState = uri.queryParameters['state'];
    if (_launchController.hasListener) {
      _embeddedAuthorize = uri;
      AppLogger.instance.info(
        'oauthBridge',
        'authorize dispatched target=embedded listener=true path=${uri.path}',
      );
      _launchController.add(uri);
    } else {
      AppLogger.instance.warning(
        'oauthBridge',
        'authorize dispatched target=system listener=false path=${uri.path}',
      );
      await _fallback.launch(uri);
    }
  }

  Future<void> dispose() async {
    invalidate();
    await _launchController.close();
    await _callbackController.close();
    await _returnHomeController.close();
  }
}

/// DAKit 1.2.0 selects the first URI matching the redirect before it validates
/// state. Admit only the active launch (or matching persisted initial link)
/// to that selection. DAKit still validates and exchanges the admitted URI.
final class _NativeCallbacks implements InitialCallbackUriSource {
  const _NativeCallbacks(this.bridge, this.native, this.pendingStore);

  final WebViewOAuthBridge bridge;
  final InitialCallbackUriSource native;
  final PendingAuthorizationStore pendingStore;

  @override
  Stream<Uri> get uris {
    final beforeLaunch = bridge._launchGeneration;
    return native.uris.where((uri) {
      if (!WebViewOAuthBridge._matchesRedirect(uri)) return false;
      final launched = bridge._launchGeneration > beforeLaunch;
      // Distinguish OS delivery from transaction acceptance. Even rejected
      // probes must not reveal the URI, state, code or validation details.
      AppLogger.instance.info(
        'oauthBridge',
        'native redirect observed launched=$launched pending=${bridge._pendingState != null}',
      );
      return launched && bridge._claimCallback(uri, channel: 'native');
    });
  }

  @override
  Future<Uri?> initialUri() async {
    final generation = bridge._launchGeneration;
    final callback = await native.initialUri();
    if (callback == null ||
        !WebViewOAuthBridge._matchesRedirect(callback) ||
        bridge._launchGeneration != generation ||
        bridge._pendingState != null) {
      return null;
    }
    final pending = await pendingStore.read();
    if (bridge._launchGeneration != generation ||
        pending == null ||
        callback.queryParameters['state'] != pending.state) {
      return null;
    }
    return callback;
  }
}

final class _StreamCallbackSource implements CallbackUriSource {
  const _StreamCallbackSource(this._stream);

  final Stream<Uri> _stream;

  @override
  Stream<Uri> get uris => _stream;
}
