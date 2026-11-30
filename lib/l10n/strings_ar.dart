/// كل نصوص واجهة التطبيق بالعربية في ملف واحد.
///
/// القاعدة (من DAYN): لا توجد سلاسل عربية مبعثرة في الشاشات؛ أي نص جديد
/// يظهر في الواجهة يُضاف هنا أولًا.
class StringsAr {
  StringsAr._();

  static const String appName = 'تحميل';
  static const String appTagline = 'حمّل الفيديو والصور والصوت من المنصات عبر الرابط';

  // التنقل السفلي
  static const String navHome = 'الرئيسية';
  static const String navDownloads = 'التحميلات';
  static const String navLibrary = 'المكتبة';
  static const String navSettings = 'الإعدادات';

  // الرئيسية
  static const String pasteLinkHint = 'الصق رابط الفيديو أو الصورة هنا...';
  static const String pasteButton = 'لصق';
  static const String analyzeButton = 'تحليل';
  static const String clipboardDetected = 'تم العثور على رابط في الحافظة';
  static const String useClipboardLink = 'استخدام الرابط';
  static const String emptyLink = 'الصق رابطًا أولًا';
  static const String activeDownloads = 'التحميلات النشطة';
  static const String recentDownloads = 'أحدث التحميلات';
  static const String noDownloadsYet = 'لا توجد تحميلات بعد';
  static const String noActiveDownloads = 'لا توجد تحميلات نشطة';

  // التحليل
  static const String analysisTitle = 'تحليل الرابط';
  static const String analyzing = 'جارٍ تحليل الرابط...';
  static const String chooseQuality = 'اختر الجودة';
  static const String chooseFormat = 'اختر الصيغة';
  static const String videoSection = 'الفيديو';
  static const String audioSection = 'الصوت';
  static const String noVideoFormats = 'لا توجد صيغ فيديو متاحة';
  static const String noAudioFormats = 'لا توجد صيغ صوت متاحة';
  static const String selectAll = 'تحديد الكل';
  static const String deselectAll = 'إلغاء تحديد الكل';
  static const String albumDownloadHint = 'اختر العناصر ثم اضغط تحميل الكل';
  static const String downloadButton = 'تحميل';
  static const String downloadAll = 'تحميل الكل';
  static const String downloadStarted = 'بدأ التحميل';
  static const String albumTitle = 'ألبوم';
  static const String albumItems = 'عناصر';
  static const String originalQuality = 'الجودة الأصلية';
  static const String unknownSize = 'الحجم غير معروف';
  static const String unknownDuration = 'المدة غير معروفة';
  static const String unknownTitle = 'بدون عنوان';
  static const String fileSizeLabel = 'الحجم';
  static const String durationLabel = 'المدة';
  static const String platformLabel = 'المنصة';

  static String selectedItems(int count) => '$count عناصر محددة';

  // التحميلات
  static const String downloadsTitle = 'التحميلات';
  static const String downloadsEmpty = 'لا توجد تحميلات بعد';
  static const String queued = 'في الانتظار';
  static const String paused = 'متوقف مؤقتًا';
  static const String downloading = 'جارٍ التحميل';
  static const String completed = 'مكتمل';
  static const String failed = 'فشل';
  static const String cancelled = 'أُلغي';
  static const String pause = 'إيقاف مؤقت';
  static const String resume = 'استئناف';
  static const String cancel = 'إلغاء';
  static const String retry = 'إعادة المحاولة';
  static const String retrying = 'ستُعاد المحاولة';
  static const String autoRetryScheduled = 'ستتم إعادة المحاولة تلقائيًا';
  static const String maxConcurrentDownloads = 'التحميلات المتزامنة';
  static const String errorFileNotFound =
      'اكتمل التحميل لكن لم يتم العثور على الملف';

  static String retryAttempt(int attempt, int max) =>
      'المحاولة $attempt من $max';
  static const String remove = 'حذف';
  static const String remainingTime = 'الوقت المتبقي';
  static const String downloadSpeed = 'السرعة';
  static const String unknownEta = 'غير معروف';
  static const String videoLabel = 'فيديو';
  static const String audioLabel = 'صوت';
  static const String imageLabel = 'صورة';

