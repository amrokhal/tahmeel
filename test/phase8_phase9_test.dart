import 'dart:io';

import 'package:downloader/l10n/strings_ar.dart';
import 'package:downloader/main.dart';
import 'package:downloader/models/download_item.dart';
import 'package:downloader/models/media_info.dart';
import 'package:downloader/screens/analysis_screen.dart';
import 'package:downloader/screens/library_screen.dart';
import 'package:downloader/screens/home_screen.dart';
import 'package:downloader/services/clipboard_service.dart';
import 'package:downloader/services/download_manager.dart';
import 'package:downloader/services/ytdlp_service.dart';
import 'package:downloader/utils/download_options.dart';
import 'package:downloader/utils/formatters.dart';
import 'package:downloader/utils/safe_filename.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_app_database.dart';
import 'test_helpers.dart';

void main() {
  group('أمان: تنظيف أسماء الملفات (المرحلة 9)', () {
    test('عنوان فيه ../ لا يخرج من مجلد التحميلات', () {
      const outputPath = '/storage/emulated/0/Download/Tahmeel';
      final item = DownloadItem(
        id: 'dl_x',
        url: 'https://example.com/v',
        title: '../../secret',
        platform: 'TikTok',
        mediaType: MediaType.video,
        formatId: 'best',
        qualityLabel: 'الأفضل',
        outputPath: outputPath,
        status: DownloadStatus.completed,
        createdAt: DateTime(2026, 11, 29),
      );
      final resolved = item.resolvedFilePath;
      // مسار من مقطع واحد داخل مجلد التحميلات — بلا صعود لمجلد أب.
      expect(resolved.startsWith('$outputPath/'), isTrue);
      final segments = resolved.split('/');
      expect(segments.length, outputPath.split('/').length + 1);
      expect(resolved.contains('/../'), isFalse);
    });

    test('sanitizeFileName: فواصل ومحارف تحكم ونقاط', () {
      expect(sanitizeFileName('a/b\\c'), 'a_b_c');
      expect(sanitizeFileName('عنوان: فيديو\tجديد'), 'عنوان: فيديو_جديد');
      expect(sanitizeFileName('...'), 'تحميل');
      expect(sanitizeFileName(''), 'تحميل');
      expect(sanitizeFileName('   '), 'تحميل');
      expect(sanitizeFileName('فيديو تجريبي'), 'فيديو تجريبي');
    });

    test('sanitizeFileName: عنوان طويل جدًا يُقصّ إلى 200 محرف', () {
      final long = 'أ' * 250;
      final cleaned = sanitizeFileName(long);
      expect(cleaned.length, lessThanOrEqualTo(200));
      expect(cleaned, 'أ' * 200);
    });
  });

  group('أمان: أرقام JSON غير الموثوقة (المرحلة 9)', () {
    test('حجم ضخم محدود يُقصّ إلى int64 الأقصى دون رمي', () {
      final format = MediaFormat.fromJson(<String, dynamic>{
        'format_id': '137',
        'ext': 'mp4',
        'height': 1080,
        'filesize': 1e30,
      });
      expect(format.filesize, 9223372036854775807);
    });

    test('قيم سالبة أو لانهائية أو NaN تُعامل كمفقودة', () {
      final format = MediaFormat.fromJson(<String, dynamic>{
        'format_id': '137',
        'ext': 'mp4',
        'height': -1080,
        'filesize': -5,
        'filesize_approx': double.infinity,
        'abr': double.nan,
      });
      expect(format.height, isNull);
      expect(format.filesize, isNull);
      expect(format.filesizeApprox, isNull);
      expect(format.abr, isNull);

      final info = MediaInfo.fromJson(<String, dynamic>{
        'id': 'x',
        'duration': -10,
      });
      expect(info.duration, isNull);
      final info2 = MediaInfo.fromJson(<String, dynamic>{
        'id': 'x',
        'duration': double.infinity,
      });
      expect(info2.duration, isNull);
    });

    test('saturatingAdd: جمع الحجمين لا يلتفّ إلى سالب', () {
      expect(saturatingAdd(9223372036854775807, 100), 9223372036854775807);
      expect(saturatingAdd(100, 200), 300);
    });

    test('خيارات الفيديو بحجوم ضخمة: الحجم الكلي غير سالب', () {
      final info = MediaInfo.fromJson(<String, dynamic>{
        'id': 'x',
        'formats': [
          <String, dynamic>{
            'format_id': '137',
            'ext': 'mp4',
            'height': 1080,
            'filesize': 9223372036854775807,
            'vcodec': 'avc1',
            'acodec': 'none',
          },
          <String, dynamic>{
            'format_id': '140',
            'ext': 'm4a',
            'filesize': 1000000,
            'vcodec': 'none',
            'acodec': 'mp4a',
            'abr': 128,
          },
        ],
      });
      final options = buildVideoOptions(info);
      final merged = options.firstWhere((o) => o.formatId == '137+140');
      expect(merged.totalBytes, 9223372036854775807);
      expect(merged.totalBytes! > 0, isTrue);
    });

    test('formatDuration مع Infinity أو قيمة ضخمة لا يرمي', () {
      expect(Formatters.formatDuration(double.infinity), '');
      expect(Formatters.formatDuration(double.nan), '');
      // قيمة ضخمة محدودة: تُنسَّق دون رمي (ساعات هائلة، لكن بلا انهيار).
      expect(() => Formatters.formatDuration(1e30), returnsNormally);
    });
  });

  group('أمان: إدخال الرابط (المرحلة 9)', () {
    test('رابط أطول من الحد الأقصى يُرفض', () {
      final huge = 'https://example.com/${'a' * 5000}';
      expect(ClipboardService.extractUrl(huge), isNull);
      expect(
        ClipboardService.extractUrl('https://www.tiktok.com/@u/video/1'),
        'https://www.tiktok.com/@u/video/1',
      );
    });
  });

  group('أداء: خنق كتابات تقدّم التحميل (المرحلة 9)', () {
    test('20 حدث تقدّم متتاليًا: الذاكرة فورية، والقاعدة تُكتب مرة واحدة',
        () async {
      final database = FakeAppDatabase();
      final service = FakeYtdlpService();
      final manager = DownloadManager(
        ytdlpService: service,
        database: database,
        downloadsDir: Directory.systemTemp.path,
      );
      await manager.init();
      final item = await manager.startDownload(
        url: 'https://example.com/v',
        title: 'فيديو',
        platform: 'YouTube',
        mediaType: MediaType.video,
        formatId: 'best',
        qualityLabel: 'الأفضل',
        totalBytes: 10 * 1024 * 1024,
      );
      final writesAfterStart = database.updateDownloadCallCount;
      // 20 حدث تقدّم في أقل من ثانية.
      for (var i = 1; i <= 20; i++) {
        service.progressController.add(
          DownloadProgress(
            processId: item.id,
            progress: (i * 5).toDouble(),
            totalBytes: 10 * 1024 * 1024,
          ),
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
      // الذاكرة تعكس آخر حدث فورًا.
      expect(manager.items.single.progress, 100);
      // لكن كتابات قاعدة البيانات مخنوقة: انتقال الحالة + أول تقدّم فقط.
      expect(
        database.updateDownloadCallCount - writesAfterStart,
        lessThanOrEqualTo(1),
      );
      // حدث نهائي (اكتمال) يُحفظ فورًا دائمًا.
      final realPath = '${Directory.systemTemp.path}/فيديو';
      File(realPath).writeAsBytesSync([1, 2, 3]);
      addTearDown(() {
        if (File(realPath).existsSync()) File(realPath).deleteSync();
      });
      final beforeComplete = database.updateDownloadCallCount;
      service.progressController.add(
        DownloadProgress(
          processId: item.id,
          progress: 100,
          status: 'completed',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(manager.items.single.status, DownloadStatus.completed);
      expect(database.updateDownloadCallCount, beforeComplete + 1);
      final stored = await database.getDownload(item.id);
      expect(stored?.status, DownloadStatus.completed);
      await service.dispose();
    });
  });

  group('أداء: الرئيسية لا تقرأ قاعدة البيانات عند أحداث التقدّم', () {
    testWidgets('التقدّم لا يعيد تحميل "أحدث التحميلات"، والاكتمال يحدّثها',
        (WidgetTester tester) async {
      // نافذة اختبار طويلة حتى تبقى كل أقسام الرئيسية مرئية دون
      // تمرير (ListView يبني المرئي فقط؛ ظهور بطاقة النشط يدفع
      // قسم "الأحدث" أسفل الطي في النافذة الافتراضية).
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final database = FakeAppDatabase();
      await database.insertDownload(
        DownloadItem(
          id: 'dl_old',
          url: 'https://example.com/old',
          title: 'فيديو قديم',
          platform: 'YouTube',
          mediaType: MediaType.video,
          formatId: 'best',
          qualityLabel: 'الأفضل',
          outputPath: Directory.systemTemp.path,
          status: DownloadStatus.completed,
          createdAt: DateTime(2026, 11, 29, 10),
        ),
      );
      final service = FakeYtdlpService();
      final manager = DownloadManager(
        ytdlpService: service,
        database: database,
        downloadsDir: Directory.systemTemp.path,
      );
      await runRealAsync(tester, manager.init);
      await tester.pumpWidget(
        wrapForTest(
          HomeScreen(
            downloadManager: manager,
            database: database,
            ytdlpService: service,
            onGoToDownloads: () {},
          ),
        ),
      );
      await tester.pump();
      await flushRealAsync(tester);
      expect(find.text('فيديو قديم'), findsOneWidget);
      // الرئيسية لا تستعلم قاعدة البيانات إطلاقًا لقسم "الأحدث".
      expect(database.getRecentCompletedCallCount, 0);

      final item = await manager.startDownload(
        url: 'https://example.com/v',
        title: 'فيديو',
        platform: 'YouTube',
        mediaType: MediaType.video,
        formatId: 'best',
        qualityLabel: 'الأفضل',
      );
      for (var i = 1; i <= 10; i++) {
        service.progressController.add(
          DownloadProgress(
            processId: item.id,
            progress: (i * 10).toDouble(),
          ),
        );
      }
      await tester.pump();
      await flushRealAsync(tester);
      // 10 أحداث تقدّم: بلا أي استعلام قاعدة بيانات، والقائمة لم تتغير.
      expect(database.getRecentCompletedCallCount, 0);
      expect(find.text('فيديو قديم'), findsOneWidget);

      // الاكتمال يحدّث القائمة فورًا من ذاكرة المدير.
      final realPath = '${Directory.systemTemp.path}/فيديو';
      await tester.runAsync(
        () => File(realPath).writeAsBytes([1, 2, 3]),
      );
      addTearDown(() {
        if (File(realPath).existsSync()) File(realPath).deleteSync();
      });
      service.progressController.add(
        DownloadProgress(
          processId: item.id,
          progress: 100,
          status: 'completed',
        ),
      );
      await tester.pump();
      await flushRealAsync(tester);
      expect(database.getRecentCompletedCallCount, 0);
      expect(find.text('فيديو'), findsOneWidget);
      expect(find.text('فيديو قديم'), findsOneWidget);
      await service.dispose();
    });
  });

  group('أداء: مكتبة كبيرة وتنظيف سجلات قديمة (المرحلة 8/9)', () {
    test('قاعدة بيانات حقيقية: 100 سجل تُحمَّل كلها', () async {
      // 100 لا 500: كل إدخال معاملة منفصلة مع fsync على هذا الجهاز
      // (~60ms)، فـ 500 إدخال تتجاوز مهلة الاختبار. العدد يكفي
      // لإثبات تحميل كثير السجلات دفعة واحدة.
      final db = await openTestDatabase();
      for (var i = 0; i < 100; i++) {
        await db.insertDownload(
          DownloadItem(
            id: 'dl_$i',
            url: 'https://example.com/v$i',
            title: 'فيديو $i',
            platform: 'YouTube',
            mediaType: MediaType.video,
            formatId: 'best',
            qualityLabel: '720p',
            outputPath: '/tmp',
            status: DownloadStatus.completed,
            createdAt: DateTime(2026, 11, 29).add(Duration(minutes: i)),
          ),
        );
      }
      final all = await db.getAllDownloads();
      expect(all.length, 100);
      final recent = await db.getRecentCompleted(limit: 10);
      expect(recent.length, 10);
      expect(recent.first.title, 'فيديو 99');
      await db.close();
    });

    testWidgets('المكتبة تعرض 500 عنصر بعدّاد صحيح', (
      WidgetTester tester,
    ) async {
      // ملف حقيقي واحد تشير إليه كل العناصر — حتى لا يحذفها تنظيف
      // السجلات القديمة (الملفات غير الموجودة تُحذف سجلاتها).
      final realFile = File(
        '${Directory.systemTemp.path}/tahmeel_500_test.mp4',
      );
      await tester.runAsync(() => realFile.writeAsBytes([1]));
      addTearDown(() {
        if (realFile.existsSync()) realFile.deleteSync();
      });
      final database = FakeAppDatabase();
      for (var i = 0; i < 500; i++) {
        await database.insertDownload(
          DownloadItem(
            id: 'dl_$i',
            url: 'https://example.com/v$i',
            title: 'فيديو $i',
            platform: 'YouTube',
            mediaType: MediaType.video,
            formatId: 'best',
            qualityLabel: '720p',
            outputPath: '/tmp',
            filePath: realFile.path,
            status: DownloadStatus.completed,
            createdAt: DateTime(2026, 11, 29).add(Duration(minutes: i)),
          ),
        );
      }
      await tester.pumpWidget(
        wrapForTest(LibraryScreen(database: database)),
      );
      await tester.pump();
      await flushRealAsync(tester);
      expect(find.text('فيديو (500)'), findsOneWidget);
      expect(find.text('فيديو 499'), findsOneWidget);
    });

    testWidgets('تنظيف 100 سجل قديم دفعة واحدة', (
      WidgetTester tester,
    ) async {
      final database = FakeAppDatabase();
      for (var i = 0; i < 100; i++) {
        await database.insertDownload(
          DownloadItem(
            id: 'dl_stale_$i',
            url: 'https://example.com/v$i',
            title: 'فيديو قديم $i',
            platform: 'YouTube',
            mediaType: MediaType.video,
            formatId: 'best',
            qualityLabel: '720p',
            outputPath: '/tmp/nonexistent-tahmeel-xyz',
            status: DownloadStatus.completed,
            createdAt: DateTime(2026, 11, 29),
          ),
        );
      }
      await tester.pumpWidget(
        wrapForTest(LibraryScreen(database: database)),
      );
      await tester.pump();
      await flushRealAsyncChain(tester, steps: 6);
      final remaining = await database.getAllDownloads();
      expect(remaining, isEmpty);
      expect(find.text(StringsAr.emptyLibrary), findsOneWidget);
    });

    testWidgets('البحث نصي لا LIKE: "_" لا يطابق كل شيء', (
      WidgetTester tester,
    ) async {
      // ملفان حقيقيان حتى لا يحذف التنظيف العنصرين (ملفات غير
      // موجودة = سجلات قديمة).
      final fileA = File('${Directory.systemTemp.path}/tahmeel_like_a.mp4');
      final fileB = File('${Directory.systemTemp.path}/tahmeel_like_b.mp4');
      await tester.runAsync(() async {
        await fileA.writeAsBytes([1]);
        await fileB.writeAsBytes([1]);
      });
      addTearDown(() {
        if (fileA.existsSync()) fileA.deleteSync();
        if (fileB.existsSync()) fileB.deleteSync();
      });
      final database = FakeAppDatabase();
      await database.insertDownload(
        DownloadItem(
          id: 'dl_a',
          url: 'https://example.com/a',
          title: 'فيديو تجريبي',
          platform: 'YouTube',
          mediaType: MediaType.video,
          formatId: 'best',
          qualityLabel: '720p',
          outputPath: '/tmp',
          filePath: fileA.path,
          status: DownloadStatus.completed,
          createdAt: DateTime(2026, 11, 29),
        ),
      );
      await database.insertDownload(
        DownloadItem(
          id: 'dl_b',
          url: 'https://example.com/b',
          title: '100% مضمون',
          platform: 'TikTok',
          mediaType: MediaType.video,
          formatId: 'best',
          qualityLabel: '720p',
          outputPath: '/tmp',
          filePath: fileB.path,
          status: DownloadStatus.completed,
          createdAt: DateTime(2026, 11, 29, 1),
        ),
      );
      await tester.pumpWidget(
        wrapForTest(LibraryScreen(database: database)),
      );
      await tester.pump();
      await flushRealAsync(tester);
      expect(find.text('فيديو تجريبي'), findsOneWidget);

      // '_' كحرف LIKE يطابق أي محرف — لكن بحثنا نصي، فلا نتائج هنا.
      await tester.enterText(find.byType(TextField), '_');
      await tester.pump();
      expect(find.text(StringsAr.searchNoResults), findsOneWidget);
      expect(find.text('فيديو تجريبي'), findsNothing);

      // '%' حرف عادي في بحثنا: يجد العنوان الذي يحتويه فعلًا.
      await tester.enterText(find.byType(TextField), '100%');
      await tester.pump();
      expect(find.text('100% مضمون'), findsOneWidget);
      expect(find.text('فيديو تجريبي'), findsNothing);
    });
  });

  group('التدفق الكامل: رابط ← تحليل ← تحميل ← مكتبة (المرحلة 8)', () {
    testWidgets('اكتمال تحميل يظهر في المكتبة دون سحب للتحديث', (
      WidgetTester tester,
    ) async {
      final database = await runRealAsync(tester, openTestDatabase);
      final service = FakeYtdlpService(
        infoJson: readFixture('youtube_video.json'),
      );
      final manager = DownloadManager(
        ytdlpService: service,
        database: database,
        downloadsDir: Directory.systemTemp.path,
      );
      await runRealAsync(tester, manager.init);
      await tester.pumpWidget(
        TahmeelApp(
          database: database,
          ytdlpService: service,
          downloadManager: manager,
        ),
      );
      await tester.pump();
      await flushRealAsync(tester);

      // 1) لصق الرابط والتحليل.
      await tester.enterText(
        find.byType(TextField).first,
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
      await tester.tap(find.text(StringsAr.analyzeButton));
      await tester.pump();
      await flushRealAsync(tester);
      // شاشة التحليل تُبنى أثناء التفريغ (بعد اكتمال قراءة الإعداد
      // من قاعدة البيانات)، فتحتاج ضخة إضافية لظهور نتيجة التحليل.
      await tester.pump();
      await flushRealAsync(tester);
      expect(find.text('فيديو تجريبي — اختبار الجودات'), findsOneWidget);

      // 2) بدء التحميل بالخيار الافتراضي. 'تحميل' نص مكرر (عنوان
      // الرئيسية أيضًا)، فيُستهدف زر شاشة التحليل تحديدًا.
      await tester.scrollUntilVisible(
        find.descendant(
          of: find.byType(AnalysisScreen),
          matching: find.text(StringsAr.downloadButton),
        ),
        200,
        scrollable: find.descendant(
          of: find.descendant(
            of: find.byType(AnalysisScreen),
            matching: find.byType(ListView),
          ),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(
        find.descendant(
          of: find.byType(AnalysisScreen),
          matching: find.text(StringsAr.downloadButton),
        ),
      );
      await tester.pump();
      await flushRealAsync(tester);
      expect(manager.items.length, 1);
      expect(find.text(StringsAr.downloadStarted), findsOneWidget);
      final item = manager.items.single;

      // 3) تقدّم 50% يظهر في الرئيسية بعد الرجوع.
      service.progressController.add(
        DownloadProgress(processId: item.id, progress: 50),
      );
      await tester.binding.handlePopRoute();
      // إنهاء حركة الخروج للمسار قبل النقر على شريط التنقل، وإلا
      // يفوت النقر أثناء الحركة (تحذير warnIfMissed).
      await tester.pumpAndSettle();
      await tester.pump();
      await flushRealAsync(tester);
      expect(find.textContaining('50%'), findsOneWidget);

      // 4) الاكتمال (ملف حقيقي في المسار الاحتياطي).
      final realPath =
          '${Directory.systemTemp.path}/فيديو تجريبي — اختبار الجودات';
      await tester.runAsync(() => File(realPath).writeAsBytes([1, 2, 3]));
      addTearDown(() {
        if (File(realPath).existsSync()) File(realPath).deleteSync();
      });
      service.progressController.add(
        DownloadProgress(
          processId: item.id,
          progress: 100,
          status: 'completed',
        ),
      );
      await tester.pump();
      await flushRealAsync(tester);
      expect(manager.items.single.status, DownloadStatus.completed);

      // 5) تبويب المكتبة يعرض الفيديو فورًا دون سحب للتحديث.
      // 'المكتبة' نص مكرر (عنوان شاشة المكتبة أيضًا)، فيُستهدف عنصر
      // شريط التنقل تحديدًا.
      await tester.tap(
        find.descendant(
          of: find.byType(BottomNavigationBar),
          matching: find.text(StringsAr.navLibrary),
        ),
      );
      await tester.pump();
      await flushRealAsync(tester);
      expect(
        find.descendant(
          of: find.byType(LibraryScreen),
          matching: find.text('فيديو تجريبي — اختبار الجودات'),
        ),
        findsOneWidget,
      );
      expect(find.text('فيديو (1)'), findsOneWidget);
      await service.dispose();
      await tester.runAsync(database.close);
    });
  });
}
