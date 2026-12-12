import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/shared/media/studio_image_cache.dart';
import 'package:jarz_pos/src/studio/shared/media/studio_network_image.dart';

void main() {
  group('studioDecodeWidth', () {
    test('a small tile decodes at about its own size, not the original', () {
      expect(
        studioDecodeWidth(
          width: 44,
          height: 56,
          maxWidth: 44,
          maxHeight: 56,
          devicePixelRatio: 3,
        ),
        112, // 56 logical x min(dpr, 2)
      );
    });

    test('a full-width stacked tile takes its width from the parent', () {
      expect(
        studioDecodeWidth(
          width: null,
          height: 128,
          maxWidth: 358,
          maxHeight: double.infinity,
          devicePixelRatio: 3,
        ),
        716,
      );
    });

    test('never above the cap, however large the box', () {
      expect(
        studioDecodeWidth(
          width: 2000,
          height: 2000,
          maxWidth: 2000,
          maxHeight: 2000,
          devicePixelRatio: 3,
        ),
        studioDefaultMaxDecodePx,
      );
      expect(
        studioDecodeWidth(
          width: null,
          height: null,
          maxWidth: 800,
          maxHeight: 800,
          devicePixelRatio: 2,
          maxDecodePx: 2048,
        ),
        1600,
      );
    });

    test('an unbounded box still gets the cap, not the original', () {
      expect(
        studioDecodeWidth(
          width: null,
          height: null,
          maxWidth: double.infinity,
          maxHeight: double.infinity,
          devicePixelRatio: 2,
        ),
        studioDefaultMaxDecodePx,
      );
    });
  });

  test('width: double.infinity (fill the parent) does not throw', () {
    expect(
      studioDecodeWidth(
        width: double.infinity,
        height: 120,
        maxWidth: 300,
        maxHeight: 120,
        devicePixelRatio: 2,
      ),
      600,
    );
  });

  group('studioIsVideoUrl', () {
    test('video files by path, ignoring case and query', () {
      expect(studioIsVideoUrl('https://x.test/a/main.mp4'), isTrue);
      expect(studioIsVideoUrl('https://x.test/a/MAIN.MOV?sig=1.png'), isTrue);
      expect(studioIsVideoUrl('https://x.test/a/main.png'), isFalse);
      expect(studioIsVideoUrl('https://x.test/a/noext'), isFalse);
    });
  });

  group('StudioNetworkImage', () {
    testWidgets('a video url is never handed to an image decoder', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: StudioNetworkImage(
              url: 'https://cdn.example.test/m/main.mp4',
              width: 80,
              height: 80,
            ),
          ),
        ),
      );
      expect(find.byType(Image), findsNothing);
      expect(find.byIcon(Icons.image_outlined), findsOneWidget);
    });

    testWidgets('an image url decodes at the tile size (cacheWidth set)', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: StudioNetworkImage(
              url: 'https://cdn.example.test/m/main.png',
              width: 80,
              height: 100,
            ),
          ),
        ),
      );
      final img = tester.widget<Image>(find.byType(Image));
      final provider = img.image;
      expect(provider, isA<ResizeImage>());
      // Test view dpr is 3, counted as 2: the longer side, 100 logical px.
      expect((provider as ResizeImage).width, 200);
    });
  });

  test('capStudioImageCache lowers the decoded picture budget', () {
    final cache = ImageCache();
    capStudioImageCache(cache);
    expect(cache.maximumSizeBytes, 48 << 20);
    expect(cache.maximumSize, 120);
  });
}
