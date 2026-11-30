import 'dart:io';

import 'package:downloader/models/download_item.dart';
import 'package:downloader/services/download_manager.dart';
import 'package:downloader/services/ytdlp_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_helpers.dart';

void main() {
  test('startDownload ينشئ عنصرًا جاريًا ويحفظه ويستدعي الخدمة', () async {
    final env = await buildTestManager();
    final item = await env.manager.startDownload(
      url: 'https://www.tiktok.com/@u/video/1',
      title: 'فيديو تيك توك',
      platform: 'TikTok',
      mediaType: MediaType.video,
      formatId: 'best',
      qualityLabel: 'الأفضل',
    );
    expect(item.status, DownloadStatus.downloading);
    expect(env.manager.items.single.id, item.id);
    expect(env.service.startedDownloads, contains(item.id));
    final stored = await env.database.getDownload(item.id);
    expect(stored?.title, 'فيديو تيك توك');
    await env.service.dispose();
    await env.database.close();
  });

  test('حدث تقدّم يحدّث النسبة والسرعة والوقت المتبقي', () async {
    final env = await buildTestManager();
    final item = await env.manager.startDownload(
      url: 'https://example.com/v',
      title: 'فيديو',
      platform: 'YouTube',
      mediaType: MediaType.video,
      formatId: '137+140',
      qualityLabel: '1080p',
      totalBytes: 10 * 1024 * 1024,
    );
    env.service.progressController.add(
      DownloadProgress(
        processId: item.id,
        progress: 50,
        etaInSeconds: 20,
        totalBytes: 10 * 1024 * 1024,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    final updated = env.manager.items.single;
    expect(updated.progress, 50);
    expect(updated.etaInSeconds, 20);
    expect(updated.status, DownloadStatus.downloading);
    await env.service.dispose();
    await env.database.close();
  });

  test('حدث اكتمال يحفظ المسار النهائي الدقيق للملف', () async {
    final env = await buildTestManager();
    final item = await env.manager.startDownload(
      url: 'https://example.com/v',
      title: 'فيديو',
      platform: 'YouTube',
      mediaType: MediaType.video,
      formatId: 'best',
      qualityLabel: 'الأفضل',
    );
    // المرحلة 5: الاكتمال يُتحقق من وجود الملف فعليًا — ننشئ ملفًا
    // حقيقيًا في مسار مؤقت ونمرّر مساره في الحدث.
    final realPath =
        '${Directory.systemTemp.path}/tahmeel_p5_test_video.mp4';
    await File(realPath).writeAsBytes([1, 2, 3]);
    env.service.progressController.add(
      DownloadProgress(
        processId: item.id,
        progress: 100,
        status: 'completed',
        filePath: realPath,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final done = env.manager.items.single;
    expect(done.status, DownloadStatus.completed);
    expect(done.filePath, realPath);
    expect(done.resolvedFilePath, realPath);
    expect(done.fileSize, 3);
    // والمسار محفوظ في قاعدة البيانات أيضًا.
    final stored = await env.database.getDownload(item.id);
    expect(stored?.filePath, done.filePath);
    await File(realPath).delete();
    await env.service.dispose();
    await env.database.close();
  });

  test('حدث اكتمال بلا مسار يتحقق من المسار المقدّر', () async {
    final env = await buildTestManager();
    final item = await env.manager.startDownload(
      url: 'https://example.com/v',
      title: 'فيديو',
      platform: 'YouTube',
      mediaType: MediaType.video,
      formatId: 'best',
      qualityLabel: 'الأفضل',
    );
    // بلا filePath يُتحقق من المسار المقدّر outputPath/title.
    final fallbackPath = '${Directory.systemTemp.path}/فيديو';
    await File(fallbackPath).writeAsBytes([1, 2, 3, 4]);
    env.service.progressController.add(
      DownloadProgress(processId: item.id, progress: 100, status: 'completed'),
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final done = env.manager.items.single;
    expect(done.status, DownloadStatus.completed);
    expect(done.filePath, fallbackPath);
    expect(done.resolvedFilePath, fallbackPath);
    await File(fallbackPath).delete();
    await env.service.dispose();
    await env.database.close();
  });

  test('حدث اكتمال بملف مفقود يحوّل العنصر إلى فاشل', () async {
    final env = await buildTestManager();
    final item = await env.manager.startDownload(
      url: 'https://example.com/v',
      title: 'فيديو',
      platform: 'YouTube',
      mediaType: MediaType.video,
      formatId: 'best',
      qualityLabel: 'الأفضل',
    );
    // مسار لا يوجد على القرص إطلاقًا — لا يُوسم مكتملًا أبدًا.
    env.service.progressController.add(
      DownloadProgress(
        processId: item.id,
        progress: 100,
        status: 'completed',
        filePath: '${Directory.systemTemp.path}/tahmeel_p5_missing_xyz.mp4',
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final done = env.manager.items.single;
    expect(done.status, DownloadStatus.failed);
    expect(done.error, isNotNull);
    await env.service.dispose();
    await env.database.close();
  });

  test('حدث فشل برسالة إنجليزية خام تُترجم إلى عربية', () async {
    final env = await buildTestManager();
    final item = await env.manager.startDownload(
      url: 'https://example.com/v',
      title: 'فيديو',
      platform: 'YouTube',
      mediaType: MediaType.video,
      formatId: 'best',
      qualityLabel: 'الأفضل',
    );
    env.service.progressController.add(
      DownloadProgress(
        processId: item.id,
        progress: 0,
        status: 'failed',
        error: 'ERROR: This video is private',
      ),
    );
    await Future<void>.delayed(Duration.zero);
    final failed = env.manager.items.single;
    expect(failed.status, DownloadStatus.failed);
    expect(
      failed.error,
      'هذا المحتوى خاص أو يتطلب تسجيل الدخول، وهو غير مدعوم في هذا الإصدار',
    );
    await env.service.dispose();
    await env.database.close();
  });

  test('startDownload بصيغة MP3 يحفظ audioFormat ويمرّره للخدمة', () async {
    final env = await buildTestManager();
    final item = await env.manager.startDownload(
      url: 'https://example.com/v',
      title: 'صوت',
      platform: 'YouTube',
      mediaType: MediaType.audio,
      formatId: '140',
      audioFormat: 'mp3',
      qualityLabel: 'MP3',
    );
    expect(item.audioFormat, 'mp3');
    expect(env.service.startedAudioFormats, ['mp3']);
    expect(env.service.startedFormatIds, ['140']);
    // الاستئناف يعيد تمرير صيغة الاستخراج نفسها.
    await env.manager.pauseDownload(item.id);
    await env.manager.resumeDownload(item.id);
    expect(env.service.startedAudioFormats, ['mp3', 'mp3']);
    await env.service.dispose();
    await env.database.close();
  });

  test('حدث فشل يحوّل العنصر إلى فاشل مع رسالة الخطأ', () async {
    final env = await buildTestManager();
    final item = await env.manager.startDownload(
      url: 'https://example.com/v',
      title: 'فيديو',
      platform: 'YouTube',
      mediaType: MediaType.video,
      formatId: 'best',
      qualityLabel: 'الأفضل',
    );
    env.service.progressController.add(
      DownloadProgress(
        processId: item.id,
        progress: 0,
        status: 'failed',
        error: 'انقطع الاتصال',
      ),
    );
    await Future<void>.delayed(Duration.zero);
    final failed = env.manager.items.single;
    expect(failed.status, DownloadStatus.failed);
    expect(failed.error, 'انقطع الاتصال');
    await env.service.dispose();
    await env.database.close();
  });

  test('إيقاف مؤقت يستدعي إيقاف الجسر ويبقي العنصر متوقفًا', () async {
    final env = await buildTestManager();
    final item = await env.manager.startDownload(
      url: 'https://example.com/v',
      title: 'فيديو',
      platform: 'YouTube',
      mediaType: MediaType.video,
      formatId: 'best',
      qualityLabel: 'الأفضل',
    );
    await env.manager.pauseDownload(item.id);
    // المرحلة 5: الإيقاف يقتل العملية دون حذف الجزئي — لا يمر عبر
    // cancelDownload إطلاقًا.
    expect(env.service.pausedDownloads, contains(item.id));
    expect(env.service.cancelledDownloads, isNot(contains(item.id)));
    expect(env.manager.items.single.status, DownloadStatus.paused);
    await env.service.dispose();
    await env.database.close();
  });

  test('استئناف يعيد بدء التحميل، وإلغاء يحوّله إلى ملغى', () async {
    final env = await buildTestManager();
    final item = await env.manager.startDownload(
      url: 'https://example.com/v',
      title: 'فيديو',
      platform: 'YouTube',
      mediaType: MediaType.video,
      formatId: 'best',
      qualityLabel: 'الأفضل',
    );
    await env.manager.pauseDownload(item.id);
    await env.manager.resumeDownload(item.id);
    expect(env.manager.items.single.status, DownloadStatus.downloading);
    expect(env.service.startedDownloads.length, 2);
    await env.manager.cancelDownload(item.id);
    expect(env.manager.items.single.status, DownloadStatus.cancelled);
    await env.service.dispose();
    await env.database.close();
  });

  test('init يحوّل التحميلات الجارية القديمة إلى فاشلة', () async {
    final db = await openTestDatabase();
    await db.insertDownload(
      DownloadItem(
        id: 'dl_old',
        url: 'https://example.com/v',
        title: 'قديم',
        platform: 'YouTube',
        mediaType: MediaType.video,
        formatId: 'best',
        qualityLabel: 'الأفضل',
        outputPath: '/tmp',
        status: DownloadStatus.downloading,
        createdAt: DateTime.now(),
      ),
    );
    final service = FakeYtdlpService();
    final manager = DownloadManager(
      ytdlpService: service,
      database: db,
      downloadsDir: '/tmp',
    );
    await manager.init();
    expect(manager.items.single.status, DownloadStatus.failed);
    await service.dispose();
    await db.close();
  });
}
