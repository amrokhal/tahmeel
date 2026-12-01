import 'dart:async';
import 'dart:io';

import 'package:downloader/db/app_database.dart';
import 'package:downloader/main.dart';
import 'package:downloader/models/download_item.dart';
import 'package:downloader/models/media_info.dart';
import 'package:downloader/services/connectivity_monitor.dart';
import 'package:downloader/services/download_manager.dart';
import 'package:downloader/services/ytdlp_service.dart';
import 'package:downloader/theme/app_theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// يفتح قاعدة بيانات اختبار في ملف مؤقت بمسار فريد لكل استدعاء.
///
/// ملاحظة (المرحلة 5): sqflite يخزّن قواعد البيانات المفتوحة مؤقتًا
/// حسب المسار، فاستخدام `inMemoryDatabasePath` نفسه في كل اختبار يجعل
/// اختبارًا فشل قبل `close()` يسرّب صفوفه إلى الاختبار التالي (حمّلها
/// `init()` كسجل قديم). مسار فريد لكل قاعدة يلغي التسريب نهائيًا؛
/// الملفات صغيرة (كيلوبايتات) في مجلد مؤقتات النظام.
int _testDbCounter = 0;

Future<AppDatabase> openTestDatabase() async {
  sqfliteFfiInit();
  final path =
      '${Directory.systemTemp.path}/tahmeel_test_${DateTime.now().microsecondsSinceEpoch}_${_testDbCounter++}.db';
  return AppDatabase.open(factory: databaseFactoryFfi, path: path);
}

/// خدمة yt-dlp وهمية للاختبارات: تعيد بيانات وهمية دون أي قناة أصلية.
class FakeYtdlpService extends YtdlpService {
  FakeYtdlpService({
    this.infoJson,
    this.updateResult = true,
    this.updateError,
    this.checkUpdateResult = false,
    this.checkUpdateError,
  });

  final String? infoJson;
  final bool updateResult;

  /// إن لم يكن null، يرميه `updateYtdlp` بدل إرجاع نتيجة.
  final Object? updateError;

  /// ما يعيده `checkYtdlpUpdate` الوهمي (افتراضي false: بلا تحديث،
  /// فلا يظهر أي تذكير في اختبارات الواجهة إلا عند طلبه صراحةً).
  final bool checkUpdateResult;

  /// إن لم يكن null، يرميه `checkYtdlpUpdate` بدل إرجاع نتيجة.
  final Object? checkUpdateError;

  final StreamController<DownloadProgress> progressController =
      StreamController<DownloadProgress>.broadcast();
  final List<String> startedDownloads = [];
  final List<String> startedFormatIds = [];
  final List<String?> startedAudioFormats = [];

  /// علم الاستئناف (`resume: true`) لكل بدء — بالترتيب نفسه.
  final List<bool> startedResumeFlags = [];
  final List<String> cancelledDownloads = [];

  /// عمليات أُوقفت مؤقتًا عبر `pauseDownload` (الجزئي باقٍ).
  final List<String> pausedDownloads = [];

  /// عمليات طُلب حذف ملفها الجزئي عبر `deletePartial`.
  final List<String> deletedPartials = [];
  bool updateCalled = false;
  int getInfoCallCount = 0;

  /// عدد مرات استدعاء `checkYtdlpUpdate` الوهمي.
  int checkUpdateCallCount = 0;

  @override
  Future<bool> isInitialized() async => true;

  @override
  Future<void> initialize() async {
    // وهمي: بلا قناة أصلية؛ التهيئة الحقيقية لا تُستدعى في الاختبارات.
  }

  @override
  Future<MediaInfo> getInfo(String url) async {
    getInfoCallCount++;
    if (infoJson == null) {
      throw const YtdlpException('no fixture configured');
    }
    return MediaInfo.parseDumpJson(infoJson!, sourceUrl: url);
  }

  @override
  Future<String> startDownload({
    required String url,
    required String formatId,
    required String outputPath,
    String? processId,
    String? audioFormat,
    bool resume = false,
  }) async {
    final id = processId ?? 'dl_fake';
    startedDownloads.add(id);
    startedFormatIds.add(formatId);
    startedAudioFormats.add(audioFormat);
    startedResumeFlags.add(resume);
    return id;
  }

  @override
  Future<void> pauseDownload(String processId) async {
    pausedDownloads.add(processId);
  }

