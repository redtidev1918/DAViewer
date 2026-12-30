import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/auth/auth_state.dart';
import '../../core/auth/web_session_controller.dart';
import '../../core/auth/browser_session_observer.dart';
import '../../core/auth/web_session_refresher.dart'
    show webSessionRefresherProvider;
import '../../core/auth/web_session_platform.dart';
import '../../core/auth/web_session_status.dart';
import '../../core/auth/webview_oauth_bridge.dart';
import '../../core/diagnostics/app_logger.dart';

import '../../core/diagnostics/error_text.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/runtime/runtime_provider.dart';
import '../artwork/artwork_detail_providers.dart';

/// Hosts the embedded DeviantArt WebView.
///
/// This screen owns the deviantart.com web session. It is opened to let the
/// user sign in on the web (for the personalized `rfy/deviations` home feed)
/// and also receives DAKit OAuth authorize URLs so an existing web session can
/// complete OAuth without re-entering credentials.
final class WebLoginScreen extends ConsumerStatefulWidget {
  const WebLoginScreen({super.key});

  @override
  ConsumerState<WebLoginScreen> createState() => _WebLoginScreenState();
}

final class _WebLoginScreenState extends ConsumerState<WebLoginScreen> {
  static final Uri _loginUri = Uri.parse(
    'https://www.deviantart.com/users/login',
  );
  static final Uri _homeUri = Uri.parse('https://www.deviantart.com/');
  static final Uri _contentSettingsUri = Uri.parse(
    'https://www.deviantart.com/settings/browsing',
  );

  InAppWebViewController? _controller;
  InAppWebViewController? _popupController;
  int? _popupWindowId;
  BrowserSessionObserver? _sessionObserver;
  bool _homeNavigationRequested = false;
  late final WebSessionStatusController _sessionStatus;
  String? _interactiveRecoveryId;
  ModalRoute<dynamic>? _route;
  StreamSubscription<Uri>? _launchSub;
  StreamSubscription<Uri>? _returnHomeSub;
  late final WebViewOAuthBridge? _bridge;
  Uri? _authorizeUri;
  bool _homeAccessDenied = false;
  bool _socialSignInRejected = false;
  bool _verifyingWeb = false;
  bool _returningFromCallback = false;
  int _webViewGeneration = 0;
  bool _rendererGone = false;
  Uri? _mainFrameUrl;
  bool _awaitingWebView2RedirectAbort = false;
  bool _restartingAuthorization = false;
  bool _loading = true;
  bool _closeAfterReport = false;
  bool _finishRequested = false;
  bool _serverConfirmedWebSession = false;
  bool _webVerificationDeadlineExceeded = false;
  ({String app, String web})? _webAccountMismatch;
  bool _challengeBlocked = false;

  /// True between [_requestClose] and the single [_closeScreen] it dispatches.
  /// Together with [_closed] this keeps the automatic close paths
  /// (`login_completed`)
  /// and the manual Done button idempotent: exactly one navigation happens even
  /// when several of them fire in the same turn.
  bool _closePending = false;
  bool _closed = false;
  int _reportSeq = 0;
  int _navSeq = 0;
  String _navSource = 'initial';
  double _progress = 0;
  late final AuthController _authController;
  final Object _loginOwner = Object();
  WebViewEnvironment? _environment;
  bool _browserReady = false;
  bool _environmentFailed = false;
  String _closeReason = 'route_removed';
  Future<void> Function()? _failedNavigation;
  int _navigationOperation = 0;

  @override
  void initState() {
    super.initState();
    AppLogger.instance.info('webview', 'login screen created');
    _sessionStatus = ref.read(webSessionStatusProvider.notifier);
    unawaited(ref.read(webSessionRefresherProvider).yieldToVisible());
    _authController = ref.read(authControllerProvider.notifier);
    final bridge = _bridge = ref.read(runtimeProvider).webViewOAuthBridge;
    unawaited(_prepareBrowser());
    if (bridge != null) {
      _launchSub = bridge.launchRequests.listen((uri) {
        if (!mounted || _closed || _route?.isCurrent == false) {
          return;
        }
        setState(() {
          // An embedded retry still owns Refresh until WebView has actually
          // started the replacement navigation, or reported an error.
          if (_controller == null) {
            _restartingAuthorization = false;
          }
          _authorizeUri = uri;
          _returningFromCallback = false;
          _homeAccessDenied = false;
          _socialSignInRejected = false;
          _verifyingWeb = false;
          _webAccountMismatch = null;
        });
        _closeAuthorizationPopup();
        final controller = _controller;
        if (controller != null) {
          _loadAuthRequest(controller, uri);
        } else if (_environmentFailed || _rendererGone) {
          _recoverBrowser();
        }
      });
      _returnHomeSub = bridge.returnHomeRequests.listen((authorize) {
        if (!mounted ||
            _closed ||
            _route?.isActive == false ||
            !identical(_authorizeUri, authorize)) {
          return;
        }
        setState(() {
          _returningFromCallback = true;
          _socialSignInRejected = false;
        });
        _closeAuthorizationPopup();
        final controller = _controller;
        if (controller != null) _loadCallbackHome(controller);
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || _closed) return;
      _sessionStatus.beginInteractiveRecovery();
      _interactiveRecoveryId = _sessionStatus.recoveryId;
      final auth = ref.read(authControllerProvider);
      if (!auth.oauthSignedIn) {
        // A stale transaction from an earlier login visit must not block the
        // new one, otherwise OAuth stays signed out after a successful page.
        await _retryLogin();
        return;
      }
      final stillValid = await _authController.confirmOAuthSession();
      if (!stillValid && mounted) {
        await _retryLogin();
      }
    });
  }

  Future<void> _retryLogin() => _authController.retryLogin(
    owner: _loginOwner,
    isCurrent: () => mounted && !_closed && _route?.isCurrent != false,
  );

