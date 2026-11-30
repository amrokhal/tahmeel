/// دوال تنسيق خالصة (بدون حالة) لعرض الأحجام والمدد والسرعات.
///
/// الأرقام غربية 0-9 (قرار منذر)، والوحدات اللاتينية المعتادة في الواجهات
/// العربية (KB / MB / GB).
class Formatters {
  Formatters._();

  /// ينسيق عدد بايتات إلى نص، مثل "1.5 MB" أو "850 KB" أو "42 B".
  static String formatBytes(int? bytes) {
    if (bytes == null) return '';
    if (bytes < 0) return '';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  /// ينسيق مدة بالثواني إلى "mm:ss" أو "h:mm:ss".
  ///
  /// القيم غير المحدودة (Infinity) ترمي في `round()` (مُثبت باختبار
  /// استكشافي)، فتُعامل كمدة مجهولة وتُعاد سلسلة فارغة.
  static String formatDuration(double? seconds) {
    if (seconds == null || !seconds.isFinite || seconds < 0) return '';
    final total = seconds.round();
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final secs = total % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = secs.toString().padLeft(2, '0');
    if (hours > 0) return '$hours:$mm:$ss';
    return '$mm:$ss';
  }

  /// ينسيق سرعة بالبايت/ثانية، مثل "1.2 MB/ث".
  static String formatSpeed(int? bytesPerSecond) {
    if (bytesPerSecond == null || bytesPerSecond <= 0) return '';
    return '${formatBytes(bytesPerSecond)}/ث';
  }

  /// ينسيق وقتًا متبقيًا بالثواني إلى "45 ث" أو "3 د 20 ث" أو "1 س 5 د".
  static String formatEta(int? seconds) {
    if (seconds == null || seconds < 0) return '';
    if (seconds < 60) return '$seconds ث';
    final minutes = seconds ~/ 60;
    final secs = seconds % 60;
    if (minutes < 60) return '$minutes د $secs ث';
    final hours = minutes ~/ 60;
    final mins = minutes % 60;
    return '$hours س $mins د';
  }

  /// ينسيق نسبة تقدّم 0..100 إلى "45%".
  static String formatPercent(double progress) =>
      '${progress.clamp(0, 100).round()}%';
}
