import 'dart:convert';
import 'dart:io';

import 'package:downloader/models/media_info.dart';
import 'package:flutter_test/flutter_test.dart';

String readFixture(String name) =>
    File('test/fixtures/$name').readAsStringSync();

void main() {
  group('MediaInfo — فيديو يوتيوب منفرد', () {
    late MediaInfo info;

    setUp(() {
      final json =
          jsonDecode(readFixture('youtube_video.json'))
              as Map<String, dynamic>;
      info = MediaInfo.fromJson(json);
    });

    test('يقرأ العنوان والمدة والمنصة', () {
      expect(info.title, 'فيديو تجريبي — اختبار الجودات');
      expect(info.duration, 212);
      expect(info.platformDisplayName, 'YouTube');
      expect(info.isAlbum, isFalse);
    });

    test('صيغ الفيديو مرتبة تنازليًا ومزالة التكرار حسب الارتفاع', () {
      final heights =
          info.videoFormats.map((f) => f.height).toList();
      expect(heights, <int>[1080, 720, 480, 360]);
      // 1080p ظهر مرتين في المصدر (137 و299) — تُبقي الأولى فقط.
      expect(
        info.videoFormats.where((f) => f.height == 1080).length,
        1,
      );
      expect(info.bestVideoFormat?.formatId, '137');
    });

    test('صيغ الصوت فقط مرتبة حسب معدل البت', () {
      final ids = info.audioFormats.map((f) => f.formatId).toList();
      expect(ids, <String>['251', '140']);
      expect(info.bestAudioFormat?.formatId, '251');
    });

    test('أعلام الصيغ: صوت فقط / فيديو فقط / مدمج', () {
      final audioOnly = info.formats.firstWhere(
        (f) => f.formatId == '140',
      );
      expect(audioOnly.isAudioOnly, isTrue);
      expect(audioOnly.isVideoOnly, isFalse);
      expect(audioOnly.displayLabel, 'm4a');

      final videoOnly = info.formats.firstWhere(
        (f) => f.formatId == '137',
      );
      expect(videoOnly.isVideoOnly, isTrue);
      expect(videoOnly.displayLabel, '1080p');

      final combined = info.formats.firstWhere(
        (f) => f.formatId == '18',
      );
      expect(combined.hasVideoAndAudio, isTrue);
    });
  });

  group('MediaInfo — فيديو تيك توك', () {
    test('ليس ألبومًا، والمنصة TikTok', () {
      final json =
          jsonDecode(readFixture('tiktok_video.json'))
              as Map<String, dynamic>;
      final info = MediaInfo.fromJson(json);
      expect(info.isAlbum, isFalse);
      expect(info.platformDisplayName, 'TikTok');
      expect(info.duration, 42);
      expect(info.bestVideoFormat?.height, 1080);
    });
  });

  group('MediaInfo — ألبوم إنستغرام (entries)', () {
    late MediaInfo info;

    setUp(() {
      final json =
          jsonDecode(readFixture('instagram_album.json'))
              as Map<String, dynamic>;
      info = MediaInfo.fromJson(json);
    });

    test('يُكتشف كألبوم فيه 3 عناصر', () {
      expect(info.isAlbum, isTrue);
      expect(info.entries.length, 3);
      expect(info.platformDisplayName, 'Instagram');
    });

    test('كل عنصر صورة برابط مباشر وقابل للتحميل', () {
      for (final entry in info.entries) {
        expect(entry.isImage, isTrue);
        expect(entry.url, isNotNull);
        expect(entry.url, contains('.jpg'));
        expect(entry.displayImage, isNotNull);
      }
      expect(
        info.entries.map((e) => e.id).toList(),
        <String>['C1a2b3c4d5e_1', 'C1a2b3c4d5e_2', 'C1a2b3c4d5e_3'],
      );
    });
  });

  group('MediaInfo.parseDumpJson — مخرجات متعددة الأسطر', () {
    test('3 أسطر JSON = ألبوم فيه 3 مدخلات (سلايدشو تيك توك)', () {
      const raw = '''
{"id":"slide_1","title":"صورة 1","thumbnail":"https://example.com/t1.jpg","url":"https://example.com/1.jpg","ext":"jpg","extractor":"TikTok"}
{"id":"slide_2","title":"صورة 2","thumbnail":"https://example.com/t2.jpg","url":"https://example.com/2.jpg","ext":"jpg","extractor":"TikTok"}
{"id":"slide_3","title":"صورة 3","thumbnail":"https://example.com/t3.jpg","url":"https://example.com/3.jpg","ext":"jpg","extractor":"TikTok"}
''';
      final info = MediaInfo.parseDumpJson(
        raw,
        sourceUrl: 'https://www.tiktok.com/@u/photo/123',
      );
      expect(info.isAlbum, isTrue);
      expect(info.entries.length, 3);
      expect(info.entries[1].title, 'صورة 2');
      expect(info.platformDisplayName, 'TikTok');
    });

    test('سطر واحد = فيديو منفرد', () {
      final raw = readFixture('tiktok_video.json');
      final info = MediaInfo.parseDumpJson(
        raw,
        sourceUrl: 'https://www.tiktok.com/@user_tiktok/video/1',
      );
      expect(info.isAlbum, isFalse);
      expect(info.id, '7345678901234567890');
    });

    test('مخرجات فارغة ترفع FormatException', () {
      expect(
        () => MediaInfo.parseDumpJson(
          '   \n  ',
          sourceUrl: 'https://example.com/x',
        ),
        throwsFormatException,
      );
    });

    test('حقول ناقصة لا تكسر التحليل', () {
      const raw = '{"id":"abc123"}';
      final info = MediaInfo.parseDumpJson(
        raw,
        sourceUrl: 'https://example.com/abc',
      );
      expect(info.id, 'abc123');
      expect(info.title, isNull);
      expect(info.duration, isNull);
      expect(info.videoFormats, isEmpty);
      expect(info.audioFormats, isEmpty);
    });
  });
}
