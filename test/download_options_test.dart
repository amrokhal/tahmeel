import 'dart:io';

import 'package:downloader/l10n/strings_ar.dart';
import 'package:downloader/models/download_item.dart';
import 'package:downloader/models/media_info.dart';
import 'package:downloader/utils/download_options.dart';
import 'package:flutter_test/flutter_test.dart';

String readFixture(String name) =>
    File('test/fixtures/$name').readAsStringSync();

void main() {
  group('buildVideoOptions', () {
    test('يوتيوب: الأفضل أولًا ثم الجودات مدموجة مع الصوت', () {
      final info = MediaInfo.parseDumpJson(
        readFixture('youtube_video.json'),
        sourceUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
      final options = buildVideoOptions(info);
      // الأفضل + 1080/720/480/360 (مكرر 1080 و360 أُزيل).
      expect(options.map((o) => o.label), [
        StringsAr.originalQuality,
        '1080p',
        '720p',
        '480p',
        '360p',
      ]);
      expect(options.first.formatId, 'bestvideo+bestaudio/best');
      // صيغة 137 بلا صوت تُدمج مع أفضل صوت AAC (140) لا مع الأعلى
      // معدل بت (251 opus) — لتوافق الدمج في mp4.
      final fullHd = options[1];
      expect(fullHd.formatId, '137+140');
      expect(fullHd.mediaType, MediaType.video);
      // حجم 1080p = فيديو 45MB + صوت m4a 3.4MB.
      expect(fullHd.totalBytes, 45000000 + 3400000);
      expect(options[2].formatId, '136+140');
    });

    test('تيك توك: الصيغ التقدمية (فيديو+صوت) تُمرَّر كما هي', () {
      final info = MediaInfo.parseDumpJson(
        readFixture('tiktok_video.json'),
        sourceUrl: 'https://www.tiktok.com/@u/video/1',
      );
      final options = buildVideoOptions(info);
      expect(options.map((o) => o.label), [
        StringsAr.originalQuality,
        '1080p',
        '720p',
      ]);
      expect(options[1].formatId, '0');
      expect(options[2].formatId, '1');
    });

    test('بلا صيغ ← قائمة فارغة', () {
      const info = MediaInfo(id: 'x', sourceUrl: 'https://example.com');
      expect(buildVideoOptions(info), isEmpty);
    });
  });

  group('buildAudioOptions', () {
    test('يوتيوب: MP3 وM4A والأصلي — بلا تكرار', () {
      final info = MediaInfo.parseDumpJson(
        readFixture('youtube_video.json'),
        sourceUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
      final options = buildAudioOptions(info);
      expect(options.map((o) => o.label), [
        StringsAr.mp3OptionLabel,
        StringsAr.m4aOptionLabel,
        StringsAr.originalAudioWithExt('webm'),
      ]);
      final mp3 = options.first;
      expect(mp3.audioFormat, 'mp3');
      expect(mp3.formatId, '140'); // مصدر الاستخراج: أفضل AAC
      expect(mp3.mediaType, MediaType.audio);
      expect(options[1].formatId, '140');
      expect(options[1].audioFormat, isNull);
      expect(options[2].formatId, '251'); // أفضل صوت (opus)
    });

    test('تيك توك بلا صيغ صوت منفصلة ← قائمة فارغة', () {
      final info = MediaInfo.parseDumpJson(
        readFixture('tiktok_video.json'),
        sourceUrl: 'https://www.tiktok.com/@u/video/1',
      );
      expect(buildAudioOptions(info), isEmpty);
    });
  });

  group('buildImageOptions', () {
    test('ألبوم إنستغرام: خيار لكل صورة برابطها المباشر', () {
      final info = MediaInfo.parseDumpJson(
        readFixture('instagram_album.json'),
        sourceUrl: 'https://www.instagram.com/p/C1a2b3c4d5e/',
      );
      final options = buildImageOptions(info);
      expect(options.length, 3);
      for (final option in options) {
        expect(option.formatId, 'image');
        expect(option.mediaType, MediaType.image);
        expect(option.url, contains('scontent.cdninstagram.com'));
      }
      expect(options.first.label, contains('1080x1350'));
    });

    test('وسائط منفردة: الصورة المصغّرة كخيار أعلى دقة', () {
      final info = MediaInfo.parseDumpJson(
        readFixture('youtube_video.json'),
        sourceUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
      final options = buildImageOptions(info);
      expect(options.length, 1);
      expect(options.first.label, StringsAr.bestImageLabel);
      expect(options.first.url, contains('i.ytimg.com'));
    });
  });

  group('bestVideoOptionForEntry', () {
    test('مدخل فيديو في ألبوم يُدمج مع الصوت', () {
      const entry = AlbumEntry(
        id: 'e1',
        formats: [
          MediaFormat(
            formatId: '137',
            ext: 'mp4',
            height: 1080,
            vcodec: 'avc1',
            acodec: 'none',
            filesize: 1000,
          ),
          MediaFormat(
            formatId: '140',
            ext: 'm4a',
            vcodec: 'none',
            acodec: 'mp4a',
            filesize: 100,
          ),
        ],
      );
      final option = bestVideoOptionForEntry(entry);
      expect(option, isNotNull);
      expect(option!.formatId, '137+140');
      expect(option.label, '1080p');
    });

    test('مدخل بلا صيغ ← null', () {
      const entry = AlbumEntry(id: 'e1');
      expect(bestVideoOptionForEntry(entry), isNull);
    });
  });

  group('DownloadOption equality', () {
    test('خياران متطابقان متساويان رغم اختلاف النسخة', () {
      const a = DownloadOption(
        label: '1080p',
        formatId: '137+140',
        mediaType: MediaType.video,
      );
      const b = DownloadOption(
        label: '1080p',
        formatId: '137+140',
        mediaType: MediaType.video,
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      const c = DownloadOption(
        label: '1080p',
        formatId: '137+140',
        audioFormat: 'mp3',
        mediaType: MediaType.audio,
      );
      expect(a, isNot(c));
    });
  });
}
