import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../db/app_database.dart';
import '../l10n/strings_ar.dart';
import '../models/download_item.dart';
import '../utils/speed_tracker.dart';
import '../utils/ytdlp_errors.dart';
import 'connectivity_monitor.dart';
import 'ytdlp_service.dart';

/// يتحقق من وجود ملف ويعيد حجمه بالبايت، أو null إن لم يوجد.
/// الافتراضي فحص حقيقي متزامن (stat سريع)؛ في الاختبارات يُحقن بديل.
typedef FileSizeChecker = int? Function(String path);

int? _defaultFileSizeChecker(String path) {
  try {
    final file = File(path);
    if (!file.existsSync()) return null;
    return file.lengthSync();
  } catch (_) {
    return null;
  }
}

/// مدير حالة التحميلات (ChangeNotifier) — التنفيذ الخلفي الحقيقي
/// (المرحلة 5).
///
/// هذه الطبقة هي الجسر بين الواجهة و`YtdlpService` وقاعدة البيانات:
/// - تبدأ التحميلات وتتابع أحداث التقدّم من EventChannel.
/// - تحفظ كل تغيير في قاعدة البيانات (مصدر شاشتي التحميلات والمكتبة).
///
/// عقود المرحلة 5:
/// - **الطابور والتزامن:** حد أقصى للتحميلات المتزامنة (افتراضي 3،
///   من الإعدادات)؛ ما زاد ينتظر بحالة `queued` ويبدأ عند فراغ خانة.
/// - **الإيقاف/الاستئناف الحقيقي:** الإيقاف يقتل العملية الأصلية
///   ويُبقي الملف الجزئي `.part`؛ الاستئناف يعيد التشغيل مع
///   `--continue` وقالب الإخراج نفسه (فلا يُعاد التحميل من الصفر).
/// - **إعادة المحاولة التلقائية:** الأخطاء العابرة (شبكة/خادم مثقل)
///   تُعاد تلقائيًا حتى 3 مرات بمهل 5/15/30 ثانية؛ الأخطاء الدائمة
///   تفشل فورًا دون إعادة.
/// - **سلامة الملفات الناقصة:** لا يُوسم تحميل "مكتملًا" إلا بعد
///   التحقق من وجود الملف النهائي وحجمه > 0؛ عند الإلغاء يُحذف
///   الملف الجزئي (الجسر)، وعند الفشل يُبقى للاستئناف.
/// - **انقطاع الشبكة:** عند فقدان الاتصال تُوقف التحميلات الجارية
///   (دون تحرير خانات لعناصر منتظرة) وتُستأنف تلقائيًا عند عودته.
/// - **السرعة والوقت المتبقي:** سرعة بمتوسط متحرك قصير
///   (`DownloadSpeedTracker`) حتى لا يقفز العرض.
class DownloadManager extends ChangeNotifier {
  DownloadManager({
    required this.ytdlpService,
    required this.database,
    this.downloadsDir = defaultDownloadsDir,
    this.retryBackoffs = const [
      Duration(seconds: 5),
      Duration(seconds: 15),
      Duration(seconds: 30),
    ],
    FileSizeChecker? fileSizeChecker,
    this.connectivityMonitor,
  }) : _fileSizeChecker = fileSizeChecker ?? _defaultFileSizeChecker;

  /// مجلد الحفظ الافتراضي — يُمرَّر إلى الجسر كمسار مجلد (الجسر يضيف
  /// `/%(title)s.%(ext)s` بنفسه).
  static const String defaultDownloadsDir =
      '/storage/emulated/0/Download/Tahmeel';

  /// مفتاح إعداد الحد الأقصى للتحميلات المتزامنة في جدول الإعدادات.
  static const String maxConcurrentSettingKey = 'max_concurrent';

  static const int defaultMaxConcurrent = 3;

  final YtdlpService ytdlpService;
  final AppDatabase database;
  final String downloadsDir;

  /// مهل إعادة المحاولة التلقائية بالترتيب؛ طول القائمة = أقصى عدد
  /// محاولات تلقائية (افتراضي 3: 5ث/15ث/30ث).
  final List<Duration> retryBackoffs;

  final FileSizeChecker _fileSizeChecker;

  /// مراقب الشبكة (اختياري): null تعني بلا مراقبة (التحميلات تعمل
  /// وتفشل/تُعاد حسب أخطاء yt-dlp وحدها).
  final ConnectivityMonitor? connectivityMonitor;

