// اختبارات المرحلة 7: تدقيق الإعدادات وإكمالها.
//
// - اختيار الجودة الافتراضية يحرّك شاشة التحليل فعلًا.
// - مجلد الحفظ يعرض المسار الحقيقي.
// - إعادة تعيين الإعدادات.
// - مسح السجل يلغي الجاري ويُبقي الملفات المحمّلة.
// - فحص تحديث yt-dlp عند البدء (مخنوق مرة/يوم) + تذكيره.
// - ثبات الإعدادات عبر إعادة فتح قاعدة بيانات حقيقية.

import 'dart:io';

import 'package:downloader/db/app_database.dart';
import 'package:downloader/l10n/strings_ar.dart';
import 'package:downloader/main.dart';
import 'package:downloader/models/download_item.dart';
import 'package:downloader/models/media_info.dart';
import 'package:downloader/screens/analysis_screen.dart';
import 'package:downloader/screens/home_screen.dart';
import 'package:downloader/screens/settings_screen.dart';
import 'package:downloader/services/download_manager.dart';
import 'package:downloader/services/ytdlp_service.dart';
import 'package:downloader/services/ytdlp_update_checker.dart';
import 'package:downloader/utils/download_options.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('selectDefaultOption — الجودة الافتراضية', () {
    late List<DownloadOption> videoOptions;
    late List<DownloadOption> audioOptions;

    setUp(() {
      final info = MediaInfo.parseDumpJson(
        readFixture('youtube_video.json'),
        sourceUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
      videoOptions = buildVideoOptions(info);
      audioOptions = buildAudioOptions(info);
    });

    test('الأفضل يختار "الجودة الأصلية"', () {
      final selected = selectDefaultOption(
        videoOptions: videoOptions,
        audioOptions: audioOptions,
        defaultQuality: 'best',
      );
      expect(selected?.label, StringsAr.originalQuality);
    });

    test('720 يختار خيار 720p', () {
      final selected = selectDefaultOption(
        videoOptions: videoOptions,
        audioOptions: audioOptions,
        defaultQuality: '720',
      );
      expect(selected?.label, '720p');
    });

    test('1080 يختار خيار 1080p', () {
      final selected = selectDefaultOption(
        videoOptions: videoOptions,
        audioOptions: audioOptions,
        defaultQuality: '1080',
      );
      expect(selected?.label, '1080p');
    });

    test('صوت فقط يختار أول خيار صوت (MP3)', () {
      final selected = selectDefaultOption(
        videoOptions: videoOptions,
        audioOptions: audioOptions,
        defaultQuality: 'audio',
      );
      expect(selected?.label, StringsAr.mp3OptionLabel);
      expect(selected?.mediaType, MediaType.audio);
    });

    test('جودة غير متاحة تسقط إلى أول خيار فيديو', () {
      final only360 = videoOptions
          .where((o) => o.label == '360p')
          .toList();
      final selected = selectDefaultOption(
        videoOptions: only360,
        audioOptions: audioOptions,
        defaultQuality: '1080',
      );
      expect(selected?.label, '360p');
    });

    test('بلا خيارات فيديو وصوت يرجع null', () {
      expect(
        selectDefaultOption(
          videoOptions: const [],
          audioOptions: const [],
          defaultQuality: 'best',
        ),
        isNull,
      );
    });

    test('صوت فقط بلا خيارات صوت يسقط إلى الفيديو', () {
      final selected = selectDefaultOption(
        videoOptions: videoOptions,
        audioOptions: const [],
        defaultQuality: 'audio',
      );
      expect(selected?.label, StringsAr.originalQuality);
    });
  });

  group('شاشة التحليل تتبع الجودة الافتراضية', () {
    Future<String?> selectedLabel(WidgetTester tester) async {
      await tester.pump();
      await flushRealAsync(tester);
      // قسم الصوت أسفل الطي عادةً، وListView يبني المرئي فقط —
      // نسحب قائمة شاشة التحليل نفسها حتى يُبنى (scrollUntilVisible
      // لا يصلح هنا: شاشة الرئيسية خلفها تحوي Scrollable ثانيًا).
      final listView = find.descendant(
        of: find.byType(AnalysisScreen),
        matching: find.byType(Scrollable),
      );
      for (
        var i = 0;
        i < 10 && find.text(StringsAr.mp3OptionLabel).evaluate().isEmpty;
        i++
      ) {
        await tester.drag(listView, const Offset(0, -300));
        await tester.pump();
      }
      await tester.pump();
      final tiles = tester
          .widgetList<RadioListTile<DownloadOption>>(
            find.byType(RadioListTile<DownloadOption>),
          )
          .toList();
      final selected = tiles.where((t) => t.value == t.groupValue).toList();
      if (selected.length != 1) return null;
      return selected.first.value.label;
    }

    testWidgets('الجودة 720 محددة افتراضيًا', (WidgetTester tester) async {
      final env = await runRealAsync(tester, buildTestManager);
      await tester.pumpWidget(
        wrapForTest(
          AnalysisScreen(
            url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
            ytdlpService: FakeYtdlpService(
              infoJson: readFixture('youtube_video.json'),
            ),
            downloadManager: env.manager,
            defaultQuality: '720',
          ),
        ),
      );
      expect(await selectedLabel(tester), '720p');
      await env.service.dispose();
      await tester.runAsync(env.database.close);
    });

    testWidgets('صوت فقط يحدد MP3 افتراضيًا', (WidgetTester tester) async {
      final env = await runRealAsync(tester, buildTestManager);
      await tester.pumpWidget(
        wrapForTest(
          AnalysisScreen(
            url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
            ytdlpService: FakeYtdlpService(
              infoJson: readFixture('youtube_video.json'),
            ),
            downloadManager: env.manager,
            defaultQuality: 'audio',
          ),
        ),
      );
      expect(await selectedLabel(tester), StringsAr.mp3OptionLabel);
      await env.service.dispose();
      await tester.runAsync(env.database.close);
    });

    testWidgets('الرئيسية تمرّر الجودة المحفوظة إلى التحليل', (
      WidgetTester tester,
    ) async {
      final env = await runRealAsync(tester, buildTestManager);
      await runRealAsync(
        tester,
        () => env.database.setSetting('default_quality', '720'),
      );
      await tester.pumpWidget(
        wrapForTest(
          HomeScreen(
            downloadManager: env.manager,
            database: env.database,
            ytdlpService: FakeYtdlpService(
              infoJson: readFixture('youtube_video.json'),
            ),
            onGoToDownloads: () {},
          ),
        ),
      );
      await tester.pump();
      await flushRealAsync(tester);
      await tester.enterText(
        find.byType(TextField),
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
      await tester.pump();
      await tester.tap(find.text(StringsAr.analyzeButton));
      await tester.pump();
      await flushRealAsync(tester);
      expect(await selectedLabel(tester), '720p');
      await env.service.dispose();
      await tester.runAsync(env.database.close);
    });
  });

  group('الإعدادات — المسار الحقيقي وإعادة التعيين', () {
    testWidgets('مجلد الحفظ يعرض المسار الحقيقي من المدير', (
      WidgetTester tester,
    ) async {
      final env = await runRealAsync(tester, buildTestManager);
      await tester.pumpWidget(
        wrapForTest(
          SettingsScreen(
            database: env.database,
            ytdlpService: env.service,
            downloadManager: env.manager,
          ),
        ),
      );
      await tester.pump();
      await flushRealAsync(tester);
      expect(find.text(env.manager.downloadsDir), findsOneWidget);
      await env.service.dispose();
      await tester.runAsync(env.database.close);
    });

    testWidgets('إعادة التعيين تستعيد الجودة والتزامن الافتراضيين', (
      WidgetTester tester,
    ) async {
      final env = await runRealAsync(tester, buildTestManager);
      await runRealAsync(
        tester,
        () => env.database.setSetting('default_quality', '720'),
      );
      await runRealAsync(tester, () => env.manager.setMaxConcurrent(5));
      await tester.pumpWidget(
        wrapForTest(
          SettingsScreen(
            database: env.database,
            ytdlpService: env.service,
            downloadManager: env.manager,
          ),
        ),
      );
      await tester.pump();
      await flushRealAsync(tester);
      await tester.scrollUntilVisible(
        find.widgetWithText(OutlinedButton, StringsAr.resetSettings),
        200,
      );
      await tester.tap(
        find.widgetWithText(OutlinedButton, StringsAr.resetSettings),
      );
      await tester.pump();
      await tester.tap(find.text(StringsAr.resetSettings).last);
      await tester.pump();
      await flushRealAsync(tester);
      final quality = await runRealAsync(
        tester,
        () => env.database.getSetting('default_quality'),
      );
      expect(quality, 'best');
      expect(env.manager.maxConcurrent, DownloadManager.defaultMaxConcurrent);
      expect(find.text(StringsAr.resetSettingsDone), findsOneWidget);
      await env.service.dispose();
      await tester.runAsync(env.database.close);
    });
  });

  group('مسح السجل', () {
    test('مسح السجل يلغي الجاري ويُبقي الملفات المحمّلة على القرص', () async {
      final env = await buildTestManager();
      // ملف مكتمل حقيقي على القرص.
      final dir = await Directory.systemTemp.createTemp('tahmeel_clear_');
      final file = File('${dir.path}/video.mp4')
        ..writeAsStringSync('data');
      final completed = sampleDownloadItem(id: 'dl_done').copyWith(
        status: DownloadStatus.completed,
        filePath: file.path,
        outputPath: dir.path,
      );
      await env.database.insertDownload(completed);
      // تحميل جارٍ عبر المدير (الخدمة الوهمية لا تُكمله أبدًا).
      final active = await env.manager.startDownload(
        url: 'https://www.tiktok.com/@u/video/1',
        title: 'فيديو جارٍ',
        platform: 'TikTok',
        mediaType: MediaType.video,
        formatId: 'best',
        qualityLabel: 'الأفضل',
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(
        env.manager.items.any(
          (i) => i.id == active.id && i.status == DownloadStatus.downloading,
        ),
        isTrue,
      );

      await env.manager.clearHistory();

      // العملية الجارية أُلغيت عبر الجسر (بلا عملية يتيمة).
      expect(env.service.cancelledDownloads, contains(active.id));
      expect(env.manager.items, isEmpty);
      expect(await env.database.getAllDownloads(), isEmpty);
      // لكن الملف المكتمل ما زال على القرص.
      expect(file.existsSync(), isTrue);
      await env.service.dispose();
      await env.database.close();
      await dir.delete(recursive: true);
    });

    testWidgets('زر المسح يوضح أنه للسجلات فقط، وقسم «حول» مكتمل', (
      WidgetTester tester,
    ) async {
      final env = await runRealAsync(tester, buildTestManager);
      await tester.pumpWidget(
        wrapForTest(
          SettingsScreen(
            database: env.database,
            ytdlpService: env.service,
            downloadManager: env.manager,
          ),
        ),
      );
      await tester.pump();
      await flushRealAsync(tester);
      // زر المسح بتسميته الجديدة (سجلات فقط — لا مساس بالملفات).
      final listView = find.byType(Scrollable);
      for (
        var i = 0;
        i < 10 && find.text(StringsAr.clearHistoryOnly).evaluate().isEmpty;
        i++
      ) {
        await tester.drag(listView, const Offset(0, -300));
        await tester.pump();
      }
      expect(find.text(StringsAr.clearHistoryOnly), findsOneWidget);
      // قسم «حول التطبيق»: الاسم والإصدار وGPLv3 وملاحظة المصدر.
      for (
        var i = 0;
        i < 10 && find.text(StringsAr.aboutApp).evaluate().isEmpty;
        i++
      ) {
        await tester.drag(listView, const Offset(0, -300));
        await tester.pump();
      }
      expect(find.text(StringsAr.aboutApp), findsOneWidget);
      expect(
        find.text('${StringsAr.versionLabel}: ${StringsAr.versionValue}'),
        findsOneWidget,
      );
      expect(find.text(StringsAr.aboutText), findsOneWidget);
      expect(find.text(StringsAr.sourceCodeNote), findsOneWidget);
      await env.service.dispose();
      await tester.runAsync(env.database.close);
    });
  });

  group('فاحص تحديث yt-dlp — الخنق مرة/يوم', () {
    test('أول فحص يعيد النتيجة ويحفظ طابع الفحص', () async {
      final env = await buildTestManager(checkUpdateResult: true);
      final checker = YtdlpUpdateChecker(
        database: env.database,
        ytdlpService: env.service,
      );
      final now = DateTime(2026, 11, 29, 22, 0);
      expect(await checker.maybeCheckForUpdate(now: now), isTrue);
      expect(env.service.checkUpdateCallCount, 1);
      final stored = await env.database.getSetting(
        YtdlpUpdateChecker.lastCheckSettingKey,
      );
      expect(stored, now.millisecondsSinceEpoch.toString());
      await env.service.dispose();
      await env.database.close();
    });

    test('فحص ثانٍ في اليوم نفسه لا يصل إلى الجسر', () async {
      final env = await buildTestManager(checkUpdateResult: true);
      final checker = YtdlpUpdateChecker(
        database: env.database,
        ytdlpService: env.service,
      );
      final now = DateTime(2026, 11, 29, 22, 0);
      expect(await checker.maybeCheckForUpdate(now: now), isTrue);
      expect(
        await checker.maybeCheckForUpdate(
          now: now.add(const Duration(hours: 1)),
        ),
        isFalse,
      );
      expect(env.service.checkUpdateCallCount, 1);
      await env.service.dispose();
      await env.database.close();
    });

    test('بعد 25 ساعة يُعاد الفحص', () async {
      final env = await buildTestManager(checkUpdateResult: true);
      final checker = YtdlpUpdateChecker(
        database: env.database,
        ytdlpService: env.service,
      );
      final now = DateTime(2026, 11, 29, 22, 0);
      expect(await checker.maybeCheckForUpdate(now: now), isTrue);
      expect(
        await checker.maybeCheckForUpdate(
          now: now.add(const Duration(hours: 25)),
        ),
        isTrue,
      );
      expect(env.service.checkUpdateCallCount, 2);
      await env.service.dispose();
      await env.database.close();
    });

    test('لا تحديث متاح يعيد false ويحفظ الطابع', () async {
      final env = await buildTestManager(checkUpdateResult: false);
      final checker = YtdlpUpdateChecker(
        database: env.database,
        ytdlpService: env.service,
      );
      expect(
        await checker.maybeCheckForUpdate(now: DateTime(2026, 11, 29)),
        isFalse,
      );
      expect(env.service.checkUpdateCallCount, 1);
      final stored = await env.database.getSetting(
        YtdlpUpdateChecker.lastCheckSettingKey,
      );
      expect(stored, isNotNull);
      await env.service.dispose();
      await env.database.close();
    });

    test('فشل الفحص يعيد false دون حفظ الطابع', () async {
      final env = await buildTestManager(
        checkUpdateError: const YtdlpException('بلا إنترنت'),
      );
      final checker = YtdlpUpdateChecker(
        database: env.database,
        ytdlpService: env.service,
      );
      expect(
        await checker.maybeCheckForUpdate(now: DateTime(2026, 11, 29)),
        isFalse,
      );
      expect(env.service.checkUpdateCallCount, 1);
      final stored = await env.database.getSetting(
        YtdlpUpdateChecker.lastCheckSettingKey,
      );
      expect(stored, isNull);
      await env.service.dispose();
      await env.database.close();
    });
  });

  group('ثبات الإعدادات عبر إعادة فتح قاعدة بيانات حقيقية', () {
    test('الإعدادات تبقى بعد الإغلاق وإعادة الفتح من الملف نفسه', () async {
      sqfliteFfiInit();
      final path =
          '${Directory.systemTemp.path}/tahmeel_persist_${DateTime.now().microsecondsSinceEpoch}.db';
      final db1 = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      await db1.setSetting('default_quality', '720');
      await db1.setSetting('max_concurrent', '5');
      await db1.setSetting(
        YtdlpUpdateChecker.lastCheckSettingKey,
        '1796000000000',
      );
      await db1.close();

      final db2 = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      expect(await db2.getSetting('default_quality'), '720');
      expect(await db2.getSetting('max_concurrent'), '5');
      expect(
        await db2.getSetting(YtdlpUpdateChecker.lastCheckSettingKey),
        '1796000000000',
      );
      // المدير يقرأ حد التزامن المحفوظ عند التهيئة بعد إعادة الفتح.
      final service = FakeYtdlpService();
      final manager = DownloadManager(
        ytdlpService: service,
        database: db2,
        downloadsDir: Directory.systemTemp.path,
      );
      await manager.init();
      expect(manager.maxConcurrent, 5);
      await service.dispose();
      await db2.close();
      await File(path).delete();
    });
  });

  group('تذكير التحديث عند بدء التطبيق', () {
    testWidgets('يظهر التذكير عند توفر تحديث، وزر التحديث يعمل', (
      WidgetTester tester,
    ) async {
      final database = await runRealAsync(tester, openTestDatabase);
      final service = FakeYtdlpService(checkUpdateResult: true);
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
      // سلسلة الفحص (قراءة طابع الفحص ← استدعاء الجسر ← حفظ الطابع)
      // تحتاج عدة دورات تفريغ: كل خطوة قرص حقيقي تكتمل في دورة خاصة.
      await flushRealAsyncChain(tester, steps: 4);
      expect(find.text(StringsAr.ytdlpUpdateAvailable), findsOneWidget);
      // دع حركة دخول SnackBar تستقر قبل النقر على زر الإجراء.
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(
        find.widgetWithText(SnackBarAction, StringsAr.updateNow),
      );
      await tester.pump();
      // إخفاء التذكير القديم حركة (250ms) ثم ظهور رسالة التأكيد
      // في طابور SnackBar — نحتاج تقديم الساعة الوهمية.
      await tester.pump(const Duration(seconds: 1));
      await flushRealAsync(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(service.updateCalled, isTrue);
      expect(find.text(StringsAr.updateYtdlpDone), findsOneWidget);
      await service.dispose();
      await tester.runAsync(database.close);
    });

    testWidgets('لا يظهر أي تذكير عند عدم توفر تحديث', (
      WidgetTester tester,
    ) async {
      final database = await runRealAsync(tester, openTestDatabase);
      final service = FakeYtdlpService(checkUpdateResult: false);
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
      await flushRealAsyncChain(tester, steps: 4);
      expect(find.text(StringsAr.ytdlpUpdateAvailable), findsNothing);
      await service.dispose();
      await tester.runAsync(database.close);
    });
  });
}
