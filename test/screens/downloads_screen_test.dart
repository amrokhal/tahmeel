import 'package:downloader/l10n/strings_ar.dart';
import 'package:downloader/models/download_item.dart';
import 'package:downloader/screens/downloads_screen.dart';
import 'package:downloader/services/ytdlp_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test_helpers.dart';

void main() {
  testWidgets('الحالة الفارغة', (WidgetTester tester) async {
    final env = await runRealAsync(tester, buildTestManager);
    await tester.pumpWidget(
      wrapForTest(DownloadsScreen(downloadManager: env.manager)),
    );
    await tester.pump();
    expect(find.text(StringsAr.downloadsEmpty), findsOneWidget);
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });

  testWidgets('تحميل جارٍ: نسبة وأزرار إيقاف وإلغاء', (
    WidgetTester tester,
  ) async {
    final env = await runRealAsync(tester, buildTestManager);
    final item = await runRealAsync(tester, () => env.manager.startDownload(
        url: 'https://example.com/v',
        title: 'فيديو جارٍ',
        platform: 'YouTube',
        mediaType: MediaType.video,
        formatId: 'best',
        qualityLabel: '720p',
        totalBytes: 1000000,
      ),
    );
    env.service.progressController.add(
      DownloadProgress(
        processId: item.id,
        progress: 45,
        etaInSeconds: 30,
        totalBytes: 1000000,
      ),
    );
    await tester.pumpWidget(
      wrapForTest(DownloadsScreen(downloadManager: env.manager)),
    );
    await tester.pump();
    await flushRealAsync(tester);
    expect(find.text('فيديو جارٍ'), findsOneWidget);
    expect(find.text('45%'), findsOneWidget);
    expect(find.text(StringsAr.pause), findsOneWidget);
    expect(find.text(StringsAr.cancel), findsOneWidget);
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });

  testWidgets('متوقف مؤقتًا: زر استئناف؛ فاشل: زر إعادة محاولة', (
    WidgetTester tester,
  ) async {
    final env = await runRealAsync(tester, buildTestManager);
    final paused = await runRealAsync(tester, () => env.manager.startDownload(
        url: 'https://example.com/a',
        title: 'فيديو متوقف',
        platform: 'TikTok',
        mediaType: MediaType.video,
        formatId: 'best',
        qualityLabel: '720p',
      ),
    );
    await runRealAsync(tester, () => env.manager.pauseDownload(paused.id));
    final failed = await runRealAsync(tester, () => env.manager.startDownload(
        url: 'https://example.com/b',
        title: 'فيديو فاشل',
        platform: 'Instagram',
        mediaType: MediaType.video,
        formatId: 'best',
        qualityLabel: '720p',
      ),
    );
    env.service.progressController.add(
      DownloadProgress(
        processId: failed.id,
        progress: 0,
        status: 'failed',
        error: 'انقطع الاتصال',
      ),
    );
    await tester.pumpWidget(
      wrapForTest(DownloadsScreen(downloadManager: env.manager)),
    );
    await tester.pump();
    await flushRealAsync(tester);
    expect(find.text('فيديو متوقف'), findsOneWidget);
    expect(find.text('فيديو فاشل'), findsOneWidget);
    expect(find.text(StringsAr.resume), findsOneWidget);
    expect(find.text(StringsAr.retry), findsOneWidget);
    expect(find.text('انقطع الاتصال'), findsOneWidget);
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });

  testWidgets('خطأ شبكة يعرض حالة "ستُعاد المحاولة" وزر إعادة', (
    WidgetTester tester,
  ) async {
    final env = await runRealAsync(
      tester,
      () => buildTestManager(
        retryBackoffs: const [Duration(minutes: 10)],
      ),
    );
    final item = await runRealAsync(tester, () => env.manager.startDownload(
        url: 'https://example.com/v',
        title: 'فيديو شبكة',
        platform: 'YouTube',
        mediaType: MediaType.video,
        formatId: 'best',
        qualityLabel: '720p',
      ),
    );
    env.service.progressController.add(
      DownloadProgress(
        processId: item.id,
        progress: 0,
        status: 'failed',
        error: 'ERROR: [Errno 101] Network is unreachable',
      ),
    );
    await tester.pumpWidget(
      wrapForTest(DownloadsScreen(downloadManager: env.manager)),
    );
    await tester.pump();
    await flushRealAsync(tester);
    expect(find.text('فيديو شبكة'), findsOneWidget);
    expect(find.text(StringsAr.retrying), findsOneWidget);
    expect(find.textContaining(StringsAr.autoRetryScheduled), findsOneWidget);
    expect(find.textContaining(StringsAr.retryAttempt(1, 1)), findsOneWidget);
    expect(find.text(StringsAr.retry), findsOneWidget);
    expect(find.text(StringsAr.cancel), findsOneWidget);
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });

  testWidgets('عنصر منتظر يعرض شارة "في الانتظار"', (
    WidgetTester tester,
  ) async {
    final env = await runRealAsync(
      tester,
      () => buildTestManager(maxConcurrent: 1),
    );
    await runRealAsync(tester, () => env.manager.startDownload(
        url: 'https://example.com/a',
        title: 'فيديو أول',
        platform: 'YouTube',
        mediaType: MediaType.video,
        formatId: 'best',
        qualityLabel: '720p',
      ),
    );
    await runRealAsync(tester, () => env.manager.startDownload(
        url: 'https://example.com/b',
        title: 'فيديو منتظر',
        platform: 'TikTok',
        mediaType: MediaType.video,
        formatId: 'best',
        qualityLabel: '720p',
      ),
    );
    await tester.pumpWidget(
      wrapForTest(DownloadsScreen(downloadManager: env.manager)),
    );
    await tester.pump();
    await flushRealAsync(tester);
    expect(find.text('فيديو منتظر'), findsOneWidget);
    expect(find.text(StringsAr.queued), findsOneWidget);
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });
}
