import 'dart:async';

import 'package:dakit_flutter/dakit_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../diagnostics/app_logger.dart';
import '../l10n/app_strings.dart';
import '../runtime/app_runtime.dart';
import '../runtime/runtime_provider.dart';
import '../settings/app_preferences.dart';
import 'auth_state.dart';
import 'login_observation.dart';
import 'web_session_controller.dart';

final authControllerProvider = StateNotifierProvider<AuthController, AuthState>(
  (ref) => AuthController(ref),
);

/// Only the absence/revocation of credentials is allowed to force sign-out.
/// Network, upstream and Keychain failures are recoverable and must not turn a
/// temporarily unreachable persisted session into a destructive first-run
/// experience.
bool shouldPreserveSessionAfterRestoreFailure(Object error) {
  if (error is TimeoutException) return true;
  if (error is! DAKitException) return true;
  return !isDefinitiveCredentialFailure(error);
}

/// A recorded explicit logout must never be undone by a leftover secure-storage
/// token. Unknown/missing evidence keeps the legacy token-restore path so a
/// first install or an unreadable preferences file does not sign a user out.
bool shouldRestoreOAuthSessionAfterEvidence(OAuthSessionEvidence evidence) =>
    evidence != OAuthSessionEvidence.signedOut;

/// DeviantArt has returned both RFC `invalid_grant` and the non-standard
/// `invalid_request: The refresh_token is invalid` for a revoked refresh token.
/// Treat both as definitive so cold start cannot preserve a fake signed-in
/// state and retry every Home request indefinitely. The legacy shape remains
/// here even after DAKit normalization so upgrades from an older SDK are safe.
bool isDefinitiveCredentialFailure(DAKitException error) {
  if (error.code == 'oauth.session.missing' ||
      error.code == 'oauth.refresh.missing' ||
      error.code == 'oauth.refresh.invalid' ||
      error.code.contains('invalid_grant')) {
    return true;
  }
  if (error.kind != DAKitFailureKind.authentication ||
      error.code != 'oauth.provider.invalid_request') {
    return false;
  }
  final description =
      '${error.details['provider_description'] ?? error.message}'
          .replaceAll('_', ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .toLowerCase();
  return description.contains('refresh token') &&
      (description.contains('invalid') || description.contains('revoked'));
}

/// Owns the app's single user sign-in lifecycle. Hidden public browser state is
/// managed separately by [WebSessionController] and is never authentication.
final class AuthController extends StateNotifier<AuthState> {
  AuthController(this._ref)
    : super(const AuthState(status: AuthStatus.unknown)) {
    _sessionInvalidationSubscription = _ref
        .read(runtimeProvider)
        .oauth
        ?.session
        .invalidations
        .listen((error) => unawaited(_handleSessionInvalidation(error)));
  }

  final Ref _ref;
  StreamSubscription<DAKitException>? _sessionInvalidationSubscription;
  bool _initializing = false;
  bool _loggingIn = false;
  int _authEpoch = 0;
  Future<void>? _loginOperation;
  Object? _loginOwner;
  Future<void>? _accountLoad;
  Future<void>? _manualCheck;
  DateTime? _lastManualCheck;
  LoginObservationController get _observation =>
      _ref.read(loginObservationProvider(LoginChannel.api).notifier);

  AppRuntime get _runtime => _ref.read(runtimeProvider);
  AppLogger get _log => AppLogger.instance;

  bool _isCurrentEpoch(int epoch) =>
      mounted && _ref.mounted && epoch == _authEpoch;

  Future<void> initialize() async {
    if (_initializing || state.status != AuthStatus.unknown) return;
    _initializing = true;

    final runtime = _runtime;
    if (runtime.isConfigured && runtime.oauth != null) {
      // 1. A cold browser redirect is a new login attempt. Its failure says
      // nothing about any saved token. Always apply the normal logout fence
      // and token checks below if DAKit did not commit a new session.
      final epoch = _authEpoch;
      AuthTokens? resumed;
      try {
        resumed = await runtime.oauth!.resumePending(waitForCallback: false);
      } on Object catch (error) {
        _log.warning(
          'auth',
          'initialize: browser authorization not resumed errorType=${error.runtimeType}',
        );
      }
      if (!_isCurrentEpoch(epoch)) {
        _initializing = false;
        return;
      }
      if (resumed != null) {
        // Replace a prior logout marker only after successful token storage,
        // just as for a callback delivered to the running application.
        await AppPreferences.saveOAuthSessionKnown(true);
        if (_isCurrentEpoch(epoch)) {
          _log.info('auth', 'initialize: resumed pending OAuth login');
          state = const AuthState(status: AuthStatus.signedIn);
          unawaited(_startAccountLoad(runtime));
        }
        _initializing = false;
        return;
      }

      try {
        // 2. A recorded explicit logout is authoritative even when
        //    secure-storage cleanup failed: the user asked to leave, so a
        //    leftover local token must never revive the signed-in UI on the
        //    next launch. `unknown` keeps the old behavior for fresh installs
        //    and unreadable preferences.
        final evidence = await AppPreferences.loadOAuthSessionEvidence();
        if (!shouldRestoreOAuthSessionAfterEvidence(evidence)) {
          _log.info(
            'auth',
            'initialize: explicit logout recorded; not restoring OAuth',
          );
          try {
            await runtime.oauth!.session.logout(revoke: false);
          } on Object catch (error, stack) {
            _log.warning(
              'auth',
              'initialize: stale OAuth token clear failed',
              error,
              stack,
            );
          }
          // Record the signed-out verdict in state: leaving it `unknown`
          // routes the app into /web-login even though the user explicitly
          // logged out last session.
          state = const AuthState(status: AuthStatus.signedOut);
          _initializing = false;
          return;
        }

        // 3. Restore the persisted token. Transient failures preserve the
        //    session; a definitive credential error moves to signed-out, and
        //    the web login screen re-verifies OAuth before it rebuilds the
        //    web Cookie.
        final tokens = await runtime.oauth!
            .validTokens(forceRefresh: false)
            .timeout(const Duration(seconds: 15));
        _log.info(
          'auth',
          'initialize: restored persisted session '
              '(expires ${tokens.expiresAt.toUtc().toIso8601String()})',
        );
        await AppPreferences.saveOAuthSessionKnown(true);
        state = const AuthState(status: AuthStatus.signedIn);
        unawaited(_startAccountLoad(runtime));
        _initializing = false;
        return;
      } on DAKitException catch (error) {
        if (shouldPreserveSessionAfterRestoreFailure(error)) {
          // Network / storage / timeout failure while restoring a stored
          // token: stay signed in instead of claiming a logged-out state.
          _log.warning(
            'auth',
            'initialize: persisted session temporarily unavailable; '
                'preserving signed-in state',
            error,
          );
          // Still try the profile: it is independent of the token check and
          // may succeed on the next attempt; identity-dependent cold-start
          // steps (web-session cookie restore) await [accountLoad].
          unawaited(_startAccountLoad(runtime));
          state = const AuthState(status: AuthStatus.signedIn);
          _initializing = false;
          return;
        }
        if (isDefinitiveCredentialFailure(error)) {
          // DAKit clears the rejected token before emitting its invalidation.
          // Do not call logout again: a Keychain deletion denial must not
          // create a second generation change during the next authorization.
          await AppPreferences.saveOAuthSessionKnown(false);
        }
        _log.info('auth', 'initialize: authorization is required', error);
      } on Object catch (error, stack) {
        // A timeout or unexpected error during restore means a stored token
        // exists and a network operation hung — preserve the session rather
        // than logging the user out.
        _log.warning(
          'auth',
          'initialize: session restore failed transiently; preserving state',
          error,
          stack,
        );
        // Same as the DAKit case: try the profile anyway so the web-session
        // cookie restore can verify (or at least not be skipped by) identity.
        unawaited(_startAccountLoad(runtime));
        state = const AuthState(status: AuthStatus.signedIn);
        _initializing = false;
        return;
      }
    }

    state = const AuthState(status: AuthStatus.signedOut);
    _initializing = false;
  }

  Future<void> _handleSessionInvalidation(DAKitException error) async {
    _observation.finish(
      LoginCheckResult.unauthenticated,
      reason: 'unauthenticated',
    );
    _log.info(
      'auth',
      'provider invalidated the saved OAuth session; sign-in is required',
      error,
    );
    await AppPreferences.saveOAuthSessionKnown(false);
    _authEpoch += 1;
    state = const AuthState(status: AuthStatus.signedOut);
  }

  /// Starts the standard OAuth browser flow.
  Future<void> login() {
    if (state.status == AuthStatus.signedIn) return Future<void>.value();
    final active = _loginOperation;
    if (active != null) return active;

    late final Future<void> tracked;
    tracked = _performLogin().whenComplete(() {
      if (identical(_loginOperation, tracked)) _loginOperation = null;
    });
    _loginOperation = tracked;
    return tracked;
  }

  /// Starts a fresh OAuth login from the login screen. A stale in-flight
  /// transaction from an earlier visit must never block the new one, otherwise
  /// the user can complete the WebView login but the app stays signed out.
  Future<void> retryLogin({Object? owner, bool Function()? isCurrent}) =>
      _endLogin(owner: owner, restartIf: isCurrent ?? () => true);

  /// Confirms the OAuth token is still accepted by DeviantArt, forcing one
  /// refresh so a server-revoked token cannot keep the signed-in UI alive.
  /// Transient network/storage failures keep the session; a definitive
  /// credential failure signs out so the same WebView login can restore both.
  Future<bool> confirmOAuthSession() async {
    final runtime = _runtime;
    if (!runtime.isConfigured || runtime.oauth == null) return false;
    try {
      await runtime.oauth!
          .validTokens(forceRefresh: true)
          .timeout(const Duration(seconds: 15));
      await AppPreferences.saveOAuthSessionKnown(true);
      return true;
    } on DAKitException catch (error) {
      if (isDefinitiveCredentialFailure(error)) {
        // The server rejected the token: a real unauthenticated verdict that
        // also closes any in-flight account-load observation.
        _observation.finish(
          LoginCheckResult.unauthenticated,
          reason: 'unauthenticated',
        );
        await AppPreferences.saveOAuthSessionKnown(false);
        _authEpoch += 1;
        state = const AuthState(status: AuthStatus.signedOut);
        return false;
      }
      _log.warning(
        'auth',
        'oauth confirm temporarily unavailable; keeping session',
        error,
      );
      return true;
    } on Object catch (error, stack) {
      _log.warning(
        'auth',
        'oauth confirm failed transiently; keeping session',
        error,
        stack,
      );
      return true;
    }
  }

  Future<void> _performLogin() async {
    final runtime = _runtime;
    if (!runtime.isConfigured || runtime.oauth == null) {
      _log.warning('auth', 'OAuth login requires DAKIT_CLIENT_ID');
      state = AuthState(
        status: AuthStatus.signedOut,
        error: strings(_ref.read(appLanguageProvider)).oauthClientIdMissing,
      );
      return;
    }
    if (state.status == AuthStatus.signedIn || _loggingIn) return;

    final epoch = ++_authEpoch;
    _loggingIn = true;
    state = AuthState(
      status: state.status,
      account: state.account,
      isLoggingIn: true,
    );
    try {
      _log.info('auth', 'login: starting OAuth authorize');
      // DAKit owns the deadline and releases its single-flight future before
      // reporting timeout. Never attach a retry to a cancelling SDK operation.
      if (runtime.oauth!.isAuthorizing) {
        throw TimeoutException('Previous authorization is still closing');
      }
      await runtime.oauth!.authorize();
      if (!_isCurrentEpoch(epoch)) return;
      await AppPreferences.saveOAuthSessionKnown(true);
      if (!_isCurrentEpoch(epoch)) return;
      _log.info('auth', 'login: authorize returned, loading account');
      await _loadAccount(runtime, epoch: epoch);
    } on DAKitException catch (error) {
      if (!_isCurrentEpoch(epoch)) return;
      if (error.kind == DAKitFailureKind.cancelled ||
          error.code == 'oauth.transaction.cancelled') {
        _log.info('auth', 'OAuth login cancelled cleanly');
        state = const AuthState(status: AuthStatus.signedOut);
        return;
      }
      _log.error('auth', 'OAuth login failed: ${error.code}', error);
      state = AuthState(status: AuthStatus.signedOut, error: error);
    } catch (error, stack) {
      if (!_isCurrentEpoch(epoch)) return;
      _log.error('auth', 'OAuth login failed (unexpected)', error, stack);
      state = AuthState(status: AuthStatus.signedOut, error: error);
    } finally {
      if (_isCurrentEpoch(epoch)) {
        runtime.webViewOAuthBridge?.invalidate();
        _loggingIn = false;
      }
    }
  }

  /// Ends an abandoned PKCE transaction and waits until single-flight state is
  /// clear, so the next login creates a new authorize URL immediately.
  Future<void> cancelLogin({Object? owner}) {
    if (owner != null && !identical(owner, _loginOwner)) {
      return Future<void>.value();
    }
    return _endLogin();
  }

  Future<void> _endLogin({Object? owner, bool Function()? restartIf}) async {
    if (state.status == AuthStatus.signedIn) return;
    _loginOwner = owner;
    final epoch = ++_authEpoch;
    final runtime = _runtime;
    final active = _loginOperation;
    await _cancelPendingBestEffort(runtime, 'cancel_login');
    if (active != null) {
      try {
        await active.timeout(const Duration(seconds: 2));
      } on Object {
        // The cancellation signal is authoritative. Do not keep the UI busy
        // merely because an old callback future is slow to unwind.
      }
    }
    if (!_isCurrentEpoch(epoch)) return;
    _loggingIn = false;
    _loginOperation = null;
    if (state.status != AuthStatus.signedIn) {
      state = const AuthState(status: AuthStatus.signedOut);
      if (restartIf?.call() == true && _isCurrentEpoch(epoch)) await login();
    }
  }

  Future<void> logout() async {
    _observation.reset();
    final runtime = _runtime;
    // Persist the user's intent and leave authenticated UI before best-effort
    // network revocation or secure-storage cleanup. Neither failure may sign
    // the user back in on the next launch.
    _authEpoch += 1;
    _loginOwner = null;
    _runtime.webViewOAuthBridge?.invalidate();
    state = const AuthState(status: AuthStatus.signedOut);
    // Fence Web/RFY work immediately, before network revocation can stall.
    final webClear = _ref
        .read(webSessionControllerProvider.notifier)
        .clear()
        .catchError((Object error) {
          _log.warning(
            'auth',
            'logout: web session clear failed errorType=${error.runtimeType}',
          );
        });
    // Start the SDK composite logout now: its token generation fence must not
    // wait for preferences, Cookie I/O, or pending PKCE storage cleanup.
    final oauthCleanup = _logoutOAuthBestEffort(runtime);
    await AppPreferences.saveOAuthSessionKnown(false);
    await webClear;
    await oauthCleanup;
  }

  Future<void> _logoutOAuthBestEffort(AppRuntime runtime) async {
    if (runtime.isConfigured && runtime.oauth != null) {
      try {
        _log.info('auth', 'logout: revoking oauth session');
        await runtime.oauth!.logout(revoke: true);
      } on Object catch (error, stack) {
        _log.warning('auth', 'logout: revocation failed', error, stack);
        // The SDK has already scheduled generation-safe cleanup in finally.
        // A second logout here could erase a newer authorization that began
        // after this operation's bounded native-storage failure.
      }
    }
  }

  Future<void> _cancelPendingBestEffort(
    AppRuntime runtime,
    String reason,
  ) async {
    runtime.webViewOAuthBridge?.invalidate();
    final oauth = runtime.oauth;
    if (oauth == null) return;
    try {
      // The SDK signals cancellation immediately and owns the bounded,
      // generation-safe pending-store cleanup. The application owns its UI
      // and Web/RFY fence, not a second timeout for that SDK operation.
      await oauth.authorization.cancelPending();
    } on Object catch (error, stack) {
      _log.warning(
        'auth',
        'pending cleanup deferred reason=$reason',
        error,
        stack,
      );
    }
  }

  /// Starts the background account profile load once and memoizes its future,
  /// so identity-dependent cold-start steps can await it instead of racing a
  /// still-loading account.
  Future<void> _startAccountLoad(AppRuntime runtime) =>
      _accountLoad ??= _loadAccount(runtime, epoch: _authEpoch);

  /// Completes when the initial account profile load settles (account loaded,
  /// or the load failed and signed-in state has no account).
  Future<void> get accountLoad => _accountLoad ?? Future<void>.value();

  Future<void> reloadAccount() => _loadAccount(_runtime, epoch: _authEpoch);

  /// User-visible verification reuses the existing identity request. It never
  /// treats a stored token or a transiently preserved session as fresh proof.
  Future<void> checkLoginStatus() async {
    final active = _manualCheck;
    if (active != null) return active;
    final now = _ref.read(loginObservationClockProvider)();
    if (_lastManualCheck != null &&
        now.difference(_lastManualCheck!) < const Duration(seconds: 30)) {
      return;
    }
    _lastManualCheck = now;
    if (state.status != AuthStatus.signedIn) {
      _observation.begin(state.account?.username ?? '');
      _observation.finish(
        state.status == AuthStatus.signedOut
            ? LoginCheckResult.unauthenticated
            : LoginCheckResult.unknown,
      );
      return;
    }
    late final Future<void> tracked;
    tracked = reloadAccount().whenComplete(() {
      if (identical(_manualCheck, tracked)) _manualCheck = null;
    });
    _manualCheck = tracked;
    return tracked;
  }

  Future<void> _loadAccount(AppRuntime runtime, {int? epoch}) async {
    final activeEpoch = epoch ?? _authEpoch;
    _observation.begin(
      state.account?.username ??
          _ref.read(loginObservationProvider(LoginChannel.api)).owner,
    );
    _log.info('auth', 'loading account');
    try {
      final account = await OfficialAccountRepository(runtime.transport!)
          .currentUser()
          .timeout(const Duration(seconds: 15));
      if (!_isCurrentEpoch(activeEpoch)) return;
      _log.info('auth', 'account loaded: ${account.username}');
      _observation.bind(account.username);
      _observation.finish(LoginCheckResult.authenticated);
      state = AuthState(status: AuthStatus.signedIn, account: account);
    } on DAKitException catch (error, stack) {
      if (!_isCurrentEpoch(activeEpoch)) return;
      if (isDefinitiveCredentialFailure(error)) {
        _observation.finish(
          LoginCheckResult.unauthenticated,
          reason: 'unauthenticated',
        );
        await AppPreferences.saveOAuthSessionKnown(false);
        _authEpoch += 1;
        state = const AuthState(status: AuthStatus.signedOut);
        return;
      }
      _log.error('auth', 'account load failed', error, stack);
      _observation.finish(LoginCheckResult.unavailable, reason: 'unavailable');
      // Tokens are still valid even if the profile fetch failed; stay signed
      // in with an unknown profile instead of forcing a logout.
      state = AuthState(status: AuthStatus.signedIn, error: error);
    } on Object catch (error, stack) {
      if (!_isCurrentEpoch(activeEpoch)) return;
      _log.error('auth', 'account load failed', error, stack);
      _observation.finish(
        LoginCheckResult.unavailable,
        reason: error is TimeoutException ? 'timeout' : 'unavailable',
      );
      state = AuthState(status: AuthStatus.signedIn, error: error);
    }
  }

  @override
  void dispose() {
    unawaited(_sessionInvalidationSubscription?.cancel());
    super.dispose();
  }
}