  @override
  Future<void> deletePartial(String processId) async {
    deletedPartials.add(processId);
  }

  @override
  Future<void> cancelDownload(String processId) async {
    cancelledDownloads.add(processId);
  }

  @override
  Future<bool> updateYtdlp() async {
    updateCalled = true;
    if (updateError != null) throw updateError!;
    return updateResult;
  }

  @override
  Future<bool> checkYtdlpUpdate() async {
    checkUpdateCallCount++;
    if (checkUpdateError != null) throw checkUpdateError!;
    return checkUpdateResult;
  }

  @override
  Stream<DownloadProgress> get progressStream => progressController.stream;

  Future<void> dispose() => progressController.close();
}

/// مراقب شبكة وهمي للاختبارات: يُقاد يدويًا عبر `setOnline`.
class FakeConnectivityMonitor implements ConnectivityMonitor {
  FakeConnectivityMonitor({bool initialOnline = true}) : _online = initialOnline;

  bool _online;
  final StreamController<bool> controller =
      StreamController<bool>.broadcast();

  void setOnline(bool value) {
    _online = value;
    controller.add(value);
  }

  @override
  Stream<bool> get onConnectivityChanged => controller.stream;

  @override
  Future<bool> get isOnline async => _online;

  @override
  void dispose() => controller.close();
}

/// يبني التطبيق الكامل بقاعدة وهمية وخدمة وهمية.
Future<TahmeelApp> buildTestApp({
  String? infoJson,
  bool updateResult = true,
  Object? updateError,
  bool checkUpdateResult = false,
  Object? checkUpdateError,
}) async {
  final database = await openTestDatabase();
  final service = FakeYtdlpService(
    infoJson: infoJson,
    updateResult: updateResult,
    updateError: updateError,
    checkUpdateResult: checkUpdateResult,
    checkUpdateError: checkUpdateError,
  );
  final manager = DownloadManager(
    ytdlpService: service,
    database: database,
    downloadsDir: Directory.systemTemp.path,
  );
  await manager.init();
  return TahmeelApp(
    database: database,
    ytdlpService: service,
    downloadManager: manager,
  );
}

/// يبني مدير تحميلات للاختبارات مع خدمة وهمية وقاعدة في الذاكرة.
Future<({AppDatabase database, FakeYtdlpService service, DownloadManager manager})>
buildTestManager({
  String? infoJson,
  bool updateResult = true,
  Object? updateError,
  bool checkUpdateResult = false,
  Object? checkUpdateError,
  List<Duration>? retryBackoffs,
  int? Function(String path)? fileSizeChecker,
  ConnectivityMonitor? connectivityMonitor,
  int? maxConcurrent,
}) async {
  final database = await openTestDatabase();
  final service = FakeYtdlpService(
    infoJson: infoJson,
    updateResult: updateResult,
    updateError: updateError,
    checkUpdateResult: checkUpdateResult,
    checkUpdateError: checkUpdateError,
  );
  final manager = DownloadManager(
    ytdlpService: service,
    database: database,
    downloadsDir: Directory.systemTemp.path,
    retryBackoffs:
        retryBackoffs ??
        const [
          Duration(seconds: 5),
          Duration(seconds: 15),
          Duration(seconds: 30),
        ],
    fileSizeChecker: fileSizeChecker,
    connectivityMonitor: connectivityMonitor,
  );
  await manager.init();
  if (maxConcurrent != null) {
    await manager.setMaxConcurrent(maxConcurrent);
  }
  return (
    database: database,
    service: service,
    manager: manager,
  );
}

/// يغلّف شاشة في MaterialApp عربي RTL بسمة التطبيق (للاختبارات).
Widget wrapForTest(Widget child) {
  return MaterialApp(
    theme: AppTheme.light(),
    locale: const Locale('ar'),
    supportedLocales: const <Locale>[Locale('ar')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: child,
    ),
  );
}

/// عنصر تحميل تجريبي للاختبارات.
DownloadItem sampleDownloadItem({String id = 'dl_1'}) => DownloadItem(
  id: id,
  url: 'https://www.tiktok.com/@u/video/1',
  title: 'فيديو تجريبي',
  platform: 'TikTok',
  mediaType: MediaType.video,
  formatId: '137+140',
  qualityLabel: '720p',
  outputPath: '/tmp/Tahmeel',
  progress: 45,
  status: DownloadStatus.downloading,
  createdAt: DateTime(2026, 11, 29, 20, 0),
);

