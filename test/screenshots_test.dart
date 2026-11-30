// لقطات شاشات للفحص البصري اليدوي — ليست اختبارات تأكيد.
//
// تعرض كل شاشة من الشاشات الخمس بحجم هاتف (390×844) وبخط Tajawal
// الحقيقي، وتحفظ PNG في مجلد مؤقت (أو في المسار الذي يحدده متغير
// البيئة TAHMEEL_SCREENSHOTS_DIR). لا يجوز تثبيت مسار مطلق لجهاز
// معين: في GitHub Actions لا يوجد ‎/home/hatch‎ أصلًا، وإنشاءه
// يفشل بصلاحيات، فيفشل البناء كله.
//
// ملاحظة: عمل قاعدة البيانات (sqflite_ffi) يتوقف في منطقة async
// المزيفة في testWidgets، لذلك كل الإعداد يتم داخل runAsync، وبعد
// الضخ يُستدعى flushRealAsync قبل الالتقاط.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:downloader/main.dart';
import 'package:downloader/models/download_item.dart';
import 'package:downloader/screens/analysis_screen.dart';
import 'package:downloader/screens/downloads_screen.dart';
import 'package:downloader/screens/library_screen.dart';
import 'package:downloader/screens/settings_screen.dart';
import 'package:downloader/services/ytdlp_service.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_helpers.dart';

final String _shotsDir = Platform.environment['TAHMEEL_SCREENSHOTS_DIR'] ??
    '${Directory.systemTemp.path}/tahmeel-screenshots';

