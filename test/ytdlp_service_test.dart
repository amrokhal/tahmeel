import 'dart:io';

import 'package:downloader/models/media_info.dart';
import 'package:downloader/services/ytdlp_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channelName = 'com.tahmeel.downloader/ytdlp';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late YtdlpService service;
  final calls = <MethodCall>[];

  String readFixture(String name) =>
      File('test/fixtures/$name').readAsStringSync();

  setUp(() {
    calls.clear();
    service = YtdlpService();
    messenger.setMockMethodCallHandler(
      const MethodChannel(channelName),
      (MethodCall call) async {
        calls.add(call);
        switch (call.method) {
          case 'initialize':
            return null;
          case 'isInitialized':
            return true;
          case 'getInfo':
            return readFixture('youtube_video.json');
          case 'startDownload':
            return null;
          case 'cancelDownload':
            return null;
          case 'pauseDownload':
            return null;
          case 'deletePartial':
            return null;
          case 'updateYtdlp':
            return true;
          default:
            throw PlatformException(
              code: 'unimplemented',
              message: 'no mock for ${call.method}',
            );
        }
      },
    );
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(
      const MethodChannel(channelName),
      null,
    );
  });

  test('isInitialized يعيد true من الطبقة الأصلية', () async {
    expect(await service.isInitialized(), isTrue);
    expect(calls.single.method, 'isInitialized');
  });

  test('initialize يستدعي بدء التهيئة مرة واحدة دون انتظارها', () async {
    await service.initialize();
    expect(calls.single.method, 'initialize');
  });

  test('getInfo يحلّل JSON القادم من Kotlin إلى MediaInfo', () async {
    final info = await service.getInfo(
      'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
    );
    expect(info, isA<MediaInfo>());
    expect(info.title, 'فيديو تجريبي — اختبار الجودات');
    expect(info.bestVideoFormat?.height, 1080);
    expect(calls.single.method, 'getInfo');
    expect(
      (calls.single.arguments as Map)['url'],
      'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
    );
  });

  test('getInfo يحوّل PlatformException إلى YtdlpException', () async {
    messenger.setMockMethodCallHandler(
      const MethodChannel(channelName),
      (MethodCall call) async {
        throw PlatformException(
          code: 'YDL_ERROR',
          message: 'الرابط غير صالح',
        );
      },
    );
    expect(
      () => service.getInfo('https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
      throwsA(
        isA<YtdlpException>().having(
          (e) => e.message,
          'message',
          'الرابط غير صالح',
        ),
      ),
    );
  });

  test('getInfo يرفض المخططات غير http(s) قبل الوصول إلى الجسر', () async {
    for (final url in [
      'file:///etc/passwd',
      'javascript:alert(1)',
      'ftp://example.com/video.mp4',
      'not-a-url',
      '',
    ]) {
      expect(() => service.getInfo(url), throwsA(isA<YtdlpException>()));
    }
    // والجسر لم يُستدعَ إطلاقًا لهذه الروابط.
    expect(calls, isEmpty);
  });

  test('startDownload يرفض المخططات غير http(s)', () async {
    expect(
      () => service.startDownload(
        url: 'file:///data/data/com.tahmeel.downloader/files/secret.db',
        formatId: 'best',
        outputPath: '/tmp',
      ),
      throwsA(isA<YtdlpException>()),
    );
    expect(calls, isEmpty);
  });

  test('startDownload يمرّر الوسائط ويعيد معرّف عملية', () async {
    final processId = await service.startDownload(
      url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      formatId: '137+140',
      outputPath: '/storage/emulated/0/Download/Tahmeel',
    );
    expect(processId, startsWith('dl_'));
    final call = calls.single;
    expect(call.method, 'startDownload');
    final args = call.arguments as Map;
    expect(args['formatId'], '137+140');
    expect(args['processId'], processId);
  });

  test('cancelDownload و updateYtdlp يمرّران إلى القناة', () async {
    await service.cancelDownload('dl_123');
    expect(calls.single.method, 'cancelDownload');
    expect((calls.single.arguments as Map)['processId'], 'dl_123');

    calls.clear();
    expect(await service.updateYtdlp(), isTrue);
    expect(calls.single.method, 'updateYtdlp');
  });

  test('startDownload يمرّر audioFormat عند طلب استخراج MP3', () async {
    await service.startDownload(
      url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      formatId: '140',
      outputPath: '/storage/emulated/0/Download/Tahmeel',
      audioFormat: 'mp3',
    );
    final args = calls.single.arguments as Map;
    expect(args['audioFormat'], 'mp3');
  });

  test('startDownload بلا audioFormat لا يرسل المفتاح', () async {
    await service.startDownload(
      url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      formatId: '137+140',
      outputPath: '/storage/emulated/0/Download/Tahmeel',
    );
    final args = calls.single.arguments as Map;
    expect(args.containsKey('audioFormat'), isFalse);
  });

  test('startDownload مع resume:true يرسل علم الاستئناف', () async {
    await service.startDownload(
      url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      formatId: '137+140',
      outputPath: '/storage/emulated/0/Download/Tahmeel',
      resume: true,
    );
    final args = calls.single.arguments as Map;
    expect(args['resume'], isTrue);
  });

  test('startDownload بلا resume لا يرسل المفتاح', () async {
    await service.startDownload(
      url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      formatId: '137+140',
      outputPath: '/storage/emulated/0/Download/Tahmeel',
    );
    final args = calls.single.arguments as Map;
    expect(args.containsKey('resume'), isFalse);
  });

  test('pauseDownload و deletePartial يمرّران معرّف العملية', () async {
    await service.pauseDownload('dl_123');
    expect(calls.single.method, 'pauseDownload');
    expect((calls.single.arguments as Map)['processId'], 'dl_123');

    calls.clear();
    await service.deletePartial('dl_123');
    expect(calls.single.method, 'deletePartial');
    expect((calls.single.arguments as Map)['processId'], 'dl_123');
  });

  test('DownloadProgress.fromEvent يقرأ المسار النهائي للملف', () {
    final progress = DownloadProgress.fromEvent(<Object?, Object?>{
      'processId': 'dl_1',
      'progress': 100,
      'status': 'completed',
      'filePath': '/storage/emulated/0/Download/Tahmeel/فيديو.mp4',
    });
    expect(progress.isCompleted, isTrue);
    expect(
      progress.filePath,
      '/storage/emulated/0/Download/Tahmeel/فيديو.mp4',
    );
    final plain = DownloadProgress.fromEvent(<Object?, Object?>{
      'processId': 'dl_1',
      'progress': 45,
      'status': 'progress',
    });
    expect(plain.filePath, isNull);
  });

  test('DownloadProgress.fromEvent يقصّ النسبة الشاذة إلى 0..100', () {
    // NaN أو سالبة أو فوق 100 كانت ترمي لاحقًا في round() (مُثبت
    // باختبار استكشافي) — الآن تُقصّ هنا إلى نطاق آمن.
    final nan = DownloadProgress.fromEvent(<Object?, Object?>{
      'processId': 'dl_1',
      'progress': double.nan,
      'status': 'progress',
    });
    expect(nan.progress, 0);

    final over = DownloadProgress.fromEvent(<Object?, Object?>{
      'processId': 'dl_1',
      'progress': 250,
      'status': 'progress',
    });
    expect(over.progress, 100);

    final negative = DownloadProgress.fromEvent(<Object?, Object?>{
      'processId': 'dl_1',
      'progress': -30,
      'etaInSeconds': -5,
      'downloadedBytes': -100,
      'totalBytes': -1,
      'status': 'progress',
    });
    expect(negative.progress, 0);
    expect(negative.etaInSeconds, isNull);
    expect(negative.downloadedBytes, isNull);
    expect(negative.totalBytes, isNull);
  });
}
