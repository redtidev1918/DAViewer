import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final output = File(Platform.environment['DAVIEWER_PLAYBACK_PROBE_OUTPUT']!);
  final fixtures = Directory(Platform.environment['DAVIEWER_PLAYBACK_PROBE_FIXTURES']!);
  Future<void> report(Map<String, Object?> result) async {
    final temp = File('${output.path}.tmp');
    await temp.writeAsString(jsonEncode(result), flush: true);
    await temp.rename(output.path);
  }
  final fixture = Platform.environment['DAVIEWER_PLAYBACK_PROBE_ONLY']!;
  if (fixture == 'plain') {
    runApp(const MaterialApp(home: Scaffold(body: Center(child: Text('Plain close control')))));
    await WidgetsBinding.instance.endOfFrame;
    await report({'ok': true, 'control': 'plain'});
    return;
  }
  HttpServer? server;
  try {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final listener = server.listen((request) async {
      try {
        if (request.uri.path == '/') {
          request.response.headers.contentType = ContentType.html;
          request.response.write('<!doctype html><meta charset=utf-8><video muted playsinline width=320 height=180></video>');
          await request.response.close();
          return;
        }
        final name = request.uri.pathSegments.single;
        if (name != 'fixture.mp4' && name != 'fixture.webm') {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
          return;
        }
        final body = await File('${fixtures.path}${Platform.pathSeparator}$name')
            .readAsBytes();
        final response = request.response;
        response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
        response.headers.contentType = ContentType('video', name.split('.').last);
        final match = RegExp(r'^bytes=(\d+)-(\d*)$')
            .firstMatch(request.headers.value(HttpHeaders.rangeHeader) ?? '');
        var start = 0;
        var end = body.length - 1;
        if (match != null) {
          start = int.parse(match[1]!);
          if (start >= body.length) {
            response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
            response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */${body.length}');
            await response.close();
            return;
          }
          if (match[2]!.isNotEmpty) {
            final wanted = int.parse(match[2]!);
            if (wanted < end) end = wanted;
          }
          response.statusCode = HttpStatus.partialContent;
          response.headers.set(HttpHeaders.contentRangeHeader,
              'bytes $start-$end/${body.length}');
        }
        response.contentLength = end - start + 1;
        if (request.method != 'HEAD') response.add(body.sublist(start, end + 1));
        await response.close();
      } catch (_) {
        await request.response.close();
      }
    });
    try {
      final ready = Completer<InAppWebViewController>();
      final blank = Completer<void>();
      final attached = ValueNotifier<bool>(true);
      runApp(MaterialApp(home: Scaffold(body: ValueListenableBuilder<bool>(
        valueListenable: attached,
        builder: (_, isAttached, _) => !isAttached
          ? const Center(child: Text('WebView2 detached'))
          : InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri('http://127.0.0.1:${server!.port}/')),
              onLoadStop: (controller, url) {
                if (url?.toString() == 'about:blank') {
                  if (!blank.isCompleted) blank.complete();
                } else if (!ready.isCompleted) {
                  ready.complete(controller);
                }
              },
            ),
      ))));
      final controller = await ready.future.timeout(const Duration(seconds: 30));
      final response = await controller.callAsyncJavaScript(
        arguments: {'fixture': fixture},
        functionBody: r'''
const player = document.querySelector('video');
const waitEvent = (event, timeout=18000) => new Promise((resolve, reject) => {
  const cleanup = () => {
    clearTimeout(timer);
    player.removeEventListener(event, success);
    player.removeEventListener('error', failure);
  };
  const success = () => { cleanup(); resolve(); };
  const failure = () => {
    cleanup();
    reject(new Error(String(player.error?.code) + ' ' + String(player.error?.message)));
  };
  const timer = setTimeout(() => { cleanup(); reject(new Error(event + ' timed out')); }, timeout);
  player.addEventListener(event, success);
  player.addEventListener('error', failure);
});
const metadata = waitEvent('loadedmetadata');
player.muted = true;
player.src = fixture;
await metadata;
const width = player.videoWidth, height = player.videoHeight, duration = player.duration;
if (!(width > 0 && height > 0 && Number.isFinite(duration) && duration >= 2.5)) {
  throw new Error('no valid frame size or duration');
}
await player.play();
const deadline = Date.now() + 4000;
while (player.currentTime < .350 && Date.now() < deadline) {
  await new Promise(resolve => setTimeout(resolve, 100));
}
const advanced = player.currentTime;
if (advanced < .350) throw new Error('no playback advance');
player.pause();
const seeked = waitEvent('seeked', 4000);
player.currentTime = 1.6;
await seeked;
const sought = player.currentTime;
if (sought < 1.4 || sought > 1.9) throw new Error('seeking did not land near target');
return {fixture, width, height, duration_ms: Math.round(duration*1000),
  advanced_ms: Math.round(advanced*1000), seek_ms: Math.round(sought*1000)};
''',
      ).timeout(const Duration(seconds: 40));
      if (response == null || response.error != null || response.value == null) {
        throw StateError('WebView2 probe failed: ${response?.error}');
      }
      await controller.evaluateJavascript(source: r'''const video = document.querySelector('video'); if (video) { video.pause(); video.removeAttribute('src'); video.load(); }''');
      await controller.loadUrl(urlRequest: URLRequest(url: WebUri('about:blank')));
      await blank.future.timeout(const Duration(seconds: 10));
      attached.value = false;
      await WidgetsBinding.instance.endOfFrame;
      await Future<void>.delayed(const Duration(milliseconds: 750));
      await report({'ok': true, 'results': [response.value], 'webview_detached': true});
    } finally {
      await listener.cancel();
      await server.close(force: true);
    }
  } catch (error, trace) {
    await server?.close(force: true);
    await report({'ok': false, 'error': '$error', 'trace': '$trace'});
  }
}
