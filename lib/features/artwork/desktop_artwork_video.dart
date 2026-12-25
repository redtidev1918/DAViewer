import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/media_session_signal.dart';
import '../../core/auth/web_session_controller.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/runtime/runtime_provider.dart';
import '../../shared/route_observer.dart';

bool useDesktopArtworkVideo(TargetPlatform platform) =>
    platform == TargetPlatform.windows || platform == TargetPlatform.macOS;

Uri? desktopArtworkVideoUri(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  return uri;
}

/// Build a local document only; the remote URL is a media subresource, not an
/// executable document or a destination for top-level WebView navigation.
String desktopArtworkVideoHtml(
  Uri uri, {
  String playLabel = 'Play',
  bool preserveWindowsFocusIntent = false,
}) {
  final safeUrl = jsonEncode(uri.toString()).replaceAll('<', r'\u003c');
  final safePlayLabel = const HtmlEscape().convert(playLabel);
  return '''
<!doctype html>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy"
  content="default-src 'none'; media-src https: http:; script-src 'unsafe-inline'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
<style>
html,body { margin:0; width:100%; height:100%; background:#000; overflow:hidden; }
video { display:block; width:100%; height:100%; object-fit:contain; }
#start { position:absolute; top:50%; left:50%; transform:translate(-50%,-50%); z-index:1;
  padding:.6em 1em; border:1px solid #fff; border-radius:.5em;
  color:#fff; background:#242424; font:inherit; cursor:pointer; }
#start:focus-visible { outline:2px solid #fff; outline-offset:3px; }
</style>
<video controls loop playsinline preload="metadata" aria-label="Video"></video>
<button id="start" type="button" hidden>$safePlayLabel</button>
<script>
(() => {
  const video = document.querySelector('video');
  const start = document.querySelector('#start');
  let foreground = false;
  let wantsPlayback = true;
  let applyingHostPause = false;
  let awaitingPlayGesture = false;
  const pauseAfterHostChange = () => {
    if (video.paused) return;
    // WebView2 can dispatch a queued play/pause after native input focus moves.
    if ($preserveWindowsFocusIntent) applyingHostPause = true;
    video.pause();
  };
  video.addEventListener('play', () => {
    start.hidden = true;
    if (foreground) {
      wantsPlayback = true;
      awaitingPlayGesture = false;
    }
    if (!foreground) pauseAfterHostChange();
  });
  video.addEventListener('pause', () => {
    if (applyingHostPause) {
      applyingHostPause = false;
    } else if (foreground && !video.ended) {
      wantsPlayback = false;
    }
  });
  const tryPlay = (explicitGesture = false) => {
    if (!foreground || !wantsPlayback) return;
    // Do not consume pointer-down activation before the explicit Play click.
    if (awaitingPlayGesture && !explicitGesture) {
      if (video.paused) start.hidden = false;
      return;
    }
    video.play().then(() => {
      if (!foreground) pauseAfterHostChange();
    }).catch(error => {
      if (error.name === 'NotAllowedError' && foreground && wantsPlayback && video.paused) {
        awaitingPlayGesture = $preserveWindowsFocusIntent;
        start.hidden = false;
      }
    });
  };
  start.addEventListener('click', event => {
    event.preventDefault();
    event.stopPropagation();
    tryPlay(true);
  });
  window.daSetVisible = visible => {
    const next = visible === true;
    if ($preserveWindowsFocusIntent && foreground === next) return;
    foreground = next;
    if (!foreground) {
      start.hidden = true;
      if (!video.paused) {
        applyingHostPause = true;
        video.pause();
      }
      return;
    }
    tryPlay();
  };
  window.daVideoFailed = () => video.error !== null;
  video.src = $safeUrl;
})();
</script>
''';
}

final class DesktopArtworkVideo extends ConsumerStatefulWidget {
  const DesktopArtworkVideo({super.key, required this.url, this.aspectRatio});

  final String url;
  final double? aspectRatio;

  @override
  ConsumerState<DesktopArtworkVideo> createState() =>
      _DesktopArtworkVideoState();
}

// All Windows video widgets share one event channel and its last value.
final class _WindowsActivation {
  _WindowsActivation._() {
    const EventChannel('daviewer/windows_activation')
        .receiveBroadcastStream()
        .listen(
          (event) => active.value = event == true,
          onError: (Object error) => active.value = false,
        );
  }

  static final instance = _WindowsActivation._();
  final active = ValueNotifier(false);
}

