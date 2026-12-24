import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show AppExitType;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show ServicesBinding;
import 'package:video_player/video_player.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final output = File(Platform.environment['DAVIEWER_PLAYBACK_PROBE_OUTPUT']!);
  final fixtures = Directory(Platform.environment['DAVIEWER_PLAYBACK_PROBE_FIXTURES']!);
  HttpServer? server;
  final current = ValueNotifier<VideoPlayerController?>(null);
  runApp(MaterialApp(
    home: Scaffold(
      body: Center(
        child: ValueListenableBuilder<VideoPlayerController?>(
          valueListenable: current,
          builder: (_, player, _) => player == null
              ? const Text('Waiting for loopback fixture')
              : SizedBox(width: 320, height: 180, child: VideoPlayer(player)),
        ),
      ),
    ),
  ));
  try {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final listener = server.listen((request) async {
      try {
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
    final results = <Map<String, Object>>[];
    final single = Platform.environment['DAVIEWER_PLAYBACK_PROBE_ONLY'];
    final names = single == null ? ['fixture.mp4', 'fixture.webm'] : [single];
    for (final name in names) {
      final local = Platform.environment['DAVIEWER_PLAYBACK_PROBE_LOCAL'] == '1';
      final player = local ? VideoPlayerController.file(
        File('${fixtures.path}${Platform.pathSeparator}$name'),
        videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: true),
      ) : VideoPlayerController.networkUrl(
        Uri.parse('http://127.0.0.1:${server.port}/$name'),
        videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: true),
      );
      try {
        await player.initialize().timeout(const Duration(seconds: 22));
        final size = player.value.size;
        if (size.width <= 0 || size.height <= 0 ||
            player.value.duration.inMilliseconds < 2500) {
          throw StateError('$name: no valid frame size or duration: '+
              '${size.width}x${size.height}, ${player.value.duration.inMilliseconds}ms; '+
              'initialized=${player.value.isInitialized}, error=${player.value.errorDescription}');
        }
        current.value = player;
        await player.play();
        var advanced = Duration.zero;
        for (var i = 0; i < 25; ++i) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          advanced = await player.position ?? Duration.zero;
          if (advanced.inMilliseconds >= 350) break;
        }
        if (advanced.inMilliseconds < 350) throw StateError('$name: no playback advance');
        await player.pause();
        await player.seekTo(const Duration(milliseconds: 1600));
        await Future<void>.delayed(const Duration(milliseconds: 150));
        final sought = await player.position ?? Duration.zero;
        if (sought.inMilliseconds < 1400 || sought.inMilliseconds > 1900) {
          throw StateError('$name: seeking did not land near requested position ($sought)');
        }
        results.add({
          'fixture': name,
          'width': size.width.toInt(),
          'height': size.height.toInt(),
          'duration_ms': player.value.duration.inMilliseconds,
          'advanced_ms': advanced.inMilliseconds,
          'seek_ms': sought.inMilliseconds,
        });
      } finally {
        current.value = null;
        await player.dispose().timeout(const Duration(seconds: 5));
      }
    }
    await listener.cancel();
    await server.close(force: true);
    await output.writeAsString(jsonEncode({'ok': true, 'results': results}));
    await ServicesBinding.instance.exitApplication(AppExitType.required);
  } catch (error, trace) {
    await server?.close(force: true);
    await output.writeAsString(jsonEncode({'ok': false, 'error': '$error', 'trace': '$trace'}));
    await ServicesBinding.instance.exitApplication(AppExitType.required, 1);
  }
}