  /// عدّاد يضمن فرادة المعرّفات حتى عند بدء تحميلين في الميلي ثانية
  /// نفسها (معرّف زمني وحده كان يتصادم ويدمج عنصرين في صف واحد).
  static int _nextId = 0;

  final List<DownloadItem> _items = [];
  StreamSubscription<DownloadProgress>? _progressSubscription;
  StreamSubscription<bool>? _connectivitySubscription;
  bool _initialized = false;
  int _maxConcurrent = defaultMaxConcurrent;
  bool _isOnline = true;

  /// متتبّع سرعة لكل عملية جارية.
  final Map<String, DownloadSpeedTracker> _speedTrackers = {};

  /// آخر وقت حُفظ فيه تقدّم كل عنصر في قاعدة البيانات — لخنق كتابات
  /// التقدّم (المرحلة 9): أحداث التقدّم تصل عدة مرات في الثانية،
  /// وكتابة قاعدة البيانات عند كل حدث إهدار للقرص والبطارية؛ تُحفظ
  /// الحالة في الذاكرة فورًا وتُكتب في القاعدة مرة كل ثانية كحد أقصى
  /// لكل عنصر. تغيّرات الحالة (اكتمال/فشل/إيقاف/إلغاء) تُحفظ فورًا
  /// دائمًا عبر `_applyUpdate` — الخنق للتقدّم فقط.
  final Map<String, DateTime> _lastProgressPersistedAt = {};

  /// عدد محاولات إعادة التلقائية المستخدمة لكل عنصر.
  final Map<String, int> _retryCounts = {};

  /// مؤقتات إعادة المحاولة المعلّقة لكل عنصر.
  final Map<String, Timer> _retryTimers = {};

  /// عناصر أُوقفت تلقائيًا بسبب انقطاع الشبكة (تُستأنف عند عودته).
  final Set<String> _networkPausedIds = {};

  /// عناصر في الطابور يجب أن تُستأنف بـ `--continue` عند بدئها
  /// (استئناف يدوي/تلقائي/عودة شبكة) بدل البدء من الصفر.
  final Set<String> _resumeIds = {};

  List<DownloadItem> get items => List.unmodifiable(_items);

  List<DownloadItem> get activeItems =>
      _items.where((item) => item.status.isActive).toList();

  List<DownloadItem> get completedItems =>
      _items.where((item) => item.status == DownloadStatus.completed).toList();

  /// الحد الأقصى الحالي للتحميلات المتزامنة (يُقرأ من الإعدادات).
  int get maxConcurrent => _maxConcurrent;

  /// عدد محاولات إعادة التلقائية المستخدمة لعنصر (للعرض "المحاولة n").
  int retryCountFor(String id) => _retryCounts[id] ?? 0;

  bool get isOnline => _isOnline;

  int get _activeCount =>
      _items.where((item) => item.status == DownloadStatus.downloading).length;

  DownloadItem? _itemById(String id) {
    final index = _items.indexWhere((item) => item.id == id);
    return index < 0 ? null : _items[index];
  }

