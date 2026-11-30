import 'dart:io';

import 'package:downloader/l10n/strings_ar.dart';
import 'package:downloader/models/download_item.dart';
import 'package:downloader/services/download_manager.dart';
import 'package:downloader/services/ytdlp_service.dart';
import 'package:downloader/utils/ytdlp_errors.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_helpers.dart';

/// مهلة انتظار أحداث البث/المؤقتات في هذه الاختبارات (بيئة حقيقية).
const _settle = Duration(milliseconds: 100);

Future<DownloadItem> _start(
  DownloadManager manager, {
  String url = 'https://example.com/v',
  String title = 'فيديو',
  String platform = 'YouTube',
  String formatId = 'best',
  String qualityLabel = 'الأفضل',
}) => manager.startDownload(
  url: url,
  title: title,
  platform: platform,
  mediaType: MediaType.video,
  formatId: formatId,
  qualityLabel: qualityLabel,
);

void _failWithNetwork(FakeYtdlpService service, String id) {
  service.progressController.add(
    DownloadProgress(
      processId: id,
      progress: 0,
      status: 'failed',
      error: 'ERROR: [Errno 101] Network is unreachable',
    ),
  );
}

void main() {
  group('isTransientError', () {
    test('أخطاء الشبكة عابرة', () {
      expect(
        isTransientError('ERROR: [Errno 101] Network is unreachable'),
        isTrue,
      );
      expect(isTransientError('Connection timed out'), isTrue);
      expect(isTransientError('Temporary failure in name resolution'), isTrue);
    });

    test('حدّ الطلبات وأخطاء الخادم 5xx عابرة', () {
      expect(
        isTransientError('ERROR: HTTP Error 429: Too Many Requests'),
        isTrue,
      );
      expect(
        isTransientError('ERROR: HTTP Error 503: Service Unavailable'),
        isTrue,
      );
      expect(isTransientError('HTTP Error 502: Bad Gateway'), isTrue);
    });

    test('الأخطاء الدائمة ليست عابرة', () {
      expect(isTransientError('ERROR: This video is private'), isFalse);
      expect(
        isTransientError('ERROR: Requested format is not available'),
        isFalse,
      );
      expect(isTransientError('ERROR: Unsupported URL'), isFalse);
      expect(isTransientError(''), isFalse);
      expect(isTransientError(null), isFalse);
    });

    test('رسالة الشبكة العربية المترجمة عابرة، وغيرها لا', () {
      expect(isTransientError(StringsAr.errorNetwork), isTrue);
      expect(isTransientError('انقطع الاتصال'), isFalse);
      expect(isTransientError(StringsAr.errorPrivateContent), isFalse);
    });
  });

  group('الإيقاف المؤقت والاستئناف الحقيقي', () {
    test('الإيقاف يستدعي pauseDownload لا cancelDownload', () async {
      final env = await buildTestManager();
      final item = await _start(env.manager);
      await env.manager.pauseDownload(item.id);
      expect(env.service.pausedDownloads, contains(item.id));
      expect(env.service.cancelledDownloads, isEmpty);
      expect(env.manager.items.single.status, DownloadStatus.paused);
      await env.service.dispose();
      await env.database.close();
    });

    test('الاستئناف يمرّر resume:true ويحافظ على التقدّم', () async {
      final env = await buildTestManager();
      final item = await _start(env.manager);
      env.service.progressController.add(
        DownloadProgress(processId: item.id, progress: 45),
      );
      await Future<void>.delayed(_settle);
      expect(env.manager.items.single.progress, 45);
      await env.manager.pauseDownload(item.id);
      expect(env.manager.items.single.progress, 45);
      await env.manager.resumeDownload(item.id);
      expect(env.manager.items.single.status, DownloadStatus.downloading);
      expect(env.manager.items.single.progress, 45);
      expect(env.service.startedDownloads.length, 2);
      expect(env.service.startedResumeFlags, [false, true]);
      expect(env.service.startedDownloads.last, item.id);
      await env.service.dispose();
      await env.database.close();
    });

    test('حدث paused من الجسر يحافظ على التقدّم', () async {
      final env = await buildTestManager();
      final item = await _start(env.manager);
      env.service.progressController.add(
        DownloadProgress(processId: item.id, progress: 62),
      );
      await Future<void>.delayed(_settle);
      env.service.progressController.add(
        DownloadProgress(processId: item.id, progress: 0, status: 'paused'),
      );
      await Future<void>.delayed(_settle);
      final paused = env.manager.items.single;
      expect(paused.status, DownloadStatus.paused);
      expect(paused.progress, 62);
      await env.service.dispose();
      await env.database.close();
    });

    test('الاستئناف من فشل يمرّر resume:true', () async {
      final env = await buildTestManager();
      final item = await _start(env.manager);
      env.service.progressController.add(
        DownloadProgress(
          processId: item.id,
          progress: 0,
          status: 'failed',
          error: 'ERROR: This video is private',
        ),
      );
      await Future<void>.delayed(_settle);
      expect(env.manager.items.single.status, DownloadStatus.failed);
      await env.manager.resumeDownload(item.id);
      expect(env.service.startedResumeFlags, [false, true]);
      await env.service.dispose();
      await env.database.close();
    });
  });

  group('إعادة المحاولة التلقائية', () {
    test('خطأ شبكة يُجدول إعادة تلقائية ثم يستأنف', () async {
      final env = await buildTestManager(
        retryBackoffs: const [
          Duration(milliseconds: 300),
          Duration(milliseconds: 300),
        ],
      );
      final item = await _start(env.manager);
      _failWithNetwork(env.service, item.id);
      // قبل انتهاء المهلة (300ms) يجب أن تكون الحالة retrying.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final retrying = env.manager.items.single;
      expect(retrying.status, DownloadStatus.retrying);
      expect(env.manager.retryCountFor(item.id), 1);
      // بعد المهلة تُستأنف المحاولة تلقائيًا مع resume:true.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(env.service.startedDownloads.length, 2);
      expect(env.service.startedResumeFlags, [false, true]);
      expect(env.manager.items.single.status, DownloadStatus.downloading);
      await env.service.dispose();
      await env.database.close();
    });

    test('بعد استنفاد المهل يفشل نهائيًا دون محاولات أخرى', () async {
      final env = await buildTestManager(
        retryBackoffs: const [
          Duration(milliseconds: 20),
          Duration(milliseconds: 20),
        ],
      );
      final item = await _start(env.manager);
      for (var attempt = 0; attempt < 3; attempt++) {
        _failWithNetwork(env.service, item.id);
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
      expect(env.manager.items.single.status, DownloadStatus.failed);
      // محاولتان تلقائيتان فقط (بدء أولي + محاولتان) ثم توقف.
      expect(env.service.startedDownloads.length, 3);
      expect(env.manager.retryCountFor(item.id), 2);
      await env.service.dispose();
      await env.database.close();
    });

    test('خطأ دائم يفشل فورًا دون أي إعادة تلقائية', () async {
      final env = await buildTestManager(
        retryBackoffs: const [Duration(milliseconds: 20)],
      );
      final item = await _start(env.manager);
      env.service.progressController.add(
        DownloadProgress(
          processId: item.id,
          progress: 0,
          status: 'failed',
          error: 'ERROR: This video is private',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(env.manager.items.single.status, DownloadStatus.failed);
      expect(env.service.startedDownloads.length, 1);
      await env.service.dispose();
      await env.database.close();
    });

    test('إعادة يدوية تلغي الإعادة التلقائية المعلّقة', () async {
      final env = await buildTestManager(
        retryBackoffs: const [Duration(milliseconds: 400)],
      );
      final item = await _start(env.manager);
      _failWithNetwork(env.service, item.id);
      await Future<void>.delayed(_settle);
      expect(env.manager.items.single.status, DownloadStatus.retrying);
      await env.manager.retryDownload(item.id);
      expect(env.service.startedDownloads.length, 2);
      // المهلة التلقائية أُلغيت — لا بدء ثالث بعد 400ms.
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(env.service.startedDownloads.length, 2);
      await env.service.dispose();
      await env.database.close();
    });
  });

  group('الطابور والتزامن', () {
    test('حد التزامن 2: تحميلان جاريان والباقي منتظر', () async {
      final env = await buildTestManager(
        maxConcurrent: 2,
        fileSizeChecker: (_) => 1024,
      );
      final a = await _start(env.manager, title: 'أ');
      final b = await _start(env.manager, title: 'ب');
      final c = await _start(env.manager, title: 'ج');
      final d = await _start(env.manager, title: 'د');
      expect(env.service.startedDownloads.length, 2);
      expect(env.service.startedDownloads, containsAll([a.id, b.id]));
      expect(env.manager.items.length, 4);
      expect(
        env.manager.items
            .where((i) => i.status == DownloadStatus.downloading)
            .length,
        2,
      );
      expect(
        env.manager.items
            .where((i) => i.status == DownloadStatus.queued)
            .length,
        2,
      );
      // اكتمال الأول يحرّر خانة فيبدأ الأقدم انتظارًا.
      env.service.progressController.add(
        DownloadProgress(processId: a.id, progress: 100, status: 'completed'),
      );
      await Future<void>.delayed(_settle);
      expect(env.service.startedDownloads.length, 3);
      expect(env.service.startedDownloads, contains(c.id));
      expect(env.service.startedDownloads, isNot(contains(d.id)));
      await env.service.dispose();
      await env.database.close();
    });

    test('الإيقاف المؤقت يحرّر خانة فيبدأ التالي', () async {
      final env = await buildTestManager(maxConcurrent: 1);
      final a = await _start(env.manager, title: 'أ');
      final b = await _start(env.manager, title: 'ب');
      expect(env.service.startedDownloads, [a.id]);
      expect(
        env.manager.items
            .firstWhere((i) => i.id == b.id)
            .status,
        DownloadStatus.queued,
      );
      await env.manager.pauseDownload(a.id);
      expect(env.service.startedDownloads, [a.id, b.id]);
      expect(
        env.manager.items
            .firstWhere((i) => i.id == b.id)
            .status,
        DownloadStatus.downloading,
      );
      await env.service.dispose();
      await env.database.close();
    });

    test('رفع حد التزامن من الإعدادات يضخ الطابور', () async {
      final env = await buildTestManager(maxConcurrent: 1);
      final a = await _start(env.manager, title: 'أ');
      final b = await _start(env.manager, title: 'ب');
      expect(env.service.startedDownloads, [a.id]);
      await env.manager.setMaxConcurrent(2);
      expect(env.manager.maxConcurrent, 2);
      expect(env.service.startedDownloads, [a.id, b.id]);
      final saved = await env.database.getSetting(
        DownloadManager.maxConcurrentSettingKey,
      );
      expect(saved, '2');
      await env.service.dispose();
      await env.database.close();
    });
  });

  group('حذف الملفات الجزئية عند الإلغاء', () {
    test('إلغاء تحميل جارٍ يستدعي cancelDownload الأصلي', () async {
      final env = await buildTestManager();
      final item = await _start(env.manager);
      await env.manager.cancelDownload(item.id);
      expect(env.service.cancelledDownloads, contains(item.id));
      expect(env.manager.items.single.status, DownloadStatus.cancelled);
      await env.service.dispose();
      await env.database.close();
    });

    test('إلغاء عنصر متوقف يحذف جزئيه دون cancelDownload', () async {
      final env = await buildTestManager();
      final item = await _start(env.manager);
      await env.manager.pauseDownload(item.id);
      await env.manager.cancelDownload(item.id);
      expect(env.service.deletedPartials, contains(item.id));
      expect(env.service.cancelledDownloads, isNot(contains(item.id)));
      expect(env.manager.items.single.status, DownloadStatus.cancelled);
      await env.service.dispose();
      await env.database.close();
    });

    test('إلغاء عنصر فاشل يحذف جزئيه', () async {
      final env = await buildTestManager();
      final item = await _start(env.manager);
      env.service.progressController.add(
        DownloadProgress(
          processId: item.id,
          progress: 0,
          status: 'failed',
          error: 'ERROR: This video is private',
        ),
      );
      await Future<void>.delayed(_settle);
      await env.manager.cancelDownload(item.id);
      expect(env.service.deletedPartials, contains(item.id));
      await env.service.dispose();
      await env.database.close();
    });
  });

  group('سلامة الاكتمال', () {
    test('اكتمال بملف فارغ (0 بايت) يُوسم فاشلًا', () async {
      final env = await buildTestManager(fileSizeChecker: (_) => 0);
      final item = await _start(env.manager);
      env.service.progressController.add(
        DownloadProgress(
          processId: item.id,
          progress: 100,
          status: 'completed',
          filePath: '/tmp/fake.mp4',
        ),
      );
      await Future<void>.delayed(_settle);
      final done = env.manager.items.single;
      expect(done.status, DownloadStatus.failed);
      expect(done.error, StringsAr.errorFileNotFound);
      await env.service.dispose();
      await env.database.close();
    });

    test('اكتمال بملف حقيقي يُوسم مكتملًا بحجمه', () async {
      final env = await buildTestManager();
      final item = await _start(env.manager);
      final realPath =
          '${Directory.systemTemp.path}/tahmeel_p5_real.mp4';
      await File(realPath).writeAsBytes([1, 2, 3, 4, 5]);
      env.service.progressController.add(
        DownloadProgress(
          processId: item.id,
          progress: 100,
          status: 'completed',
          filePath: realPath,
        ),
      );
      await Future<void>.delayed(_settle);
      final done = env.manager.items.single;
      expect(done.status, DownloadStatus.completed);
      expect(done.fileSize, 5);
      await File(realPath).delete();
      await env.service.dispose();
      await env.database.close();
    });
  });

  group('انقطاع الشبكة', () {
    test('انقطاع الاتصال يوقف الجاري ويعيدها عند عودته', () async {
      final monitor = FakeConnectivityMonitor(initialOnline: true);
      final env = await buildTestManager(connectivityMonitor: monitor);
      final item = await _start(env.manager);
      expect(env.manager.items.single.status, DownloadStatus.downloading);
      monitor.setOnline(false);
      await Future<void>.delayed(_settle);
      final paused = env.manager.items.single;
      expect(paused.status, DownloadStatus.paused);
      expect(paused.error, StringsAr.errorNetwork);
      expect(env.service.pausedDownloads, contains(item.id));
      monitor.setOnline(true);
      await Future<void>.delayed(_settle);
      expect(env.manager.items.single.status, DownloadStatus.downloading);
      expect(env.service.startedDownloads.length, 2);
      expect(env.service.startedResumeFlags, [false, true]);
      monitor.dispose();
      await env.service.dispose();
      await env.database.close();
    });

    test('عناصر منتظرة لا تبدأ أثناء انقطاع الاتصال', () async {
      final monitor = FakeConnectivityMonitor(initialOnline: false);
      final env = await buildTestManager(connectivityMonitor: monitor);
      final item = await _start(env.manager);
      await Future<void>.delayed(_settle);
      // بلا اتصال يبقى العنصر منتظرًا ولا يصل إلى الجسر الأصلي.
      expect(env.manager.items.single.status, DownloadStatus.queued);
      expect(env.service.startedDownloads, isEmpty);
      monitor.setOnline(true);
      await Future<void>.delayed(_settle);
      expect(env.manager.items.single.status, DownloadStatus.downloading);
      expect(env.service.startedDownloads, contains(item.id));
      monitor.dispose();
      await env.service.dispose();
      await env.database.close();
    });
  });
}
