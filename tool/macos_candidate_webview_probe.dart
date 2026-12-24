// Isolated candidate CI only: exercises the existing WKWebView plugin.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

Future<void> runMacosCandidatePlaybackProbe() async {
  final url = Platform.environment['DAVIEWER_CI_PLAYER_URL'];
  if (url == null) exit(2);
  InAppWebViewController? browser;
  var loaded = false;
  runApp(MaterialApp(
    home: Scaffold(
      body: InAppWebView(
        initialUrlRequest: URLRequest(url: WebUri(url)),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          mediaPlaybackRequiresUserGesture: false,
          allowsInlineMediaPlayback: true,
        ),
        onWebViewCreated: (controller) => browser = controller,
        onLoadStop: (controller, url) => loaded = true,
      ),
    ),
  ));
  final deadline = DateTime.now().add(const Duration(seconds: 25));
  try {
    while (DateTime.now().isBefore(deadline)) {
      if (loaded && browser != null) {
        final raw = await browser!.evaluateJavascript(
          source: 'JSON.stringify(window.__fixtureResult || null)',
        ).timeout(const Duration(seconds: 5));
        final result = raw is String ? jsonDecode(raw) : raw;
        if (result is Map) {
          if (result['pass'] == true) {
            stdout.writeln('DAVIEWER_MACOS_WEBVIEW_PLAYBACK=PASS $raw');
            await stdout.flush();
            exit(0);
          }
          throw StateError('Browser media failed: $raw');
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw StateError('No playback result before timeout');
  } catch (error) {
    stderr.writeln('DAVIEWER_MACOS_WEBVIEW_PLAYBACK=FAIL $error');
    await stderr.flush();
    exit(1);
  }
}
