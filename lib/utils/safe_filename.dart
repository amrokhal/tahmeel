/// تنظيف عنوان وسائط ليُستخدم كاسم ملف داخل مجلد التحميلات.
///
/// العناوين تأتي من JSON غير موثوق (مخرجات yt-dlp لمنصات خارجية)، وقد
/// تحتوي على محارف مسارات (`/` أو `\` أو `..`) أو محارف تحكم.
/// بدون تنظيف، المسار الاحتياطي `outputPath/title` في
/// `DownloadItem.resolvedFilePath` قد يخرج من مجلد التحميلات، فيُفحص
/// أو يُحذف أو يُشارك ملف خارج `Downloads/Tahmeel` خطأً.
///
/// القواعد:
/// - `/` و`\` ومحارف التحكم (< 0x20) تُستبدل بـ `_`.
/// - النقاط البادئة تُزال (فلا يبقى `..` أبدًا).
/// - تُزال المسافات البادئة/اللاحقة، ويُقصّ الطول إلى 200 محرفًا.
/// - إن لم يبقَ شيء يُعاد `'تحميل'`.
String sanitizeFileName(String title) {
  var cleaned = title.replaceAll(RegExp(r'[/\\\x00-\x1f]'), '_');
  cleaned = cleaned.trim();
  // إزالة النقاط البادئة (مثل ".." أو "...") — لا صعود لمجلد أب أبدًا.
  cleaned = cleaned.replaceFirst(RegExp(r'^\.+'), '');
  cleaned = cleaned.trim();
  if (cleaned.length > 200) {
    cleaned = cleaned.substring(0, 200).trim();
  }
  if (cleaned.isEmpty) return 'تحميل';
  return cleaned;
}
