import 'package:daviewer/features/artwork/desktop_artwork_video.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'the existing native player remains in use outside macOS and Windows',
    () {
      expect(useDesktopArtworkVideo(TargetPlatform.windows), isTrue);
      expect(useDesktopArtworkVideo(TargetPlatform.macOS), isTrue);
      expect(useDesktopArtworkVideo(TargetPlatform.android), isFalse);
      expect(useDesktopArtworkVideo(TargetPlatform.iOS), isFalse);
      expect(useDesktopArtworkVideo(TargetPlatform.linux), isFalse);
    },
  );

  test('only HTTP(S) media URLs with no userinfo are accepted', () {
    expect(
      desktopArtworkVideoUri('https://example.com/a.webm')?.host,
      'example.com',
    );
    for (final url in <String>[
      '',
      'javascript:alert(1)',
      'data:text/html,hello',
      'file:///tmp/video.mp4',
      'https://alice:secret@example.com/a.mp4',
      '/relative.mp4',
    ]) {
      expect(desktopArtworkVideoUri(url), isNull, reason: url);
    }
  });

  test('media is a subresource of the local player document', () {
    final uri = Uri.https('example.com', '/a.webm', {
      'key': '</script><script>alert(1)</script>',
    });
    final html = desktopArtworkVideoHtml(uri);
    expect(html, contains('media-src https: http:'));
    expect(html, contains('form-action'));
    expect(html, contains('<video controls loop playsinline'));
    expect(html, contains('window.daSetVisible'));
    expect(RegExp('</script>').allMatches(html), hasLength(1));
    expect(html, contains('https://example.com/a.webm?key='));
    expect(html, isNot(contains('<script>alert(1)')));
  });
}