  Future<void> _prepareBrowser() async {
    await ref.read(webSessionControllerProvider.notifier).cookieMutations;
    if (!mounted || _closed) return;
    final manager = ref.read(runtimeProvider).webViewProxyManager;
    if (manager != null && manager.requiresEnvironment) {
      // Startup may have exhausted its time budget while WebView2 was still
      // starting. Passing a null ID here would create a second environment
      // with incompatible options in the same user data directory.
      final environment = await manager.prepare();
      if (!mounted || _closed) return;
      if (environment == null) {
        setState(() => _environmentFailed = true);
        return;
      }
      _environment = environment;
    }
    setState(() => _browserReady = true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    _abandonOAuth();
    _reportSeq++;
    _sessionObserver?.dispose();
    final recoveryId = _interactiveRecoveryId;
    if (recoveryId != null) {
      scheduleMicrotask(() {
        if (_sessionStatus.mounted && _sessionStatus.recoveryId == recoveryId) {
          _sessionStatus.endInteractiveRecovery();
        }
      });
    }
    unawaited(_launchSub?.cancel());
    unawaited(_returnHomeSub?.cancel());
    AppLogger.instance.info(
      'webview',
      'login screen disposed reason=$_closeReason',
    );
    super.dispose();
  }

  void _abandonOAuth() {
    if (_authorizeUri == null || _bridge?.abandon(_authorizeUri) == true) {
      unawaited(_authController.cancelLogin(owner: _loginOwner));
    }
    _authorizeUri = null;
  }

  // Android provides separate Dart wrappers for onWebViewCreated and for
  // later events. Both wrappers refer to the same platform controller.
  bool _ownsController(InAppWebViewController controller) =>
      mounted &&
      !_closed &&
      _route?.isActive != false &&
      identical(_controller?.platform, controller.platform);

  bool _ownsPopupController(InAppWebViewController controller) =>
      mounted &&
      !_closed &&
      _route?.isActive != false &&
      identical(_popupController?.platform, controller.platform);

  static bool _isOfficialSite(Uri? url) =>
      url != null &&
      url.scheme == 'https' &&
      url.host == _homeUri.host &&
      url.port == 443 &&
      url.userInfo.isEmpty;

  Future<void> _verifyWebSession() async {
    final controller = _controller;
    final auth = ref.read(authControllerProvider);
    if (controller == null ||
        !_ownsController(controller) ||
        _route?.isCurrent == false ||
        !auth.oauthSignedIn ||
        auth.account == null ||
        _verifyingWeb ||
        _serverConfirmedWebSession) {
      return;
    }
    // Keep the existing OAuth identity while the same embedded profile
    // establishes the separate website session required for recommendations.
    final mismatch = _webAccountMismatch;
    if (mismatch != null) {
      setState(() => _verifyingWeb = true);
      await ref.read(webSessionControllerProvider.notifier).cookieMutations;
      if (!_ownsController(controller)) return;
      final current = ref.read(authControllerProvider);
      if (_webAccountMismatch != mismatch ||
          _serverConfirmedWebSession ||
          !current.oauthSignedIn ||
          current.account?.id != auth.account?.id ||
          current.account?.username.toLowerCase() !=
              mismatch.app.toLowerCase()) {
        setState(() => _verifyingWeb = false);
        return;
      }
    }
    setState(() {
      _webAccountMismatch = null;
      _verifyingWeb = true;
      _homeAccessDenied = false;
      _authorizeUri = null;
      _returningFromCallback = false;
      _socialSignInRejected = false;
      _webVerificationDeadlineExceeded = false;
      _closeAfterReport = false;
      _reportSeq++;
    });
    _sessionObserver?.navigationStarted(loading: true);
    _sessionObserver?.restart();
    _loadUri(controller, _loginUri, source: 'web_session_login');
  }

  Future<void> _switchWebAccount() async {
    final mismatch = _webAccountMismatch;
    final auth = ref.read(authControllerProvider);
    if (mismatch == null ||
        !auth.oauthSignedIn ||
        auth.account?.username.toLowerCase() != mismatch.app.toLowerCase() ||
        _route?.isCurrent != true ||
        _restartingAuthorization) {
      return;
    }
    _sessionObserver?.dispose();
    setState(() {
      _reportSeq++;
      _authorizeUri = null;
      _webAccountMismatch = null;
      _verifyingWeb = false;
      _returningFromCallback = false;
      _serverConfirmedWebSession = false;
      _restartingAuthorization = true;
    });
    // This is an explicit user choice. Never attach the other account's
    // cookies to the existing OAuth session or silently replace its token.
    try {
      await _authController.logout();
      if (mounted && !_closed && _route?.isCurrent == true) {
        await _retryLogin();
      }
    } on Object catch (error) {
      AppLogger.instance.warning(
        'webview',
        'account switch failed errorType=${error.runtimeType}',
      );
      if (mounted && !_closed) {
        setState(() => _failedNavigation = _retryLogin);
      }
    } finally {
      if (mounted && !_closed && _restartingAuthorization) {
        setState(() => _restartingAuthorization = false);
      }
    }
  }

  Future<bool> _openAuthorizationPopup(
    InAppWebViewController controller,
    CreateWindowAction action,
  ) async {
    if (!_ownsController(controller) || _route?.isCurrent == false) {
      return false;
    }
    final pending = _authorizeUri != null && !_returningFromCallback;
    if (!pending && !ref.read(authControllerProvider).oauthSignedIn) {
      return false;
    }
    final url = action.request.url;
    AppLogger.instance.info(
      'webview',
      'authorization popup requested gesture=${action.hasGesture} ${_diagnosticLocation(url)}',
    );
    if (_popupWindowId != null ||
        !_isOfficialSite(_mainFrameUrl) ||
        action.hasGesture != true ||
        (url != null &&
            url.scheme != 'https' &&
            url.toString() != 'about:blank')) {
      return false;
    }
    AppLogger.instance.info(
      'webview',
      'authorization popup opened window=${action.windowId}',
    );
    setState(() => _popupWindowId = action.windowId);
    return true;
  }

  void _closeAuthorizationPopup() {
    if (_popupWindowId == null) return;
    AppLogger.instance.info(
      'webview',
      'authorization popup closed window=$_popupWindowId',
    );
    setState(() {
      _popupWindowId = null;
      _popupController = null;
    });
  }

  Widget _withAuthorizationPopup(Widget opener) {
    final windowId = _popupWindowId;
    return Stack(
      fit: StackFit.expand,
      children: [
        opener,
        if (windowId != null)
          InAppWebView(
            key: ValueKey('web-login-popup-$windowId'),
            webViewEnvironment: _environment,
            onPermissionRequest: webSessionPermissionHandler,
            // Attach the actual WebView window opened by the official page.
            // Loading its URL manually would discard window.opener.
            windowId: windowId,
            initialSettings: InAppWebViewSettings(
              javaScriptEnabled: true,
              // WebView2 must surface the same top-level redirect events
              // from the child as it does from the original window.
              useShouldOverrideUrlLoading:
                  defaultTargetPlatform != TargetPlatform.windows,
              useOnRenderProcessGone: Platform.isAndroid,
              regexToCancelSubFramesLoading: r'^dakit://oauth(?:[/?#].*)?$',
            ),
            onWebViewCreated: (controller) {
              if (mounted && !_closed && _popupWindowId == windowId) {
                _popupController = controller;
              }
            },
            shouldOverrideUrlLoading: _callbackPolicy,
            onLoadStart: (controller, url) {
              if (_ownsPopupController(controller)) {
                _handlePossibleOAuthCallback(controller, url);
              }
            },
            onUpdateVisitedHistory: (controller, url, _) {
              if (_ownsPopupController(controller)) {
                _handlePossibleOAuthCallback(controller, url);
              }
            },
            onLoadStop: (controller, url) {
              if (!_ownsPopupController(controller)) return;
              AppLogger.instance.info(
                'webview',
                'authorization popup load stop ${_diagnosticLocation(url)}',
              );
              if (url?.host == 'accounts.google.com' &&
                  url?.path == '/gsi/transform') {
                unawaited(_recordPopupOpener(controller));
              }
            },
            onCloseWindow: (controller) {
              if (_ownsPopupController(controller)) _closeAuthorizationPopup();
            },
            onRenderProcessGone: (controller, _) {
              if (_ownsPopupController(controller)) _closeAuthorizationPopup();
            },
          ),
      ],
    );
  }

  Future<void> _recordPopupOpener(InAppWebViewController controller) async {
    try {
      final present = await controller.evaluateJavascript(
        source: '!!window.opener',
      );
      if (!_ownsPopupController(controller)) return;
      AppLogger.instance.info(
        'webview',
        'Google return popup opener=${present is bool ? present : 'unknown'}',
      );
    } on Object catch (error) {
      if (_ownsPopupController(controller)) {
        AppLogger.instance.warning(
          'webview',
          'Google return popup opener unavailable errorType=${error.runtimeType}',
        );
      }
    }
  }

  void _loadAuthRequest(InAppWebViewController controller, Uri uri) {
    AppLogger.instance.info(
      'webview',
      'oauth authorize received path=${uri.path} controllerReady=true',
    );
    _navSource = 'oauth_bridge';
    _loadUri(controller, uri, source: 'oauth_authorize');
  }

  void _loadUri(
    InAppWebViewController controller,
    Uri uri, {
    required String source,
  }) {
    _mainFrameUrl = uri;
    unawaited(
      _navigate(
        () => controller.loadUrl(
          urlRequest: URLRequest(url: WebUri(uri.toString())),
        ),
        source: source,
      ),
    );
  }

  /// Detects the `dakit://oauth` OAuth callback on any navigation path and
  /// hands it to the bridge. Some redirect chains (server-side 30x, history
  /// restores) arrive through different hooks. Only the accepted callback may
  /// change navigation; all callback URLs stay inside the application.
  ///
  /// Returns true when the URI was an OAuth callback (the caller must cancel
  /// that navigation: the callback page has no reportable session state).
  bool _handlePossibleOAuthCallback(
    InAppWebViewController controller,
    Uri? uri,
  ) {
    if (uri == null || uri.scheme != 'dakit' || uri.host != 'oauth') {
      return false;
    }
    final authorize = _authorizeUri;
    if (authorize != null &&
        (_ownsController(controller) || _ownsPopupController(controller))) {
      final accepted = _bridge?.addCallback(uri, authorize: authorize);
      if (accepted != true) {
        AppLogger.instance.info('webview', 'embedded redirect not claimed');
      }
    }
    return true;
  }

  Future<NavigationActionPolicy> _callbackPolicy(
    InAppWebViewController controller,
    NavigationAction action,
  ) async {
    final uri = action.request.url;
    if (action.isForMainFrame == false &&
        uri?.scheme == 'dakit' &&
        uri?.host == 'oauth') {
      return NavigationActionPolicy.CANCEL;
    }
    return _handlePossibleOAuthCallback(controller, uri)
        ? NavigationActionPolicy.CANCEL
        : NavigationActionPolicy.ALLOW;
  }

  void _loadCallbackHome(InAppWebViewController controller) {
    _navSource = 'oauth_callback';
    _reportSeq++;
    _webVerificationDeadlineExceeded = false;
    _sessionObserver?.navigationStarted(loading: true);
    _sessionObserver?.restart();
    _loadUri(controller, _homeUri, source: 'oauth_callback_home');
  }

  Future<void> _navigate(
    Future<void> Function() action, {
    required String source,
  }) async {
    final operation = ++_navigationOperation;
    if (_failedNavigation != null) setState(() => _failedNavigation = null);
    try {
      await action();
    } on Object catch (error) {
      AppLogger.instance.warning(
        'webview',
        'navigation failed source=$source errorType=${error.runtimeType}',
      );
      if (mounted && !_closed && operation == _navigationOperation) {
        setState(() {
          _restartingAuthorization = false;
          _failedNavigation = action;
          _closeAfterReport = false;
        });
      }
    }
  }

  void _recoverBrowser() {
    if (_environmentFailed) {
      setState(() => _environmentFailed = false);
      unawaited(_prepareBrowser());
    } else if (_rendererGone) {
      setState(() => _rendererGone = false);
    }
  }

  void _refresh() {
    AppLogger.instance.info('webview', 'manual refresh requested');
    if (_restartingAuthorization) return;
    final auth = ref.read(authControllerProvider);
    final mismatch = _webAccountMismatch;
    if (auth.oauthSignedIn &&
        mismatch != null &&
        auth.account?.username.toLowerCase() == mismatch.app.toLowerCase()) {
      _verifyWebSession();
      return;
    }
    if (!auth.oauthSignedIn && auth.error != null && !auth.isLoggingIn) {
      // Expired forms and popup URLs belong to the previous PKCE request.
      // Let the new launch alone navigate or recreate the WebView.
      _closeAuthorizationPopup();
      _sessionObserver?.dispose();
      setState(() {
        _restartingAuthorization = true;
        _navigationOperation++;
        _reportSeq++;
        _authorizeUri = null;
        _mainFrameUrl = null;
        _failedNavigation = null;
        _awaitingWebView2RedirectAbort = false;
        _returningFromCallback = false;
        _homeAccessDenied = false;
        _homeNavigationRequested = false;
        _loading = false;
      });
      unawaited(
        _retryLogin().whenComplete(() {
          if (mounted && !_closed && _restartingAuthorization) {
            setState(() => _restartingAuthorization = false);
          }
        }),
      );
      return;
    }
    if (_popupController case final popup?) {
      unawaited(_navigate(popup.reload, source: 'oauth_popup_refresh'));
      return;
    }
    _navSource = 'manual_refresh';
    final retry = _failedNavigation;
    final controller = _controller;
    if (_environmentFailed || _rendererGone) {
      _recoverBrowser();
    } else if (controller != null && _returningFromCallback && retry != null) {
      _loadCallbackHome(controller);
    } else if (retry != null) {
      unawaited(_navigate(retry, source: 'manual_retry'));
    } else if (controller != null) {
      unawaited(_navigate(controller.reload, source: 'manual_refresh'));
    }
    if (auth.oauthSignedIn && auth.account == null) {
      unawaited(_authController.reloadAccount());
    }
  }

  // On a failed redirect WebView2 reports the previous document as Source.
  // Only offer recovery if this exact authorization is still current and
  // the native view has stopped. Never replay the preceding form or POST.
  Future<void> _checkWindowsAbort(
    InAppWebViewController controller,
    WebResourceRequest request,
  ) async {
    final authorize = _authorizeUri;
    final current = _mainFrameUrl;
    if (authorize == null ||
        !_isOfficialSite(current) ||
        current!.path != '/oauth2/authorize' ||
        current == request.url.uriValue ||
        !_isOfficialSite(request.url) ||
        request.isForMainFrame != true) {
      return;
    }
    final seq = _navSeq;
    final operation = _navigationOperation;
    bool pending() =>
        _ownsController(controller) &&
        _loading &&
        !_returningFromCallback &&
        _navSeq == seq &&
        operation == _navigationOperation &&
        identical(_authorizeUri, authorize) &&
        _bridge?.ownsPendingAuthorization(authorize) == true;
    if (!pending()) return;
    try {
      final source = await controller.getUrl();
      if (!pending() || source?.uriValue != request.url.uriValue) return;
      if (await controller.isLoading() || !pending()) return;
    } on Object {
      return;
    }
    AppLogger.instance.info(
      'webview',
      'authorization navigation stopped seq=$seq',
    );
    _reportSeq++;
    _sessionObserver?.dispose();
    setState(() {
      _restartingAuthorization = false;
      _loading = false;
      _failedNavigation = () => controller.loadUrl(
        urlRequest: URLRequest(url: WebUri(authorize.toString())),
      );
    });
  }

  void _recordLoadFailure(
    InAppWebViewController controller,
    WebResourceRequest request,
    String reason, {
    bool canRetry = true,
  }) {
    if (!_ownsController(controller)) return;
    final url = request.url.uriValue;
    final mainFrame = request.isForMainFrame == true;
    AppLogger.instance.warning(
      'webview',
      'load error mainFrame=$mainFrame seq=$_navSeq '
          '${_diagnosticLocation(url)} $reason',
    );
    if (!mainFrame || !canRetry || url != _mainFrameUrl) return;
    _navigationOperation++;
    _reportSeq++;
    _sessionObserver?.dispose();
    setState(() {
      _restartingAuthorization = false;
      _loading = false;
      _closeAfterReport = false;
      _failedNavigation = () =>
          controller.loadUrl(urlRequest: URLRequest(url: request.url));
    });
  }

  static String _diagnosticLocation(Uri? url) {
    final path = switch (url?.path) {
      '/' ||
      '/oauth2/authorize' ||
      '/users/login' ||
      '/join' ||
      '/join/oauth2' ||
      '/v3/signin/accountchooser' ||
      '/signin/oauth/v3/consent' ||
      '/ServiceLogin' ||
      '/InteractiveLogin' ||
      '/gsi/transform' ||
      '/v14.0/dialog/oauth' ||
      '/oauth/dialog/login.php' => url!.path,
      _ => '[other]',
    };
    return 'host=${url?.host ?? '<none>'} path=$path';
  }

  Future<void> _recordReturnDocument(
    InAppWebViewController controller,
    Uri? url,
  ) async {
    final sequence = _navSeq;
    try {
      final actual = (await controller.getUrl())?.uriValue;
      if (actual != url ||
          actual?.host != _homeUri.host ||
          actual?.scheme != _homeUri.scheme) {
        return;
      }
      final shape = await controller.evaluateJavascript(
        source: '''
        (function() {
          return [document.readyState, !!document.documentElement,
            !!document.title.trim(), !!document.body,
            !!(document.body && document.body.innerText.trim())].join(',');
        })()
      ''',
      );
      if (!_ownsController(controller) || sequence != _navSeq) return;
      final safeShape =
          shape is String &&
              RegExp(r'^(loading|interactive|complete)(,(true|false)){4}$')
                  .hasMatch(shape)
          ? shape
          : 'unavailable';
      AppLogger.instance.info(
        'webview',
        'return document seq=$sequence ${_diagnosticLocation(actual)} '
            'ready,dom,title,body,text=$safeShape',
      );
    } on Object catch (error) {
      if (_ownsController(controller) && sequence == _navSeq) {
        AppLogger.instance.warning(
          'webview',
          'return document unavailable seq=$sequence errorType=${error.runtimeType}',
        );
      }
    }
  }

  Future<void> _recordAndroidWebViewPackage() async {
    try {
      final package = await InAppWebViewController.getCurrentWebViewPackage();
      AppLogger.instance.info(
        'webview',
        'Android WebView package=${package?.packageName} version=${package?.versionName}',
      );
    } on Object catch (error) {
      AppLogger.instance.warning(
        'webview',
        'Android WebView package unavailable errorType=${error.runtimeType}',
      );
    }
  }

  /// Reads the web session (CSRF + login state + username) from the WebView
  /// page and reports it to the auth controller. The page must be read here
  /// because a plain HTTP client is rejected by deviantart.com's bot filter.
  Future<void> _reportWebSession(BrowserSessionEvidence page) async {
    final controller = _controller;
    if (controller == null) return;
    final seq = ++_reportSeq;
    try {
      if (page.blocked || page.challenge || page.loggedIn == false) {
        return;
      }
      final csrf = page.csrf;
      if (csrf.isEmpty) return;
      final sessionData = await ref.read(webSessionProvider).readData();
      if (!mounted || seq != _reportSeq) return;
      final username = page.username == 'anonymous' ? '' : page.username ?? '';
      if (username.isEmpty) {
        // Cookie is only a candidate: explicitly navigate to home once to
        // collect page identity, never treat Cookie + CSRF as confirmation.
        final url = await controller.getUrl();
        if (!mounted || seq != _reportSeq) return;
        if (!_returningFromCallback &&
            !_homeNavigationRequested &&
            sessionData?.username.isNotEmpty == true &&
            url?.host == 'www.deviantart.com' &&
            url!.path.startsWith('/users/login')) {
          _homeNavigationRequested = true;
          _loadUri(controller, _homeUri, source: 'web_identity_home');
        }
        return;
      }
      final auth = ref.read(authControllerProvider);
      final account = auth.account;
      if (!auth.oauthSignedIn || account == null || account.username.isEmpty) {
        return;
      }
      final matchesOAuth =
          account.username.toLowerCase() == username.toLowerCase();
      bool stillOwnsReport() {
        if (!_ownsController(controller) || seq != _reportSeq) return false;
        final current = ref.read(authControllerProvider);
        return current.oauthSignedIn &&
            current.account?.id == account.id &&
            current.account?.username.toLowerCase() ==
                account.username.toLowerCase();
      }

      // Native WebView callbacks can report the same document more than once.
      // Do not clear the same mismatched session again while awaiting a choice.
      if (!matchesOAuth &&
          _webAccountMismatch == (app: account.username, web: username)) {
        return;
      }
      final cookies = sessionData?.cookies;
      if (matchesOAuth &&
          (cookies == null ||
              !isValidCookieSnapshot(cookies: cookies, username: username))) {
        _sessionObserver?.retryEvidence();
        return;
      }
      Future<void> report() => ref
          .read(webSessionControllerProvider.notifier)
          .report(
            csrf: csrf,
            username: username,
            capturedCookies: cookies,
            isCurrent: stillOwnsReport,
          );
      if (!stillOwnsReport()) return;
      if (!matchesOAuth) {
        // Reject the other identity immediately. Let the native cleanup queue
        // settle behind the choice, not in front of the user's explanation.
        final cleanup = report();
        _sessionObserver?.dispose();
        AppLogger.instance.info(
          'webview',
          'website identity does not match the authorized account',
        );
        setState(() {
          _webAccountMismatch = (app: account.username, web: username);
          _verifyingWeb = false;
          _closeAfterReport = false;
          _finishRequested = false;
        });
        try {
          await cleanup;
        } on Object catch (error) {
          AppLogger.instance.warning(
            'webview',
            'mismatched session cleanup failed errorType=${error.runtimeType}',
          );
        }
        return;
      }
      await report();
      if (!stillOwnsReport()) return;
      if (!shouldCloseWebLoginAfterWebSession(
        oauthUsername: ref.read(authControllerProvider).account?.username,
        pageUsername: username,
        reportedUsername: ref.read(webSessionControllerProvider).username,
      )) {
        return;
      }
      _serverConfirmedWebSession = true;
      _sessionStatus.markHealthy(serverUsername: username);
      _sessionObserver?.dispose();
      ref.read(artworkSessionRecoveryProvider)();
      AppLogger.instance.info('webview', 'signed-in web session persisted');
      _closeAfterReport = false;
      _requestClose(reason: 'login_completed');
    } on Object catch (error) {
      if (mounted && seq == _reportSeq) _sessionObserver?.retryEvidence();
      AppLogger.instance.warning(
        'webview',
        'session report failed errorType=${error.runtimeType} stale=${!mounted || seq != _reportSeq}',
      );
    }
  }

  /// Detects DeviantArt's WAF lockout page and surfaces an in-app hint instead
  /// of letting the user stare at a blank page or refresh into more attempts.
  Future<void> _detectChallenge(InAppWebViewController controller) async {
    final sequence = _navSeq;
    try {
      final raw = await controller.evaluateJavascript(
        source: "document.body ? document.body.innerText : ''",
      );
      if (!_ownsController(controller) || sequence != _navSeq) return;
      final blocked =
          raw is String && raw.contains('Max challenge attempts exceeded');
      if (blocked) {
        AppLogger.instance.warning('webview', 'challenge page detected');
        ref.read(webSessionStatusProvider.notifier).markLocked();
      } else {
        AppLogger.instance.info('webview', 'challenge check passed');
      }
      if (mounted && _challengeBlocked != blocked) {
        setState(() => _challengeBlocked = blocked);
      }
    } on Object {
      // Best effort; the challenge state is refreshed on the next load.
    }
  }

  // Windows R6: Done between NavigationStarting and the asynchronous
  // identity/cookie report used to dispose the only observer. Keep the
  // existing bounded observation alive, without forcing a reload or sample.
  bool get _checkingHome =>
      defaultTargetPlatform == TargetPlatform.windows &&
      _isOfficialSite(_mainFrameUrl) &&
      _mainFrameUrl!.path == '/' &&
      (_returningFromCallback ||
          ref.read(authControllerProvider).oauthSignedIn) &&
      _sessionObserver?.isDisposed == false &&
      !_serverConfirmedWebSession &&
      !_homeAccessDenied &&
      !_webVerificationDeadlineExceeded &&
      !_rendererGone &&
      !_environmentFailed &&
      !_challengeBlocked &&
      _failedNavigation == null;

  void _onDone() {
    if (_checkingHome) {
      if (!_finishRequested) setState(() => _finishRequested = true);
      return;
    }
    _requestClose(reason: 'manual_done');
  }

  /// Requests the single close of this screen. Every automatic path and the
  /// manual Done button funnel through here so the navigation is idempotent.
  ///
  /// A bare [WidgetsBinding.addPostFrameCallback] is NOT a reliable way to
  /// close from an asynchronous session report: post-frame callbacks never
  /// request a frame themselves. The report that confirms the web session
  /// completes while the app is idle (no animation, no pending rebuild), so the
  /// queued callback stays stranded until some unrelated user gesture happens to
  /// produce the next frame. Production logs show exactly that: the screen
  /// logged "server confirmed web session" at 13:38:23 but only closed at
  /// 13:38:39 as `manual_done`, immediately followed by the stranded
  /// `login_completed` callback firing on the frame the user's tap created.
  ///
  /// The close is therefore dispatched immediately, except when the scheduler
  /// is mid-frame (a frame is actively running, so navigating would either
  /// assert or land in the `postFrameCallbacks` phase where a freshly added
  /// callback is only served by a *later* frame). In those phases the current
  /// frame guarantees the post-frame callback runs.
  void _requestClose({required String reason}) {
    if (!mounted || _closed || _closePending) return;
    _closePending = true;
    final phase = SchedulerBinding.instance.schedulerPhase;
    final insideFrame =
        phase == SchedulerPhase.transientCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks ||
        phase == SchedulerPhase.persistentCallbacks;
    if (!insideFrame) {
      _closePending = false;
      _closeScreen(reason: reason);
      return;
    }
    AppLogger.instance.info(
      'webview',
      'login close deferred to frame end reason=$reason phase=${phase.name}',
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _closePending = false;
      _closeScreen(reason: reason);
    });
  }

