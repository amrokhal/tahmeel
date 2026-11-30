/// كشف المنصة من رابط — خالص وقابل للاختبار.
///
/// يُستخدم قبل أي استدعاء لـ `getInfo`: المنصات غير المعروفة تُرفض
/// برسالة عربية واضحة بدل إرسال الرابط إلى yt-dlp وانتظار فشل غامض.
/// يتضمن الروابط المختصرة الشائعة (youtu.be، vt.tiktok.com، fb.watch...).
enum PlatformId {
  tiktok,
  instagram,
  facebook,
  youtube,
  x,
  reddit,
  pinterest,
  vimeo,
  dailymotion,
  unknown,
}

/// منصة مكتشفة من رابط: معرّفها واسمها المعروض.
class DetectedPlatform {
  const DetectedPlatform(this.id, this.displayName);

  final PlatformId id;
  final String displayName;

  bool get isSupported => id != PlatformId.unknown;
}

DetectedPlatform detectPlatform(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) {
    return const DetectedPlatform(PlatformId.unknown, '');
  }
  var host = uri.host.toLowerCase();
  if (host.startsWith('www.')) host = host.substring(4);
  if (host.startsWith('m.')) host = host.substring(2);
  if (host.startsWith('mobile.')) host = host.substring(7);

  bool matches(Set<String> hosts) =>
      hosts.contains(host) ||
      hosts.any((h) => host.endsWith('.$h'));

  if (matches({'tiktok.com', 'vt.tiktok.com', 'vm.tiktok.com'})) {
    return const DetectedPlatform(PlatformId.tiktok, 'TikTok');
  }
  if (matches({'instagram.com', 'instagr.am'})) {
    return const DetectedPlatform(PlatformId.instagram, 'Instagram');
  }
  if (matches({'facebook.com', 'fb.com', 'fb.watch'})) {
    return const DetectedPlatform(PlatformId.facebook, 'Facebook');
  }
  if (matches({'youtube.com', 'youtu.be', 'youtube-nocookie.com'})) {
    return const DetectedPlatform(PlatformId.youtube, 'YouTube');
  }
  if (matches({'twitter.com', 'x.com'})) {
    return const DetectedPlatform(PlatformId.x, 'X');
  }
  if (matches({'reddit.com', 'redd.it'})) {
    return const DetectedPlatform(PlatformId.reddit, 'Reddit');
  }
  if (matches({'pinterest.com', 'pin.it'})) {
    return const DetectedPlatform(PlatformId.pinterest, 'Pinterest');
  }
  if (matches({'vimeo.com'})) {
    return const DetectedPlatform(PlatformId.vimeo, 'Vimeo');
  }
  if (matches({'dailymotion.com', 'dai.ly'})) {
    return const DetectedPlatform(PlatformId.dailymotion, 'Dailymotion');
  }
  return const DetectedPlatform(PlatformId.unknown, '');
}
