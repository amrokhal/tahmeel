/// متتبّع سرعة تنزيل — يقدّر السرعة بمتوسط متحرك قصير فوق نافذة زمنية.
///
/// الهدف (المرحلة 5): أحداث التقدّم من الجسر تصل على دفعات غير منتظمة،
/// فالسرعة المحسوبة من فرق حدثين متتاليين تقفز بشدة في الواجهة.
/// المتوسط المتحرك فوق آخر 10 ثوانٍ يملّس العرض.
///
/// خالص وقابل للاختبار: تُمرَّر الطوابع الزمنية صراحةً، فلا يعتمد
/// المنطق على ساعة النظام.
class DownloadSpeedTracker {
  DownloadSpeedTracker({
    this.window = const Duration(seconds: 10),
    this.minSpan = const Duration(seconds: 1),
  });

  /// النافذة الزمنية للمتوسط المتحرك.
  final Duration window;

  /// أقل امتداد زمني بين أول عينة وآخرها قبل احتساب سرعة.
  final Duration minSpan;

  final List<_SpeedSample> _samples = [];

  /// يسجّل عينة (بايتات منزّلة، لحظة القياس) ويعيد السرعة المقدّرة
  /// بالبايت/ثانية، أو null إن لم تتوفر عينات كافية بعد.
  int? addSample(int downloadedBytes, DateTime at) {
    _samples.add(_SpeedSample(downloadedBytes, at));
    final cutoff = at.subtract(window);
    _samples.removeWhere((sample) => sample.at.isBefore(cutoff));
    if (_samples.length < 2) return null;
    final first = _samples.first;
    final last = _samples.last;
    final spanMs = last.at.difference(first.at).inMilliseconds;
    if (spanMs < minSpan.inMilliseconds) return null;
    final delta = last.bytes - first.bytes;
    if (delta <= 0) return null;
    return (delta * 1000 / spanMs).round();
  }

  /// يقدّر الوقت المتبقي بالثواني من السرعة الحالية، أو null إن تعذّر
  /// (بلا حجم كلي أو بلا سرعة).
  static int? etaSeconds({
    required int? totalBytes,
    required int? downloadedBytes,
    required int? speedBytesPerSec,
  }) {
    if (totalBytes == null ||
        downloadedBytes == null ||
        speedBytesPerSec == null) {
      return null;
    }
    if (speedBytesPerSec <= 0) return null;
    final remaining = totalBytes - downloadedBytes;
    if (remaining <= 0) return 0;
    return (remaining / speedBytesPerSec).ceil();
  }

  void reset() => _samples.clear();
}

class _SpeedSample {
  const _SpeedSample(this.bytes, this.at);

  final int bytes;
  final DateTime at;
}