  // المكتبة
  static const String libraryTitle = 'المكتبة';
  static const String videosTab = 'فيديو';
  static const String audioTab = 'صوت';
  static const String imagesTab = 'صور';
  static const String searchHint = 'ابحث في التحميلات...';
  static const String searchNoResults = 'لا توجد نتائج مطابقة';
  static const String share = 'مشاركة';
  static const String delete = 'حذف';
  static const String deleteConfirm = 'هل تريد حذف هذا الملف؟';
  static const String deleteConfirmTitle = 'تأكيد الحذف';
  static const String confirmDelete = 'حذف';
  static const String cancelAction = 'تراجع';
  static const String fileDeleted = 'تم حذف الملف';
  static const String openWith = 'فتح بتطبيق آخر';
  static const String tapToPlay = 'اضغط للتشغيل';
  static const String emptyLibrary = 'المكتبة فارغة';
  static const String play = 'تشغيل';
  static const String fullscreen = 'ملء الشاشة';
  static const String exitFullscreen = 'الخروج من ملء الشاشة';
  static const String playbackSpeed = 'سرعة التشغيل';
  static const String fileNotFound =
      'الملف غير موجود على الجهاز — ربما نُقل أو حُذف من خارج التطبيق';
  static const String deleteRecord = 'حذف السجل';
  static const String playerError = 'تعذّر تشغيل هذا الملف';
  static const String loadingMedia = 'جارٍ تحميل الوسائط...';
  static const String nextTrack = 'التالي';
  static const String previousTrack = 'السابق';
  static const String stopPlayback = 'إيقاف التشغيل';
  static const String sortLabel = 'الترتيب';
  static const String sortNewest = 'الأحدث أولًا';
  static const String sortOldest = 'الأقدم أولًا';
  static const String sortLargest = 'الأكبر حجمًا';
  static const String sortByName = 'الاسم';

  static String imageCounter(int index, int total) => '$index من $total';
  static const String zoomIn = 'تكبير الصورة';
  static const String zoomOut = 'تصغير الصورة';

  // الإعدادات
  static const String settingsTitle = 'الإعدادات';
  static const String downloadFolder = 'مجلد الحفظ';
  static const String defaultQuality = 'الجودة الافتراضية';
  static const String bestQuality = 'الأفضل تلقائيًا';
  static const String audioOnlyQuality = 'صوت فقط';
  static const String updateYtdlp = 'تحديث أداة التحميل (yt-dlp)';
  static const String updateYtdlpChecking = 'جارٍ تحديث أداة التحميل...';
  static const String updateYtdlpDone = 'تم تحديث أداة التحميل';
  static const String updateYtdlpAlreadyLatest = 'أداة التحميل محدثة بالفعل';
  static const String updateYtdlpFailed = 'تعذّر تحديث أداة التحميل';
  static const String ytdlpUpdateAvailable =
      'يتوفر تحديث لأداة التحميل (yt-dlp)';
  static const String updateNow = 'حدّث الآن';
  static const String clearHistory = 'مسح السجل';
  static const String clearHistoryConfirm =
      'سيتم مسح سجل التحميلات من التطبيق نهائيًا، وتبقى الملفات المحمّلة على جهازك دون تغيير. هل تريد المتابعة؟';
  static const String clearHistoryDone = 'تم مسح السجل';
  static const String clearHistoryOnly = 'مسح سجل التحميلات فقط';
  static const String resetSettings = 'إعادة تعيين الإعدادات';
  static const String resetSettingsConfirm =
      'سيتم استعادة الجودة الافتراضية (الأفضل) والتحميلات المتزامنة (3). هل تريد المتابعة؟';
  static const String resetSettingsDone = 'تمت إعادة تعيين الإعدادات';
  static const String aboutApp = 'حول التطبيق';
  static const String versionLabel = 'الإصدار';
  static const String versionValue = '0.1.0';
  static const String aboutText =
      'تحميل — تطبيق مفتوح المصدر (GPLv3) لتحميل الوسائط من المنصات عبر الرابط. '
      'كل المعالجة تتم على جهازك، دون أي سيرفر.';
  static const String sourceCodeNote =
      'الكود المصدري متاح برخصة GPLv3، ويُنشر على GitHub مع الإصدار الأول.';

  // الأخطاء
  static const String errorInvalidLink = 'الرابط غير صالح';
  static const String errorNoMediaFound = 'لم يتم العثور على وسائط في هذا الرابط';
  static const String errorNetwork = 'تحقق من اتصال الإنترنت وحاول مرة أخرى';
  static const String errorPrivateContent =
      'هذا المحتوى خاص أو يتطلب تسجيل الدخول، وهو غير مدعوم في هذا الإصدار';
  static const String errorUnknown = 'حدث خطأ غير متوقع';
  static const String errorEngineNotReady =
      'أداة التحميل غير جاهزة بعد. أعد تشغيل التطبيق وحاول مرة أخرى';
  static const String errorUnsupportedPlatform =
      'هذه المنصة غير مدعومة بعد — جرّب رابطًا من تيك توك أو إنستغرام أو فيسبوك أو يوتيوب أو إكس أو ريديت أو بينترست أو فيميو أو ديلي موشن';
  static const String errorYtdlpOutdated =
      'أداة التحميل قديمة — حدّثها من زر «تحديث أداة التحميل» في الإعدادات';
  static const String errorGeoBlocked =
      'هذا المحتوى غير متاح في منطقتك الجغرافية';
  static const String errorFormatUnavailable =
      'الصيغة المطلوبة غير متاحة لهذا الرابط';

  // خيارات التحميل (المرحلة 4)
  static const String mp3OptionLabel = 'MP3';
  static const String m4aOptionLabel = 'M4A';
  static const String originalAudioLabel = 'الصوت الأصلي';
  static const String bestImageLabel = 'أعلى دقة';

  static String originalAudioWithExt(String ext) => 'الأصلي ($ext)';
}