  /// Pops back to the screen the login came from. When the login screen IS the
  /// root route (first run reached it via the splash redirect), popping would
  /// leave an empty navigator and a black screen — go Home instead.
  ///
  /// Guarded by [_closed] so a late automatic close racing the manual one can
  /// never pop a second route or move an already-closed screen.
  void _closeScreen({String reason = 'manual_done'}) {
    if (!mounted || _closed) return;
    _closed = true;
    _abandonOAuth();
    _closeReason = reason;
    AppLogger.instance.info('webview', 'login screen closing reason=$reason');
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      context.go('/');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = strings(ref.watch(appLanguageProvider));
    final theme = Theme.of(context);
    final auth = ref.watch(authControllerProvider);
    final mismatch = _webAccountMismatch;
    final showMismatch =
        auth.oauthSignedIn &&
        mismatch != null &&
        auth.account?.username.toLowerCase() == mismatch.app.toLowerCase();
    final android = defaultTargetPlatform == TargetPlatform.android;
    final authorizationFailed = !auth.oauthSignedIn && auth.error != null;
    final supportsWebVerification =
        android || defaultTargetPlatform == TargetPlatform.windows;
    final platformKey = android ? 'android' : 'windows';
    final finishing =
        _finishRequested && _checkingHome && _popupWindowId == null;
    final offerWebLogin =
        supportsWebVerification &&
        !_environmentFailed &&
        _controller != null &&
        auth.oauthSignedIn &&
        auth.account != null &&
        !_serverConfirmedWebSession &&
        !_verifyingWeb &&
        !_rendererGone &&
        _popupWindowId == null &&
        (_authorizeUri == null ||
            _homeAccessDenied ||
            _webVerificationDeadlineExceeded);

    // When OAuth finishes, close only after the deviantart home page reports
    // the real web session (onLoadStop + _reportWebSession). Closing on a fixed
    // timer could pop before the home page loads and leave the web session
    // recorded as signed-out.
    ref.listen<AuthState>(authControllerProvider, (previous, next) {
      if ((previous?.status != AuthStatus.signedIn ||
              previous?.account == null ||
              previous?.account?.id != next.account?.id ||
              previous?.account?.username.toLowerCase() !=
                  next.account?.username.toLowerCase()) &&
          next.status == AuthStatus.signedIn &&
          next.account != null &&
          mounted &&
          !_closed) {
        if (!_homeAccessDenied &&
            _failedNavigation == null &&
            !_rendererGone &&
            !_environmentFailed) {
          _webAccountMismatch = null;
          _closeAfterReport = true;
          // A signed-in page may arrive before /whoami. Its earlier report is
          // correctly rejected by the logout fence; resample the current
          // document once the OAuth identity is known instead of waiting for
          // a navigation or changed evidence that may never occur.
          final observer = _sessionObserver;
          _webVerificationDeadlineExceeded = false;
          _reportSeq++;
          observer?.navigationStarted();
          if (observer?.isDisposed == true) {
            observer?.restart();
          } else {
            unawaited(observer?.sample());
          }
        }
      }
    });

    final appBar = AppBar(
      title: Text(s.signInWelcomeTitle),
      actions: <Widget>[
        IconButton(
          tooltip: s.refresh,
          onPressed: _refresh,
          icon: const Icon(Icons.refresh),
        ),
        // Settings, proxy, diagnostics, updates, and About must stay
        // reachable even when sign-in is broken (documented recovery route).
        IconButton(
          tooltip: s.settings,
          onPressed: () => context.push('/settings'),
          icon: const Icon(Icons.settings_outlined),
        ),
        IconButton(
          tooltip: s.contentSettings,
          onPressed: () => launchUrl(
            _contentSettingsUri,
            mode: LaunchMode.externalApplication,
          ),
          icon: const Icon(Icons.visibility_outlined),
        ),
        IconButton(
          tooltip: s.done,
          // Shares the idempotent close path: if the automatic close already
          // fired (or is about to), this tap must not pop a second route.
          onPressed: _popupWindowId == null
              ? _onDone
              : _closeAuthorizationPopup,
          icon: Icon(_popupWindowId == null ? Icons.check : Icons.close),
        ),
      ],
      bottom: _loading && !_environmentFailed && !authorizationFailed
          ? PreferredSize(
              preferredSize: const Size.fromHeight(3),
              child: LinearProgressIndicator(
                minHeight: 3,
                value: _progress > 0 && _progress < 1 ? _progress : null,
              ),
            )
          : null,
    );
    return Scaffold(
      // With the manifest's adjustResize the Android window already shrinks
      // when the soft keyboard opens; letting Flutter shrink the body again
      // triggers a second WebView layout pass and visibly drops frames.
      resizeToAvoidBottomInset: false,
      appBar: appBar,
      body: Column(
        children: <Widget>[
          if (_challengeBlocked)
            _LoginChallengeBanner(
              message: s.webLoginChallengeExceeded,
              refreshLabel: s.refresh,
              onRefresh: _refresh,
            ),
          if (_environmentFailed)
            _LoginErrorBanner(message: s.loginWebView2Unavailable),
          if (!authorizationFailed &&
              (_failedNavigation != null || _rendererGone))
            _LoginErrorBanner(message: s.loginBrowserOpenFailed),
          if (_closeAfterReport && !offerWebLogin && !finishing)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(s.syncingAfterLogin),
            ),
          if (!_homeAccessDenied &&
              _webVerificationDeadlineExceeded &&
              auth.oauthSignedIn &&
              auth.account != null)
            _LoginErrorBanner(
              message: '${s.loginSuccess} ${s.recommendedSessionUnverified}',
            ),
          if (auth.error != null)
            _LoginErrorBanner(
              message: auth.oauthSignedIn && auth.error is TimeoutException
                  ? s.loginAccountTimeout
                  : friendlyLoginErrorMessage(auth.error!, s),
            ),
          if (mismatch != null && showMismatch)
            _VerificationHint(
              key: const ValueKey('web-session-account-mismatch'),
              message: s.webSessionAccountMismatch(mismatch.app, mismatch.web),
              choices: [
                TextButton(
                  key: const ValueKey('web-session-retry-account'),
                  onPressed: _verifyWebSession,
                  child: Text(s.webSessionKeepAccount(mismatch.app)),
                ),
                TextButton(
                  key: const ValueKey('web-session-switch-account'),
                  onPressed: _switchWebAccount,
                  child: Text(s.webSessionSwitchAccount),
                ),
                TextButton(
                  key: const ValueKey('web-session-not-now'),
                  onPressed: () =>
                      _requestClose(reason: 'account_choice_later'),
                  child: Text(s.webSessionNotNow),
                ),
              ],
            )
          else if (finishing)
            _VerificationHint(
              message: s.syncingAfterLogin,
              action: TextButton(
                onPressed: () => _requestClose(reason: 'leave_pending'),
                child: Text(s.leaveBeforeVerification),
              ),
            )
          else if (offerWebLogin)
            _VerificationHint(
              key: _homeAccessDenied
                  ? const ValueKey('web-session-home-403')
                  : null,
              message: _homeAccessDenied
                  ? s.recommendationsHomeDenied
                  : s.verifyWebSessionHint,
              action: TextButton(
                key: ValueKey('$platformKey-verify-web'),
                onPressed: _verifyWebSession,
                child: Text(s.verifyWebSession),
              ),
            )
          else if (_socialSignInRejected)
            _LoginErrorBanner(message: s.socialSignInRejected)
          else if (!auth.oauthSignedIn && !authorizationFailed)
            _VerificationHint(
              message: supportsWebVerification
                  ? s.googleLoginWarning
                  : s.verificationHint,
            ),
          Expanded(
            // Keep recovery controls reachable even over a stalled popup.
            child: _withAuthorizationPopup(
              ColoredBox(
                color: theme.scaffoldBackgroundColor,
                child: _rendererGone || _environmentFailed
                    ? const SizedBox.expand()
                    : !_browserReady
                    ? const Center(child: CircularProgressIndicator())
                    : InAppWebView(
                        // A stable key keeps one WebView/controller across sibling
                        // banner insertions. Without it, showing the challenge or
                        // verification hint would shift child slots and recreate
                        // the WebView, which reloads deviantart.com and can feed a
                        // challenge into an automatic reload loop.
                        key: ValueKey('web-login-webview-$_webViewGeneration'),
                        webViewEnvironment: _environment,
                        onPermissionRequest: webSessionPermissionHandler,
                        initialUrlRequest: _authorizeUri == null
                            ? URLRequest(
                                url: WebUri(
                                  (auth.oauthSignedIn && !_verifyingWeb
                                          ? _homeUri
                                          : _loginUri)
                                      .toString(),
                                ),
                              )
                            : null,
                        initialSettings: InAppWebViewSettings(
                          javaScriptEnabled: true,
                          // The Windows plugin sources onLoadStart from
                          // NavigationStarting only when Fetch interception
                          // is off. A 302 to dakit: can bypass Fetch entirely.
                          // Don't serve a document for this scheme or store
                          // the redirect (including its code) in history.
                          useShouldOverrideUrlLoading:
                              defaultTargetPlatform != TargetPlatform.windows,
                          useOnRenderProcessGone: Platform.isAndroid,
                          supportMultipleWindows:
                              defaultTargetPlatform == TargetPlatform.android,
                          regexToCancelSubFramesLoading:
                              r'^dakit://oauth(?:[/?#].*)?$',
                          // Android must present its real WebView UA: forcing a
                          // desktop Chrome UA on Android makes PerimeterX treat the
                          // WebView as an emulated browser and loop the login page
                          // into a challenge lock. Desktop keeps the desktop UA.
                          userAgent: webLoginUserAgent(
                            isAndroid: Platform.isAndroid,
                          ),
                          // Keep the WebView opaque: transparentBackground forces software
                          // compositing on Android, which causes severe jank when the soft
                          // keyboard resizes the surface.
                        ),
                        onWebViewCreated: (controller) {
                          if (!mounted || _closed) return;
                          AppLogger.instance.info(
                            'webview',
                            'controller created generation=$_webViewGeneration',
                          );
                          if (Platform.isAndroid && _webViewGeneration == 0) {
                            unawaited(_recordAndroidWebViewPackage());
                          }
                          _reportSeq++;
                          _navigationOperation++;
                          _sessionObserver?.dispose();
                          _controller = controller;
                          _sessionObserver = BrowserSessionObserver(
                            read: () => readBrowserSessionEvidence(
                              getUrl: () async =>
                                  (await controller.getUrl())?.uriValue,
                              evaluate: () => controller.evaluateJavascript(
                                source: browserSessionEvidenceScript,
                              ),
                              getHtml: controller.getHtml,
                            ),
                            onEvidence: (page, navigationSequence) {
                              if (!_ownsController(controller)) return;
                              AppLogger.instance.info(
                                'webview',
                                'browser recoveryId=${_sessionStatus.recoveryId} host=visible classification=${page.classification} identitySource=${page.identitySource} csrfPresent=${page.csrf.isNotEmpty} document=${navigationSequence.committedDocument} epoch=${navigationSequence.invalidation}',
                              );
                              if (page.blocked) {
                                _sessionStatus.markLocked();
                                setState(() => _challengeBlocked = true);
                                return;
                              }
                              unawaited(_reportWebSession(page));
                            },
                            onDeadline: () {
                              AppLogger.instance.info(
                                'webview',
                                'browser recoveryId=${_sessionStatus.recoveryId} host=visible completed reason=deadline',
                              );
                              if (!_ownsController(controller) ||
                                  _serverConfirmedWebSession) {
                                return;
                              }
                              // Fence reports already awaiting a native read.
                              // OAuth success remains valid, but the missing
                              // Web identity is a recoverable verification
                              // failure, not an endless success overlay.
                              _reportSeq++;
                              setState(() {
                                _closeAfterReport = false;
                                _webVerificationDeadlineExceeded = true;
                              });
                            },
                          );
                          final authorize = _authorizeUri;
                          if (_returningFromCallback) {
                            _loadCallbackHome(controller);
                          } else if (authorize != null) {
                            _sessionObserver?.navigationStarted(loading: true);
                            _sessionObserver?.start();
                            _loadAuthRequest(controller, authorize);
                          } else {
                            _sessionObserver?.start();
                          }
                        },
                        shouldOverrideUrlLoading: _callbackPolicy,
                        // The Windows plugin handles NewWindowRequested even
                        // without Android's supportMultipleWindows setting.
                        // Without this callback it navigates the opener.
                        onCreateWindow:
                            defaultTargetPlatform == TargetPlatform.android ||
                                defaultTargetPlatform == TargetPlatform.windows
                            ? _openAuthorizationPopup
                            : null,
                        onLoadStart: (controller, url) {
                          if (!_ownsController(controller)) return;
                          if (_handlePossibleOAuthCallback(controller, url)) {
                            _awaitingWebView2RedirectAbort =
                                defaultTargetPlatform == TargetPlatform.windows;
                            return;
                          }
                          _awaitingWebView2RedirectAbort = false;
                          _restartingAuthorization = false;
                          if (defaultTargetPlatform == TargetPlatform.windows) {
                            _navigationOperation++;
                            _failedNavigation = null;
                          }
                          _socialSignInRejected = false;
                          _homeAccessDenied = false;
                          _reportSeq++;
                          _mainFrameUrl = url?.uriValue;
                          if (!_isOfficialSite(url) || url?.path != '/') {
                            _finishRequested = false;
                          }
                          _sessionObserver?.navigationStarted(loading: true);
                          if (_sessionObserver?.isDisposed == true &&
                              url?.host == _homeUri.host &&
                              !_serverConfirmedWebSession) {
                            _webVerificationDeadlineExceeded = false;
                            _sessionObserver?.restart();
                          }
                          _navSeq += 1;
                          AppLogger.instance.info(
                            'webview',
                            'nav seq=$_navSeq event=load_start '
                                'source=$_navSource ${_diagnosticLocation(url)}',
                          );
                          // Any later load with no app action is a server redirect
                          // (for example PerimeterX looping /users/login).
                          _navSource = 'server_redirect';
                          if (mounted) setState(() => _loading = true);
                        },
                        onLoadStop: (controller, url) {
                          if (!_ownsController(controller) ||
                              _homeAccessDenied ||
                              url?.scheme == 'dakit' ||
                              _failedNavigation != null) {
                            return;
                          }
                          // A late stop from authorize cannot commit the next
                          // document or hide its progress indicator.
                          if (defaultTargetPlatform == TargetPlatform.windows &&
                              url?.path == '/oauth2/authorize' &&
                              url?.uriValue != _mainFrameUrl) {
                            return;
                          }
                          if (_returningFromCallback &&
                              url?.host != _homeUri.host) {
                            return;
                          }
                          _sessionObserver?.navigationCommitted();
                          AppLogger.instance.info(
                            'webview',
                            'load stop ${_diagnosticLocation(url)}',
                          );
                          if (_returningFromCallback) {
                            unawaited(_recordReturnDocument(controller, url));
                          }
                          if (mounted) setState(() => _loading = false);
                          // Report from any deviantart.com page. A sequence counter makes
                          // the latest page win, so an earlier anonymous page (login) cannot
                          // overwrite a later signed-in page (home).
                          final uri = url;
                          if (uri != null && uri.host == 'www.deviantart.com') {
                            unawaited(_detectChallenge(controller));
                            if (_sessionObserver?.isDisposed == true &&
                                !_serverConfirmedWebSession) {
                              if (mounted) {
                                setState(
                                  () =>
                                      _webVerificationDeadlineExceeded = false,
                                );
                              }
                              _sessionObserver?.restart();
                            } else {
                              unawaited(_sessionObserver?.sample());
                            }
                          }
                        },
                        onUpdateVisitedHistory: (controller, url, isReload) {
                          if (!_ownsController(controller)) return;
                          if (_handlePossibleOAuthCallback(controller, url)) {
                            return;
                          }
                          _reportSeq++;
                          _sessionObserver?.navigationStarted();
                          if (_sessionObserver?.isDisposed == true &&
                              url?.host == _homeUri.host &&
                              _failedNavigation == null &&
                              !_serverConfirmedWebSession) {
                            if (mounted) {
                              setState(
                                () => _webVerificationDeadlineExceeded = false,
                              );
                            }
                            _sessionObserver?.restart();
                          } else {
                            unawaited(_sessionObserver?.sample());
                          }
                        },
                        onPageCommitVisible: (controller, url) {
                          if (!_ownsController(controller)) return;
                          AppLogger.instance.info(
                            'webview',
                            'commit visible seq=$_navSeq ${_diagnosticLocation(url)}',
                          );
                        },
                        onReceivedError: (controller, request, error) {
                          // An unserved custom scheme finishes with status 9.
                          // The plugin reports the prior HTTP document as the
                          // source. Never turn that into a retry of authorize.
                          if (_awaitingWebView2RedirectAbort &&
                              _ownsController(controller) &&
                              request.isForMainFrame == true) {
                            _awaitingWebView2RedirectAbort = false;
                            if (error.type ==
                                WebResourceErrorType.CONNECTION_ABORTED) {
                              return;
                            }
                          }
                          final chromium = RegExp(r'\bnet::ERR_[A-Z0-9_]+\b')
                              .firstMatch(error.description)
                              ?.group(0);
                          _recordLoadFailure(
                            controller,
                            request,
                            'type=${error.type} chromium=${chromium ?? '<none>'}',
                          );
                          if (defaultTargetPlatform == TargetPlatform.windows &&
                              error.type ==
                                  WebResourceErrorType.CONNECTION_ABORTED) {
                            unawaited(_checkWindowsAbort(controller, request));
                          }
                        },
                        onReceivedHttpError: (controller, request, response) {
                          final status = response.statusCode;
                          // WebView2 can report an HTTP error without a load
                          // stop. Keep the document visible and allow a user
                          // action to recover just the website session.
                          if (status == 403 &&
                              request.isForMainFrame == true &&
                              _ownsController(controller) &&
                              _isOfficialSite(request.url) &&
                              request.url.path == '/' &&
                              request.url.uriValue == _mainFrameUrl &&
                              (_returningFromCallback ||
                                  ref
                                      .read(authControllerProvider)
                                      .oauthSignedIn)) {
                            _reportSeq++;
                            _sessionObserver?.dispose();
                            setState(() {
                              _loading = false;
                              _restartingAuthorization = false;
                              _closeAfterReport = false;
                              _homeAccessDenied = true;
                              _verifyingWeb = false;
                              _webVerificationDeadlineExceeded = false;
                            });
                          }
                          // REG-030: this specific subresource is the social
                          // sign-in XHR. A generic 403 may be an interactive
                          // challenge and must remain on the original page.
                          if (android &&
                              status == 403 &&
                              request.isForMainFrame == false &&
                              _ownsController(controller) &&
                              _isOfficialSite(_mainFrameUrl) &&
                              _isOfficialSite(request.url) &&
                              request.url.path ==
                                  '/_puppy/dasignupsignin/signin_social' &&
                              !_returningFromCallback &&
                              !_socialSignInRejected) {
                            AppLogger.instance.info(
                              'webview',
                              'social sign-in rejected http=403',
                            );
                            setState(() => _socialSignInRejected = true);
                          }
                          _recordLoadFailure(
                            controller,
                            request,
                            'http=$status',
                            canRetry:
                                status != 403 && status != 429 && status != 503,
                          );
                        },
                        onRenderProcessGone: (controller, detail) {
                          if (!_ownsController(controller)) return;
                          _closeAuthorizationPopup();
                          AppLogger.instance.warning(
                            'webview',
                            'renderer gone generation=$_webViewGeneration crashed=${detail.didCrash}',
                          );
                          _controller = null;
                          _reportSeq++;
                          _navigationOperation++;
                          _sessionObserver?.dispose();
                          setState(() {
                            _webViewGeneration++;
                            _restartingAuthorization = false;
                            _rendererGone = true;
                            _failedNavigation = null;
                            _closeAfterReport = false;
                            _loading = false;
                          });
                        },
                        onProgressChanged: (controller, progress) {
                          // Only rebuild while the loading bar is visible, and only on a
                          // meaningful change, so progress ticks don't churn the tree while
                          // the soft keyboard is animating.
                          if (!_ownsController(controller) || !_loading) return;
                          final next = (progress / 100)
                              .clamp(0.0, 1.0)
                              .toDouble();
                          if ((next - _progress).abs() < 0.02) return;
                          setState(() => _progress = next);
                        },
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Confirms the server-rendered account still owns both credentials after the
/// Cookie snapshot has been saved.
bool shouldCloseWebLoginAfterWebSession({
  required String? oauthUsername,
  required String pageUsername,
  required String reportedUsername,
}) {
  return pageUsername.isNotEmpty &&
      reportedUsername == pageUsername &&
      oauthUsername?.toLowerCase() == pageUsername.toLowerCase();
}

/// A slim hint shown while sign-in is in progress. It sets expectations for
/// DeviantArt's human-verification challenges without trying to detect them
/// through brittle DOM inspection.
final class _LoginChallengeBanner extends StatelessWidget {
  const _LoginChallengeBanner({
    required this.message,
    required this.refreshLabel,
    required this.onRefresh,
  });

  final String message;
  final String refreshLabel;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: <Widget>[
            Icon(
              Icons.gpp_bad_outlined,
              size: 16,
              color: scheme.onErrorContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: scheme.onErrorContainer),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(onPressed: onRefresh, child: Text(refreshLabel)),
          ],
        ),
      ),
    );
  }
}

final class _VerificationHint extends StatelessWidget {
  const _VerificationHint({
    super.key,
    required this.message,
    this.action,
    this.choices = const [],
  });

  final String message;
  final Widget? action;
  final List<Widget> choices;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hint = Row(
      children: <Widget>[
        Icon(Icons.shield_outlined, size: 16, color: scheme.onSurfaceVariant),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        ?action,
      ],
    );
    return Material(
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: choices.isEmpty
            ? hint
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  hint,
                  Wrap(children: choices),
                ],
              ),
      ),
    );
  }
}

/// A visible error banner shown when the OAuth part of sign-in fails, so a
/// page that logged the user into the web session but failed the token
/// exchange is not silently reported as success.
final class _LoginErrorBanner extends StatelessWidget {
  const _LoginErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(Icons.error_outline, size: 18, color: scheme.onErrorContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: scheme.onErrorContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