Future<void> _capture(
  WidgetTester tester,
  String name, {
  required Widget child,
}) async {
  tester.view.physicalSize = const Size(390 * 2, 844 * 2);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);

  final key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: wrapForTest(child),
    ),
  );
  await tester.pump();
  await flushRealAsync(tester);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();

  final boundary =
      key.currentContext!.findRenderObject() as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 2.0);
  // toByteData والكتابة على القرص عمل حقيقي غير متزامن: في منطقة
  // async المزيفة في testWidgets يتوقفان للأبد، لذلك داخل runAsync.
  await tester.runAsync(() async {
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    final bytes = byteData!.buffer.asUint8List();
    await Directory(_shotsDir).create(recursive: true);
    await File('$_shotsDir/$name.png').writeAsBytes(bytes);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channelName = 'com.tahmeel.downloader/ytdlp';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUpAll(() async {
    await loadTajawalFonts();
    await loadMaterialIconsFont();
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(
      const MethodChannel(channelName),
      null,
    );
  });

  testWidgets('screenshot: home', (WidgetTester tester) async {
    final env = await runRealAsync(tester, buildTestManager);
    await runRealAsync(tester, () => env.manager.startDownload(
        url: 'https://example.com/v',
        title: 'فيديو تيك توك — رقصة ترند',
        platform: 'TikTok',
        mediaType: MediaType.video,
        formatId: 'best',
        qualityLabel: '720p',
        totalBytes: 50 * 1024 * 1024,
      ),
    );
    final item = env.manager.items.single;
    env.service.progressController.add(
      DownloadProgress(
        processId: item.id,
        progress: 62,
        etaInSeconds: 18,
        totalBytes: 50 * 1024 * 1024,
      ),
    );
    await runRealAsync(tester, () => env.database.insertDownload(
        sampleDownloadItem(id: 'done_1').copyWith(
          status: DownloadStatus.completed,
          title: 'فيديو يوتيوب — وثائقي قصير',
          platform: 'YouTube',
          fileSize: 42 * 1024 * 1024,
        ),
      ),
    );
    await _capture(
      tester,
      'home',
      child: TahmeelApp(
        database: env.database,
        ytdlpService: env.service,
        downloadManager: env.manager,
      ),
    );
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });

  testWidgets('screenshot: analysis single video', (
    WidgetTester tester,
  ) async {
    messenger.setMockMethodCallHandler(
      const MethodChannel(channelName),
      (MethodCall call) async {
        if (call.method == 'getInfo') return readFixture('youtube_video.json');
        throw PlatformException(
          code: 'unimplemented',
          message: 'no mock for ${call.method}',
        );
      },
    );
    final env = await runRealAsync(tester, buildTestManager);
    await _capture(
      tester,
      'analysis',
      child: AnalysisScreen(
        url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        ytdlpService: YtdlpService(),
        downloadManager: env.manager,
      ),
    );
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });

  testWidgets('screenshot: analysis album', (WidgetTester tester) async {
    messenger.setMockMethodCallHandler(
      const MethodChannel(channelName),
      (MethodCall call) async {
        if (call.method == 'getInfo') {
          return readFixture('instagram_album.json');
        }
        throw PlatformException(
          code: 'unimplemented',
          message: 'no mock for ${call.method}',
        );
      },
    );
    final env = await runRealAsync(tester, buildTestManager);
    await _capture(
      tester,
      'analysis_album',
      child: AnalysisScreen(
        url: 'https://www.instagram.com/p/C1a2b3c4d5e/',
        ytdlpService: YtdlpService(),
        downloadManager: env.manager,
      ),
    );
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });

  testWidgets('screenshot: downloads', (WidgetTester tester) async {
    // حد التزامن 1 حتى تظهر الحالات الأربع في 4 بطاقات فقط: جارٍ
    // ومتوقف ومُعاد و"في الانتظار" (بحد 3 كان العنصر الرابع يبدأ
    // فور تحرر خانة العنصر المُعاد فلا يظهر منتظرًا أبدًا).
    final env = await runRealAsync(
      tester,
      () => buildTestManager(
        maxConcurrent: 1,
        retryBackoffs: const [Duration(minutes: 10)],
      ),
    );
    final retrying = await runRealAsync(
      tester,
      () => env.manager.startDownload(
        url: 'https://example.com/v3',
        title: 'فيديو يوتيوب — شرح طويل',
        platform: 'YouTube',
        mediaType: MediaType.video,
        formatId: 'best',
        qualityLabel: '1080p',
      ),
    );
    env.service.progressController.add(
      DownloadProgress(
        processId: retrying.id,
        progress: 0,
        status: 'failed',
        error: 'ERROR: [Errno 101] Network is unreachable',
      ),
    );
    final active = await runRealAsync(tester, () => env.manager.startDownload(
        url: 'https://example.com/v1',
        title: 'فيديو تيك توك — رقصة ترند',
        platform: 'TikTok',
        mediaType: MediaType.video,
        formatId: 'best',
        qualityLabel: '720p',
        totalBytes: 50 * 1024 * 1024,
      ),
    );
    env.service.progressController.add(
      DownloadProgress(
        processId: active.id,
        progress: 62,
        etaInSeconds: 18,
        totalBytes: 50 * 1024 * 1024,
      ),
    );
    final paused = await runRealAsync(tester, () => env.manager.startDownload(
        url: 'https://example.com/v2',
        title: 'فيديو إنستغرام — وصفة سريعة',
        platform: 'Instagram',
        mediaType: MediaType.video,
        formatId: 'best',
        qualityLabel: '480p',
      ),
    );
    await runRealAsync(tester, () => env.manager.pauseDownload(paused.id));
    // الخانة الوحيدة مشغولة بالتيك توك — الرابع يبقى منتظرًا.
    await runRealAsync(tester, () => env.manager.startDownload(
        url: 'https://example.com/v4',
        title: 'فيديو فيسبوك — لقطة مضحكة',
        platform: 'Facebook',
        mediaType: MediaType.video,
        formatId: 'best',
        qualityLabel: '360p',
      ),
    );
    await _capture(
      tester,
      'downloads',
      child: DownloadsScreen(downloadManager: env.manager),
    );
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });

  testWidgets('screenshot: library', (WidgetTester tester) async {
    final db = await runRealAsync(tester, () async {
      final database = await openTestDatabase();
      await database.insertDownload(
        sampleDownloadItem(id: 'v1').copyWith(
          status: DownloadStatus.completed,
          title: 'فيديو تيك توك — رقصة ترند',
          platform: 'TikTok',
          fileSize: 42 * 1024 * 1024,
        ),
      );
      await database.insertDownload(
        sampleDownloadItem(id: 'v2').copyWith(
          status: DownloadStatus.completed,
          title: 'فيديو يوتيوب — وثائقي قصير',
          platform: 'YouTube',
          fileSize: 120 * 1024 * 1024,
        ),
      );
      return database;
    });
    await _capture(tester, 'library', child: LibraryScreen(database: db));
    await tester.runAsync(db.close);
  });

  testWidgets('screenshot: settings', (WidgetTester tester) async {
    final env = await runRealAsync(tester, buildTestManager);
    await _capture(
      tester,
      'settings',
      child: SettingsScreen(
        database: env.database,
        ytdlpService: env.service,
        downloadManager: env.manager,
      ),
    );
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });
}
