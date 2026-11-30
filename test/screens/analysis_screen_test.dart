import 'dart:async';

import 'package:downloader/l10n/strings_ar.dart';
import 'package:downloader/screens/analysis_screen.dart';
import 'package:downloader/services/ytdlp_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channelName = 'com.tahmeel.downloader/ytdlp';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// يتحكم في نتيجة getInfo يدويًا لاختبار حالة التحميل بحتمية.
  late Completer<String> getInfoCompleter;

  void mockGetInfo() {
    getInfoCompleter = Completer<String>();
    messenger.setMockMethodCallHandler(
      const MethodChannel(channelName),
      (MethodCall call) async {
        if (call.method == 'getInfo') return getInfoCompleter.future;
        throw PlatformException(
          code: 'unimplemented',
          message: 'no mock for ${call.method}',
        );
      },
    );
  }

  tearDown(() {
    messenger.setMockMethodCallHandler(
      const MethodChannel(channelName),
      null,
    );
  });

  testWidgets('فيديو منفرد: تحميل ثم عنوان وجودات وزر تحميل', (
    WidgetTester tester,
  ) async {
    mockGetInfo();
    final env = await runRealAsync(tester, buildTestManager);
    await tester.pumpWidget(
      wrapForTest(
        AnalysisScreen(
          url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          ytdlpService: YtdlpService(),
          downloadManager: env.manager,
        ),
      ),
    );
    await tester.pump();
    // حالة التحميل قبل اكتمال getInfo.
    expect(find.text(StringsAr.analyzing), findsOneWidget);

    getInfoCompleter.complete(readFixture('youtube_video.json'));
    await tester.pump();
    await flushRealAsync(tester);

    expect(find.text('فيديو تجريبي — اختبار الجودات'), findsOneWidget);
    expect(find.text('1080p'), findsOneWidget);
    expect(find.text('720p'), findsOneWidget);
    expect(find.text(StringsAr.videoSection), findsOneWidget);
    // قسم الصوت وزر التحميل تحت الطي في القائمة — التمرير إليهما أولًا
    // (ListView يبني العناصر المرئية فقط).
    await tester.scrollUntilVisible(
      find.text(StringsAr.audioSection),
      200,
    );
    expect(find.text(StringsAr.audioSection), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text(StringsAr.downloadButton),
      200,
    );
    expect(find.text(StringsAr.downloadButton), findsOneWidget);

    // بدء التحميل يضيف عنصرًا إلى المدير ويعرض تأكيدًا.
    await tester.tap(find.text(StringsAr.downloadButton));
    await tester.pump();
    expect(env.manager.items.length, 1);
    expect(find.text(StringsAr.downloadStarted), findsOneWidget);
    // استدعاء الخدمة الأصلية يأتي بعد كتابة قاعدة البيانات (عمل
    // async حقيقي) — يُمنح وقتًا قبل التأكيد عليه.
    await flushRealAsync(tester);
    // الافتراضي "الأفضل": bestvideo+bestaudio/best بلا استخراج صوت.
    expect(env.service.startedFormatIds, ['bestvideo+bestaudio/best']);
    expect(env.service.startedAudioFormats, [isNull]);
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });

  testWidgets('ألبوم إنستغرام: مدخلات وتحديد الكل وتحميل الكل', (
    WidgetTester tester,
  ) async {
    mockGetInfo();
    final env = await runRealAsync(tester, buildTestManager);
    await tester.pumpWidget(
      wrapForTest(
        AnalysisScreen(
          url: 'https://www.instagram.com/p/C1a2b3c4d5e/',
          ytdlpService: YtdlpService(),
          downloadManager: env.manager,
        ),
      ),
    );
    getInfoCompleter.complete(readFixture('instagram_album.json'));
    await tester.pump();
    await flushRealAsync(tester);

    expect(find.text('بوست إنستغرام — ألبوم صور'), findsOneWidget);
    expect(find.text('صورة 1 من الألبوم'), findsOneWidget);
    expect(find.text('صورة 2 من الألبوم'), findsOneWidget);
    expect(find.text('صورة 3 من الألبوم'), findsOneWidget);
    // كل المدخلات محددة مبدئيًا، والزر يعرض "إلغاء تحديد الكل".
    expect(find.text(StringsAr.deselectAll), findsOneWidget);
    // نص "تحميل الكل" يظهر أيضًا في تلميح الألبوم — نستهدف زر التحميل نفسه.
    expect(
      find.descendant(
        of: find.byType(ElevatedButton),
        matching: find.textContaining(StringsAr.downloadAll),
      ),
      findsOneWidget,
    );

    // إلغاء تحديد الكل يفرغ الاختيار ويعطّل زر التحميل.
    await tester.tap(find.text(StringsAr.deselectAll));
    await tester.pump();
    expect(find.text(StringsAr.selectAll), findsOneWidget);
    final downloadAll = tester.widget<ElevatedButton>(
      find.byType(ElevatedButton),
    );
    expect(downloadAll.onPressed, isNull);
    // إعادة التحديد تفعّل الزر من جديد.
    await tester.tap(find.text(StringsAr.selectAll));
    await tester.pump();
    expect(find.text(StringsAr.deselectAll), findsOneWidget);
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
      isNotNull,
    );
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });

  testWidgets('خطأ تحليل: رسالة وزر إعادة محاولة', (
    WidgetTester tester,
  ) async {
    mockGetInfo();
    final env = await runRealAsync(tester, buildTestManager);
    await tester.pumpWidget(
      wrapForTest(
        AnalysisScreen(
          // رابط منصة مدعومة (يوتيوب) حتى يصل إلى getInfo ويفشل هناك؛
          // رابط منصة غير مدعومة له اختبار منفصل أدناه.
          url: 'https://www.youtube.com/watch?v=bad',
          ytdlpService: YtdlpService(),
          downloadManager: env.manager,
        ),
      ),
    );
    getInfoCompleter.completeError(
      PlatformException(
        code: 'GET_INFO_FAILED',
        message: 'تعذّر تحليل الرابط',
      ),
    );
    await tester.pump();
    await flushRealAsync(tester);
    expect(find.text('تعذّر تحليل الرابط'), findsOneWidget);
    expect(find.text(StringsAr.retry), findsOneWidget);
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });

  testWidgets('رابط منصة غير مدعومة: خطأ واضح دون استدعاء getInfo', (
    WidgetTester tester,
  ) async {
    var getInfoCalls = 0;
    messenger.setMockMethodCallHandler(
      const MethodChannel(channelName),
      (MethodCall call) async {
        if (call.method == 'getInfo') {
          getInfoCalls++;
          return readFixture('youtube_video.json');
        }
        throw PlatformException(
          code: 'unimplemented',
          message: 'no mock for ${call.method}',
        );
      },
    );
    final env = await runRealAsync(tester, buildTestManager);
    await tester.pumpWidget(
      wrapForTest(
        AnalysisScreen(
          url: 'https://example.com/video/1',
          ytdlpService: YtdlpService(),
          downloadManager: env.manager,
        ),
      ),
    );
    await tester.pump();
    await flushRealAsync(tester);
    expect(find.text(StringsAr.errorUnsupportedPlatform), findsOneWidget);
    expect(find.text(StringsAr.retry), findsOneWidget);
    expect(getInfoCalls, 0);
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });

  testWidgets('اختيار 1080p يبدأ التحميل بصيغة مدمجة مع الصوت', (
    WidgetTester tester,
  ) async {
    mockGetInfo();
    final env = await runRealAsync(tester, buildTestManager);
    await tester.pumpWidget(
      wrapForTest(
        AnalysisScreen(
          url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          ytdlpService: YtdlpService(),
          downloadManager: env.manager,
        ),
      ),
    );
    getInfoCompleter.complete(readFixture('youtube_video.json'));
    await tester.pump();
    await flushRealAsync(tester);

    // اختيار 1080p صراحة (الافتراضي "الأفضل").
    await tester.tap(find.text('1080p'));
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text(StringsAr.downloadButton),
      200,
    );
    await tester.tap(find.text(StringsAr.downloadButton));
    await tester.pump();
    await flushRealAsync(tester);
    // صيغة 137 بلا صوت تُدمج مع 140 (لا فيديو صامت).
    expect(env.service.startedFormatIds, ['137+140']);
    expect(env.service.startedAudioFormats, [isNull]);
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });

  testWidgets('اختيار MP3 يبدأ التحميل باستخراج الصوت', (
    WidgetTester tester,
  ) async {
    mockGetInfo();
    final env = await runRealAsync(tester, buildTestManager);
    await tester.pumpWidget(
      wrapForTest(
        AnalysisScreen(
          url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          ytdlpService: YtdlpService(),
          downloadManager: env.manager,
        ),
      ),
    );
    getInfoCompleter.complete(readFixture('youtube_video.json'));
    await tester.pump();
    await flushRealAsync(tester);

    await tester.scrollUntilVisible(
      find.text(StringsAr.audioSection),
      200,
    );
    // خيارات الصوت: MP3 وM4A والأصلي.
    expect(find.text(StringsAr.mp3OptionLabel), findsOneWidget);
    expect(find.text(StringsAr.m4aOptionLabel), findsOneWidget);
    await tester.tap(find.text(StringsAr.mp3OptionLabel));
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text(StringsAr.downloadButton),
      200,
    );
    await tester.tap(find.text(StringsAr.downloadButton));
    await tester.pump();
    await flushRealAsync(tester);
    expect(env.service.startedFormatIds, ['140']);
    expect(env.service.startedAudioFormats, ['mp3']);
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });
}
