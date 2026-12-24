// Used only by the isolated macOS candidate workflow.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

Future<void> runMacosCandidatePlaybackProbe() async {
  final player = VideoPlayerController.asset('assets/ci-player-probe.mp4');
  final ready = ValueNotifier<bool>(false);
  runApp(MaterialApp(
    home: Center(
      child: ValueListenableBuilder<bool>(
        valueListenable: ready,
        builder: (context, value, child) => value
            ? SizedBox(width: 320, height: 180, child: VideoPlayer(player))
            : const SizedBox.shrink(),
      ),
    ),
  ));
  try {
    await player.initialize().timeout(const Duration(seconds: 12));
    if (!player.value.isInitialized ||
        player.value.size.width <= 0 ||
        player.value.duration.inMilliseconds < 3000) {
      throw StateError('Native player did not initialize the fixture');
    }
    ready.value = true;
    await player.play().timeout(const Duration(seconds: 6));
    final deadline = DateTime.now().add(const Duration(seconds: 8));
    var progress = Duration.zero;
    while (DateTime.now().isBefore(deadline)) {
      if (player.value.hasError) throw StateError('Native decoder failed');
      progress = await player.position ?? Duration.zero;
      if (progress.inMilliseconds >= 300) break;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (progress.inMilliseconds < 300) throw StateError('No playback progress');
    await player.pause().timeout(const Duration(seconds: 6));
    await player.seekTo(const Duration(milliseconds: 2100))
        .timeout(const Duration(seconds: 6));
    final sought = await player.position ?? Duration.zero;
    if ((sought.inMilliseconds - 2100).abs() > 400) {
      throw StateError('Seek did not reach the expected position');
    }
    stdout.writeln('DAVIEWER_MACOS_NATIVE_PLAYBACK=PASS');
    await stdout.flush();
    exit(0);
  } catch (error) {
    stderr.writeln('DAVIEWER_MACOS_NATIVE_PLAYBACK=FAIL: $error');
    await stderr.flush();
    exit(1);
  }
}