  /// يحمّل السجل من قاعدة البيانات ويشترك في بث التقدّم (مرة واحدة)،
  /// ويقرأ حد التزامن من الإعدادات ويراقب الشبكة إن وُجد مراقب.
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    final maxSetting = await database.getSetting(maxConcurrentSettingKey);
    final parsed = int.tryParse(maxSetting ?? '');
    _maxConcurrent = parsed == null
        ? defaultMaxConcurrent
        : parsed.clamp(1, 5);
    if (connectivityMonitor != null) {
      try {
        _isOnline = await connectivityMonitor!.isOnline;
      } catch (_) {
        _isOnline = true;
      }
      _connectivitySubscription = connectivityMonitor!.onConnectivityChanged
          .listen(_onConnectivityChanged);
    }
    final stored = await database.getAllDownloads();
    // العناصر التي كانت "جارية" عند إغلاق التطبيق تُعرض كفاشلة (انقطع
    // الاتصال) — يمكن إعادة محاولتها من الواجهة.
    for (final item in stored) {
      if (item.status == DownloadStatus.downloading ||
          item.status == DownloadStatus.queued ||
          item.status == DownloadStatus.retrying) {
        final failed = item.copyWith(
          status: DownloadStatus.failed,
          error: null,
        );
        _items.add(failed);
        await database.updateDownload(failed);
      } else {
        _items.add(item);
      }
    }
    _progressSubscription = ytdlpService.progressStream.listen(
      _onProgress,
      onError: (_) {},
    );
    notifyListeners();
  }

  @override
  void dispose() {
    for (final timer in _retryTimers.values) {
      timer.cancel();
    }
    _retryTimers.clear();
    _progressSubscription?.cancel();
    _connectivitySubscription?.cancel();
    super.dispose();
  }

  /// يغيّر الحد الأقصى للتحميلات المتزامنة ويحفظه، ثم يضخ الطابور.
  Future<void> setMaxConcurrent(int value) async {
    _maxConcurrent = value.clamp(1, 5);
    try {
      await database.setSetting(
        maxConcurrentSettingKey,
        _maxConcurrent.toString(),
      );
    } catch (_) {
      // الإعداد ثانوي — القيمة في الذاكرة هي الفاعلة.
    }
    notifyListeners();
    _pumpQueue();
  }

  /// يبدأ تحميلًا جديدًا ويعيده. يدخل العنصر الطابور أولًا؛ إن وُجدت
  /// خانة حرة يبدأ فورًا، وإلا يبقى `queued` حتى تفرغ خانة.
  Future<DownloadItem> startDownload({
    required String url,
    required String title,
    required String platform,
    required MediaType mediaType,
    required String formatId,
    required String qualityLabel,
    String? audioFormat,
    String? thumbnail,
    int? totalBytes,
    double? durationSeconds,
  }) async {
    final id = 'dl_${DateTime.now().millisecondsSinceEpoch}_${++_nextId}';
    final item = DownloadItem(
      id: id,
      url: url,
      title: title,
      platform: platform,
      mediaType: mediaType,
      formatId: formatId,
      audioFormat: audioFormat,
      qualityLabel: qualityLabel,
      outputPath: downloadsDir,
      thumbnail: thumbnail,
      totalBytes: totalBytes,
      durationSeconds: durationSeconds,
      status: DownloadStatus.queued,
      createdAt: DateTime.now(),
    );
    _items.insert(0, item);
    await database.insertDownload(item);
    notifyListeners();
    _pumpQueue();
    return _itemById(id) ?? item;
  }

  /// يوقف تحميلًا مؤقتًا: يقتل العملية الأصلية ويُبقي الملف الجزئي
  /// للاستئناف. يحرّر خانة في الطابور.
  Future<void> pauseDownload(String id) async {
    final item = _itemById(id);
    if (item == null) return;
    if (item.status != DownloadStatus.downloading &&
        item.status != DownloadStatus.queued) {
      return;
    }
    _cancelRetryTimer(id);
    _networkPausedIds.remove(id);
    _resumeIds.remove(id);
    if (item.status == DownloadStatus.downloading) {
      try {
        await ytdlpService.pauseDownload(id);
      } on YtdlpException {
        // العملية ربما انتهت بالفعل؛ نكمل تغيير الحالة.
      }
    }
    _speedTrackers.remove(id);
    _applyUpdate(item.copyWith(status: DownloadStatus.paused));
    _pumpQueue();
  }

  /// يستأنف تحميلًا متوقفًا/فاشلًا/مُعادًا: يعيد تشغيله مع `--continue`
  /// من الملف الجزئي (دون تصفير التقدّم). إن لم توجد خانة حرة يبقى
  /// في الطابور حتى تفرغ خانة.
  Future<void> resumeDownload(String id) async {
    final item = _itemById(id);
    if (item == null) return;
    if (item.status != DownloadStatus.paused &&
        item.status != DownloadStatus.failed &&
        item.status != DownloadStatus.retrying) {
      return;
    }
    _cancelRetryTimer(id);
    _retryCounts.remove(id);
    _networkPausedIds.remove(id);
    _resumeIds.add(id);
    _applyUpdate(
      item.copyWith(status: DownloadStatus.queued, clearError: true),
    );
    _pumpQueue();
  }

  /// يعيد محاولة تحميل فشل (يدويًا): تلغي أي إعادة تلقائية معلّقة
  /// وتبدأ محاولة جديدة من الملف الجزئي.
  Future<void> retryDownload(String id) => resumeDownload(id);

  /// يلغي تحميلًا: يقتل العملية الجارية ويحذف ملفها الجزئي (الجسر)،
  /// أو يحذف الجزئي لعنصر متوقف/فاشل، ثم يحرّر خانة في الطابور.
  Future<void> cancelDownload(String id) async {
    final item = _itemById(id);
    if (item == null) return;
    _cancelRetryTimer(id);
    _retryCounts.remove(id);
    _networkPausedIds.remove(id);
    _resumeIds.remove(id);
    if (item.status == DownloadStatus.downloading) {
      try {
        await ytdlpService.cancelDownload(id);
      } on YtdlpException {
        // العملية ربما انتهت بالفعل.
      }
    } else if (item.status == DownloadStatus.paused ||
        item.status == DownloadStatus.failed ||
        item.status == DownloadStatus.retrying) {
      // بلا عملية جارية — لكن قد يبقى ملف جزئي من محاولة سابقة.
      try {
        await ytdlpService.deletePartial(id);
      } on YtdlpException {
        // الحذف أفضل جهد؛ العنصر يُلغى في كل الأحوال.
      }
    }
    _speedTrackers.remove(id);
    _applyUpdate(item.copyWith(status: DownloadStatus.cancelled));
    _pumpQueue();
  }

  /// يحذف عنصرًا من القائمة والسجل (دون حذف الملف — الملفات تُحذف من
  /// المكتبة في المرحلة 6). الواجهة تُحدَّث أولًا، ثم يُحفظ الحذف.
  Future<void> removeDownload(String id) async {
    _cancelRetryTimer(id);
    _retryCounts.remove(id);
    _networkPausedIds.remove(id);
    _resumeIds.remove(id);
    _lastProgressPersistedAt.remove(id);
    final index = _items.indexWhere((item) => item.id == id);
    if (index < 0) return;
    _items.removeAt(index);
    notifyListeners();
    try {
      await database.deleteDownload(id);
    } catch (_) {
      // السجل المحلي ثانوي — القائمة في الذاكرة هي مصدر الواجهة.
    }
    _pumpQueue();
  }

  /// يمسح كل السجل (من الإعدادات). الواجهة تُحدَّث أولًا، ثم يُحفظ المسح.
  ///
  /// يمسح السجلات فقط — **لا يحذف أي ملف محمّل من الجهاز** (الملفات
  /// تُحذف من المكتبة فقط، وباختيار المستخدم لكل ملف).
  ///
  /// قبل المسح تُلغى التحميلات الجارية/المتوقفة/الفاشلة/المُعادة عبر
  /// `cancelDownload` حتى لا تبقى عمليات أصلية يتيمة تنزّل ملفات بلا
  /// سجل بعد المسح (ثغرة المرحلة 7: كان المسح يمسح القائمة وقاعدة
  /// البيانات فقط بينما عمليات yt-dlp الجارية تستمر في الكتابة).
  Future<void> clearHistory() async {
    for (final item in List<DownloadItem>.of(_items)) {
      if (!item.status.isTerminal) {
        await cancelDownload(item.id);
      }
    }
    for (final timer in _retryTimers.values) {
      timer.cancel();
    }
    _retryTimers.clear();
    _retryCounts.clear();
    _networkPausedIds.clear();
    _resumeIds.clear();
    _speedTrackers.clear();
    _lastProgressPersistedAt.clear();
    _items.clear();
    notifyListeners();
    try {
      await database.clearDownloads();
    } catch (_) {
      // انظر removeDownload.
    }
  }

  /// يضخ الطابور: يبدأ أقدم العناصر المنتظرة ما دامت خانات حرة
  /// والاتصال متاحًا. الاستئنافات (في `_resumeIds`) تُمرَّر
  /// `--continue`.
  void _pumpQueue() {
    if (!_isOnline) return;
    while (_activeCount < _maxConcurrent) {
      final queued = _items
          .where((item) => item.status == DownloadStatus.queued)
          .toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      if (queued.isEmpty) return;
      final next = queued.first;
      final resume = _resumeIds.remove(next.id);
      _applyUpdate(
        next.copyWith(status: DownloadStatus.downloading, clearError: true),
      );
      unawaited(_startNative(next, resume: resume));
    }
  }

  Future<void> _startNative(
    DownloadItem item, {
    required bool resume,
  }) async {
    try {
      await ytdlpService.startDownload(
        url: item.url,
        formatId: item.formatId,
        audioFormat: item.audioFormat,
        outputPath: downloadsDir,
        processId: item.id,
        resume: resume,
      );
    } on YtdlpException catch (e) {
      // الخطأ يُسجَّل على العنصر نفسه — المتصل قد لا ينتظر النتيجة
      // (unawaited)، والرمي حينها خطأ غير معالَج.
      await _handleFailure(item, e.message);
    }
  }

  void _onProgress(DownloadProgress event) {
    final item = _itemById(event.processId);
    if (item == null) return;
    if (event.isCompleted) {
      unawaited(_handleCompleted(item, event));
      return;
    }
    if (event.isFailed) {
      unawaited(_handleFailure(item, event.error));
      return;
    }
    if (event.isCancelled) {
      _speedTrackers.remove(event.processId);
      _cancelRetryTimer(event.processId);
      if (item.status.isTerminal) return;
      _applyUpdate(item.copyWith(status: DownloadStatus.cancelled));
      _pumpQueue();
      return;
    }
    if (event.isPaused) {
      _speedTrackers.remove(event.processId);
      if (item.status != DownloadStatus.downloading &&
          item.status != DownloadStatus.queued) {
        return;
      }
      // التقدّم يُحفظ كما هو — لا يُصفَّر (الاستئناف يكمله).
      _applyUpdate(item.copyWith(status: DownloadStatus.paused));
      _pumpQueue();
      return;
    }
    // تقدّم عادي — فقط لعنصر جارٍ فعلًا (تجاهل الأحداث المتأخرة
    // بعد إيقاف/إلغاء/إكمال).
    if (item.status != DownloadStatus.downloading) return;
    final now = DateTime.now();
    final total = event.totalBytes ?? item.totalBytes;
    final downloaded = total == null
        ? event.downloadedBytes
        : (total * event.progress / 100).round();
    int? speed;
    int? eta = event.etaInSeconds;
    if (downloaded != null) {
      final tracker = _speedTrackers.putIfAbsent(
        event.processId,
        () => DownloadSpeedTracker(),
      );
      speed = tracker.addSample(downloaded, now);
      if (total != null && speed != null) {
        eta =
            DownloadSpeedTracker.etaSeconds(
              totalBytes: total,
              downloadedBytes: downloaded,
              speedBytesPerSec: speed,
            ) ??
            eta;
      }
    }
    _applyProgressUpdate(
      item.copyWith(
        progress: event.progress,
        downloadedBytes: downloaded,
        totalBytes: total,
        speedBytesPerSec: speed ?? item.speedBytesPerSec,
        etaInSeconds: eta,
        status: DownloadStatus.downloading,
      ),
    );
  }

  /// اكتمال: يُوسم مكتملًا فقط بعد التحقق من وجود الملف النهائي
  /// وحجمه > 0؛ وإلا يُوسم فاشلًا (الملف مفقود/فارغ) بدل إظهار تحميل
  /// ناقص كمكتمل.
  Future<void> _handleCompleted(
    DownloadItem item,
    DownloadProgress event,
  ) async {
    final current = _itemById(item.id);
    if (current == null || current.status.isTerminal) return;
    _speedTrackers.remove(item.id);
    _retryCounts.remove(item.id);
    _cancelRetryTimer(item.id);
    final path = event.filePath ?? current.resolvedFilePath;
    final size = _fileSizeChecker(path);
    if (size == null || size <= 0) {
      _applyUpdate(
        current.copyWith(
          status: DownloadStatus.failed,
          error: StringsAr.errorFileNotFound,
        ),
      );
      _pumpQueue();
      return;
    }
    final done = current.copyWith(
      progress: 100,
      status: DownloadStatus.completed,
      filePath: event.filePath ?? path,
      fileSize: size,
      downloadedBytes: size,
    );
    _applyUpdate(done);
    _pumpQueue();
  }

  /// فشل: الأخطاء العابرة تُجدول إعادة تلقائية (حتى حد المهل)؛
  /// غيرها تفشل فورًا.
  Future<void> _handleFailure(DownloadItem item, String? rawError) async {
    final current = _itemById(item.id);
    if (current == null || current.status.isTerminal) return;
    _speedTrackers.remove(item.id);
    final used = _retryCounts[item.id] ?? 0;
    if (isTransientError(rawError) && used < retryBackoffs.length) {
      final attempt = used + 1;
      _retryCounts[item.id] = attempt;
      final delay = retryBackoffs[attempt - 1];
      _applyUpdate(
        current.copyWith(
          status: DownloadStatus.retrying,
          error: mapYtdlpError(rawError),
        ),
      );
      _retryTimers[item.id]?.cancel();
      _retryTimers[item.id] = Timer(delay, () {
        _retryTimers.remove(item.id);
        final now = _itemById(item.id);
        if (now == null || now.status != DownloadStatus.retrying) return;
        _resumeIds.add(item.id);
        _applyUpdate(
          now.copyWith(status: DownloadStatus.queued, clearError: true),
        );
        _pumpQueue();
      });
      return;
    }
    _applyUpdate(
      current.copyWith(
        status: DownloadStatus.failed,
        error: mapYtdlpError(rawError),
      ),
    );
    // عدد المحاولات يُبقى عمدًا: الواجهة تعرض "المحاولة n من 3" على
    // البطاقة الفاشلة؛ يُصفَّر عند استئناف/إعادة يدوية أو نجاح أو إلغاء.
    _pumpQueue();
  }

  /// تغيّر الاتصال: انقطاع يوقف الجاري دون تحرير خانات (بلا اتصال
  /// لا يبدأ شيء)؛ عودة تستأنف الموقوفين بسبب الشبكة عبر الطابور.
  Future<void> _onConnectivityChanged(bool online) async {
    _isOnline = online;
    if (!online) {
      final active = _items
          .where((item) => item.status == DownloadStatus.downloading)
          .toList();
      for (final item in active) {
        _networkPausedIds.add(item.id);
        try {
          await ytdlpService.pauseDownload(item.id);
        } on YtdlpException {
          // العملية ربما انتهت؛ نكمل تغيير الحالة.
        }
        _speedTrackers.remove(item.id);
        _applyUpdate(
          item.copyWith(
            status: DownloadStatus.paused,
            error: StringsAr.errorNetwork,
          ),
        );
      }
      return;
    }
    final toResume = _networkPausedIds.where((id) {
      final item = _itemById(id);
      return item != null && item.status == DownloadStatus.paused;
    }).toList();
    _networkPausedIds.clear();
    for (final id in toResume) {
      _resumeIds.add(id);
      final item = _itemById(id);
      if (item != null) {
        _applyUpdate(
          item.copyWith(status: DownloadStatus.queued, clearError: true),
        );
      }
    }
    _pumpQueue();
  }

  void _cancelRetryTimer(String id) {
    _retryTimers.remove(id)?.cancel();
  }

  /// يحدّث عنصرًا في الذاكرة فورًا ويخطر الواجهة، ثم يحفظه في قاعدة
  /// البيانات في الخلفية دون حجب الواجهة.
  void _applyUpdate(DownloadItem updated) {
    final index = _items.indexWhere((item) => item.id == updated.id);
    if (index < 0) return;
    _items[index] = updated;
    notifyListeners();
    // تغيّر حالة (أو أي تحديث غير تقدّم) يُحفظ فورًا — ويُصفّر خنق
    // التقدّم لهذا العنصر حتى يُحفظ التقدّم التالي دون انتظار.
    _lastProgressPersistedAt.remove(updated.id);
    unawaited(database.updateDownload(updated).catchError((_) {}));
  }

  /// تحديث تقدّم فقط: الذاكرة والواجهة فورًا، وقاعدة البيانات مرة
  /// كل ثانية كحد أقصى لكل عنصر (انظر `_lastProgressPersistedAt`).
  /// عند إغلاق التطبيق تُحوَّل الجارية إلى فاشلة في `init()` على أي
  /// حال، فالتقدّم المحفوظ تجميلي فقط ولا ضرر من تقادمه ثانية.
  void _applyProgressUpdate(DownloadItem updated) {
    final index = _items.indexWhere((item) => item.id == updated.id);
    if (index < 0) return;
    _items[index] = updated;
    notifyListeners();
    final now = DateTime.now();
    final last = _lastProgressPersistedAt[updated.id];
    if (last == null ||
        now.difference(last) >= const Duration(seconds: 1)) {
      _lastProgressPersistedAt[updated.id] = now;
      unawaited(database.updateDownload(updated).catchError((_) {}));
    }
  }
}