final class _DesktopArtworkVideoState extends ConsumerState<DesktopArtworkVideo>
    with WidgetsBindingObserver, RouteAware {
  ModalRoute<void>? _subscribedRoute;
  InAppWebViewController? _browser;
  WebViewEnvironment? _environment;
  Timer? _errorWatch;
  Uri? _uri;
  int _generation = 0;
  bool _ready = false;
  bool _failed = false;
  bool _covered = false;
  AppLifecycleState? _lifecycle;
  _WindowsActivation? _windowsActivation;

  bool get _active {
    final windows = _windowsActivation;
    if (windows == null) {
      return _lifecycle == null || _lifecycle == AppLifecycleState.resumed;
    }
    // Flutter reports inactive when its embedded native WebView takes focus.
    // The Windows HWND event stream decides whether the whole app deactivated.
    final hardBackground =
        _lifecycle == AppLifecycleState.hidden ||
        _lifecycle == AppLifecycleState.paused ||
        _lifecycle == AppLifecycleState.detached;
    return !hardBackground && windows.active.value;
  }

  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lifecycle = WidgetsBinding.instance.lifecycleState;
    if (defaultTargetPlatform == TargetPlatform.windows) {
      _windowsActivation = _WindowsActivation.instance;
      _windowsActivation!.active.addListener(_onWindowActivation);
    }
    _restart();
  }

  @override
  void didUpdateWidget(covariant DesktopArtworkVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _restart();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of<void>(context);
    if (_subscribedRoute == route) return;
    routeObserver.unsubscribe(this);
    _subscribedRoute = route;
    if (route != null) routeObserver.subscribe(this, route);
  }

  void _restart() {
    _sync(forceHidden: true);
    _errorWatch?.cancel();
    _errorWatch = null;
    final generation = ++_generation;
    final uri = desktopArtworkVideoUri(widget.url);
    setState(() {
      _uri = uri;
      _browser = null;
      _environment = null;
      _ready = false;
      _failed = uri == null;
    });
    if (uri != null) unawaited(_prepare(generation));
  }

  Future<void> _prepare(int generation) async {
    try {
      await ref
          .read(webSessionControllerProvider.notifier)
          .cookieMutations
          .timeout(const Duration(seconds: 8));
      if (!mounted || generation != _generation) return;
      WebViewEnvironment? environment;
      if (defaultTargetPlatform == TargetPlatform.windows) {
        final manager = ref.read(runtimeProvider).webViewProxyManager;
        environment = await manager?.prepare().timeout(
          const Duration(seconds: 12),
        );
        if (environment == null) {
          _markFailed(generation);
          return;
        }
      }
      if (!mounted || generation != _generation) return;
      setState(() {
        _environment = environment;
        _ready = true;
      });
    } on Object {
      _markFailed(generation);
    }
  }

  void _markFailed(int generation) {
    if (!mounted || generation != _generation || _failed) return;
    _sync(forceHidden: true);
    _errorWatch?.cancel();
    setState(() => _failed = true);
  }

  void _sync({bool forceHidden = false}) {
    final controller = _browser;
    if (controller == null) return;
    final visible = !forceHidden && _active && !_covered && !_failed;
    unawaited(_evaluate(controller, 'window.daSetVisible?.($visible)'));
  }

  Future<dynamic> _evaluate(
    InAppWebViewController controller,
    String js,
  ) async {
    try {
      return await controller
          .evaluateJavascript(source: js)
          .timeout(const Duration(seconds: 2));
    } on Object {
      return null;
    }
  }

  void _monitor(InAppWebViewController controller, int generation) {
    _errorWatch?.cancel();
    _errorWatch = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (_checking || !mounted || generation != _generation) return;
      _checking = true;
      try {
        final result = await _evaluate(controller, 'window.daVideoFailed?.()');
        if (result == true || result == 'true') _markFailed(generation);
      } finally {
        _checking = false;
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    _sync();
  }

  void _onWindowActivation() => _sync();

  @override
  void didPushNext() {
    _covered = true;
    _sync();
  }

  @override
  void didPopNext() {
    _covered = false;
    _sync();
  }

  @override
  void dispose() {
    _sync(forceHidden: true);
    _generation++;
    _errorWatch?.cancel();
    routeObserver.unsubscribe(this);
    _windowsActivation?.active.removeListener(_onWindowActivation);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ratio = widget.aspectRatio;
    final aspectRatio = ratio != null && ratio.isFinite && ratio > 0
        ? ratio
        : 16 / 9;
    final uri = _uri;
    final generation = _generation;
    final Widget player;
    if (_failed || uri == null) {
      final s = strings(ref.watch(appLanguageProvider));
      player = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              s.videoLoadFailed,
              style: const TextStyle(color: Colors.white),
            ),
            TextButton.icon(
              onPressed: _restart,
              icon: const Icon(Icons.refresh),
              label: Text(s.retry),
            ),
          ],
        ),
      );
    } else if (!_ready) {
      player = const Center(child: CircularProgressIndicator());
    } else {
      player = InAppWebView(
        key: ValueKey<int>(generation),
        webViewEnvironment: _environment,
        initialData: InAppWebViewInitialData(
          data: desktopArtworkVideoHtml(
            uri,
            playLabel: strings(ref.watch(appLanguageProvider)).videoPlay,
            preserveWindowsFocusIntent: _windowsActivation != null,
          ),
          baseUrl: WebUri('about:blank'),
        ),
        initialSettings: InAppWebViewSettings(
          mediaPlaybackRequiresUserGesture: false,
          allowsInlineMediaPlayback: true,
          javaScriptCanOpenWindowsAutomatically: false,
          supportMultipleWindows: false,
          useShouldOverrideUrlLoading: true,
        ),
        onCreateWindow: (_, _) async => false,
        shouldOverrideUrlLoading: (_, action) async {
          final url = action.request.url;
          if (action.isForMainFrame == true &&
              url?.toString() != 'about:blank') {
            return NavigationActionPolicy.CANCEL;
          }
          return NavigationActionPolicy.ALLOW;
        },
        onWebViewCreated: (controller) {
          if (mounted && generation == _generation) _browser = controller;
        },
        onLoadStop: (controller, url) {
          if (!mounted || generation != _generation) return;
          _sync();
          _monitor(controller, generation);
        },
        onReceivedError: (_, request, error) {
          if (request.isForMainFrame == true) _markFailed(generation);
        },
        onReceivedHttpError: (_, request, response) {
          if (!mounted || generation != _generation) return;
          final status = response.statusCode;
          if (status == 401 || status == 403) {
            MediaSessionSignal.report(
              context,
              StateError('HTTP $status ${request.url}'),
              'media-video-403',
            );
          }
        },
      );
    }
    return AspectRatio(
      aspectRatio: aspectRatio,
      child: ColoredBox(color: Colors.black, child: player),
    );
  }
}