/// يشغّل عملًا غير متزامن في منطقة async الحقيقية داخل اختبار واجهة
/// ويعيد نتيجته (runAsync نفسها تعيد T?، وهذه الدالة تفكّ التغليف).
Future<T> runRealAsync<T>(
  WidgetTester tester,
  Future<T> Function() work,
) async {
  final result = await tester.runAsync(work);
  return result as T;
}

/// يمنح منطقة async الحقيقية وقتًا لإكمال عمل قاعدة البيانات الذي بدأ
/// داخل شاشة (initState) أو من حدث — ثم يعيد بناء الواجهة.
///
/// ضروري في اختبارات الواجهة: منطقة async المزيفة في testWidgets
/// توقف عمل sqflite_ffi حتى يُستدعى runAsync. (أُثبت بالتجربة:
/// الاستعلام الذي بدأ في initState يكتمل بعد تأخير runAsync، أما
/// `close()` المنتظر في المنطقة المزيفة فيتوقف للأبد.)
Future<void> flushRealAsync(WidgetTester tester, [int ms = 300]) async {
  await tester.runAsync(
    () => Future<void>.delayed(Duration(milliseconds: ms)),
  );
  await tester.pump();
}

/// يفرّغ سلسلة عمل قرص حقيقي متعددة الخطوات (مثل: فحص وجود ملف
/// ثم حذفه ثم حذف سجله من القاعدة). كل خطوة `await` على قرص حقيقي
/// تحتاج دورة تفريغ خاصة بها: إكمالها في runAsync يجدول استمرارها
/// كمهمة دقيقة في المنطقة المزيفة، ولا يعمل إلا `pump` التالي —
/// فتكرار التفريغ يقدّم السلسلة خطوةً في كل مرة. (أُثبت بالتجربة:
/// تفريغ واحد لا يكفي لسلسلة حذف من ثلاث خطوات.)
Future<void> flushRealAsyncChain(
  WidgetTester tester, {
  int steps = 4,
  int ms = 300,
}) async {
  for (var i = 0; i < steps; i++) {
    await flushRealAsync(tester, ms);
  }
}

/// يقرأ ملف fixture كاملًا.
String readFixture(String name) =>
    File('test/fixtures/$name').readAsStringSync();

/// يحمّل خط Tajawal الحقيقي في الاختبارات (للقطات الشاشة) — بدونه
/// تُعرض العربية كمربعات في الخط الافتراضي للاختبارات.
Future<void> loadTajawalFonts() async {
  final loader = FontLoader('Tajawal')
    ..addFont(rootBundle.load('assets/fonts/Tajawal-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Tajawal-Medium.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Tajawal-Bold.ttf'));
  await loader.load();
}

/// يحمّل خط أيقونات Material في الاختبارات (للقطات الشاشة) — بدونه
/// تظهر كل الأيقونات كمربعات فارغة، لأن بيئة الاختبار لا تحمّل
/// الخط تلقائيًا. على الجهاز الحقيقي يضمّن Flutter الخط في التطبيق،
/// فهذه مشكلة لقطات فقط وليست مشكلة في التطبيق نفسه.
///
/// يُشتق مسار الخط من موقع flutter_tester الجاري تشغيله (داخل
/// مجلد Flutter SDK)، مع مسار احتياطي معروف لهذا الجهاز.
Future<void> loadMaterialIconsFont() async {
  final candidates = <String>[
    // من: <sdk>/bin/cache/artifacts/engine/linux-x64/flutter_tester
    // إلى: <sdk>/bin/cache/artifacts/material_fonts/...
    '${File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.path}'
        '/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    '/home/hatch/workspace/dayn/flutter-sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ];
  for (final path in candidates) {
    final file = File(path);
    if (await file.exists()) {
      final bytes = await file.readAsBytes();
      final loader = FontLoader('MaterialIcons')
        ..addFont(Future.value(bytes.buffer.asByteData()));
      await loader.load();
      return;
    }
  }
  // لا خطّ: تبقى الأيقونات مربعات في اللقطات فقط.
  // ignore: avoid_print
  print('تحذير: لم يُعثر على خط MaterialIcons — الأيقونات مربعات في اللقطات');
}
