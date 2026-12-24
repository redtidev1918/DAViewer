import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:daviewer/core/runtime/app_runtime.dart';
import 'package:daviewer/core/runtime/runtime_provider.dart';
import 'package:daviewer/features/artwork/desktop_artwork_video.dart';
import 'package:daviewer/shared/route_observer.dart';

final _navigation = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final output = File(Platform.environment['DA_SWITCH_REPORT']!);
  try {
    final runtime = await AppRuntime.create();
    runApp(ProviderScope(
      overrides: [runtimeProvider.overrideWithValue(runtime)],
      child: MaterialApp(
        navigatorKey: _navigation,
        navigatorObservers: [routeObserver],
        home: const Scaffold(body: Center(child: Text('Desktop playback probe'))),
      ),
    ));
    await WidgetsBinding.instance.endOfFrame;
    final nav = _navigation.currentState!;
    final origin = Platform.environment['DA_SWITCH_ORIGIN']!;
    final cases = <Map<String, Object?>>[];
    for (var index = 0; index < 24; index++) {
      final format = index.isEven ? 'mp4' : 'webm';
      final controller = Completer<InAppWebViewController>();
      final opened = nav.push(MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          body: Center(
            child: DesktopArtworkVideo(
              url: '$origin/fixture.$format',
              debugProbe: (value) {
                if (!controller.isCompleted) controller.complete(value);
              },
            ),
          ),
        ),
      ));
      final web = await controller.future.timeout(const Duration(seconds: 15));
      final played = await _waitFor(web, (s) => s['time'] is num &&
          (s['time'] as num) >= 0.25 && (s['width'] as num) > 0);
      if (index == 0) {
        final covered = nav.push(MaterialPageRoute<void>(
          builder: (context) => const Scaffold(body: Text('Covered route')),
        ));
        await _waitFor(web, (s) => s['paused'] == true);
        nav.pop();
        await covered;
        await _waitFor(web, (s) => s['paused'] == false);
      }
      nav.pop();
      await opened.timeout(const Duration(seconds: 5));
      await WidgetsBinding.instance.endOfFrame;
      cases.add({
        'format': format,
        'interval': played['time'],
        'width': played['width'],
      });
    }
    await output.writeAsString(jsonEncode({'passed': true, 'cases': cases}), flush: true);
  } on Object catch (error, stack) {
    await output.writeAsString(jsonEncode({
      'passed': false,
      'error': error.toString(),
      'stack': stack.toString(),
    }), flush: true);
  }
  if (!Platform.isWindows) exit(0);
}

Future<Map<String, dynamic>> _waitFor(
  InAppWebViewController web,
  bool Function(Map<String, dynamic>) accepts,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 12));
  while (DateTime.now().isBefore(deadline)) {
    try {
      final raw = await web.evaluateJavascript(source: '''
        (() => {
          const v = document.querySelector('video');
          return JSON.stringify(v ? {
            time: v.currentTime, width: v.videoWidth,
            paused: v.paused, error: v.error?.code ?? null,
          } : null);
        })()
      ''').timeout(const Duration(seconds: 2));
      final state = raw is String ? jsonDecode(raw) : raw;
      if (state is Map) {
        final values = Map<String, dynamic>.from(state);
        if (values['error'] != null) {
          throw StateError('Media element error: ${values['error']}');
        }
        if (accepts(values)) return values;
      }
    } on TimeoutException {
      // The document can take a moment to attach its browser view.
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  throw TimeoutException('Desktop media did not reach expected playback state');
}
