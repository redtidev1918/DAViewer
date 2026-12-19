import 'dart:async';

import 'package:dakit_api/dakit_api.dart'
    show PendingAuthorizationStore, PkceFlow;
import 'package:dakit_core/dakit_core.dart';

import '../diagnostics/app_logger.dart';

/// The login route owns the embedded authorization and its web session.
final class WebViewOAuthBridge implements ExternalUriLauncher {
  final StreamController<Uri> _launchController =
      StreamController<Uri>.broadcast();
  final StreamController<Uri> _callbackController =
      StreamController<Uri>.broadcast();
  final StreamController<Uri> _returnHomeController =
      StreamController<Uri>.broadcast();
  Uri? _embeddedAuthorize;
  String? _pendingState;
  int _launchGeneration = 0;

  bool ownsPendingAuthorization(Uri? authorize) =>
      authorize != null &&
      identical(authorize, _embeddedAuthorize) &&
      _pendingState?.isNotEmpty == true &&
      _callbackController.hasListener &&
      authorize.scheme == 'https' &&
      authorize.host == 'www.deviantart.com' &&
      authorize.port == 443 &&
      authorize.userInfo.isEmpty &&
      authorize.path == '/oauth2/authorize';

  /// Original SDK requests for the active login screen.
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
        !PkceFlow.matchesState(uri, state)) {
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
    _embeddedAuthorize = null;
    _pendingState = null;
  }

  @override
  Future<void> launch(Uri uri) async {
    invalidate();
    final generation = _launchGeneration;
    // The login route subscribes in initState. Allow it time to mount, but
    // never send an abandoned launch to a different browser profile.
    for (var i = 0; i < 25 && !_launchController.hasListener; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      if (generation != _launchGeneration) return;
    }
    if (!_launchController.hasListener) {
      throw const DAKitException(
        kind: DAKitFailureKind.cancelled,
        code: 'oauth.transaction.cancelled',
        message: 'The owning login screen is no longer active.',
      );
    }
    _pendingState = uri.queryParameters['state'];
    _embeddedAuthorize = uri;
    AppLogger.instance.info(
      'oauthBridge',
      'authorize dispatched target=login_screen listener=true path=${uri.path}',
    );
    _launchController.add(uri);
  }

  Future<void> dispose() async {
    invalidate();
    await _launchController.close();
    await _callbackController.close();
    await _returnHomeController.close();
  }
}

/// The SDK owns transaction validation and exchange. Use the same ownership
/// check before the login UI can claim a callback or navigate home.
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
        !PkceFlow.matchesState(callback, pending.state)) {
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
