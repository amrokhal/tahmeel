import 'dart:io';

import 'package:downloader/models/download_item.dart';
import 'package:downloader/db/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_helpers.dart';

void main() {
  test('إدخال واسترجاع تحميل', () async {
    final db = await openTestDatabase();
    await db.insertDownload(sampleDownloadItem());
    final found = await db.getDownload('dl_1');
    expect(found, isNotNull);
    expect(found!.title, 'فيديو تجريبي');
    expect(found.mediaType, MediaType.video);
    expect(found.progress, 45);
    await db.close();
  });

  test('تحديث الحالة والحصول على المكتملة الأخيرة', () async {
    final db = await openTestDatabase();
    await db.insertDownload(sampleDownloadItem(id: 'dl_1'));
    await db.insertDownload(
      sampleDownloadItem(id: 'dl_2').copyWith(status: DownloadStatus.completed),
    );
    await db.updateDownload(
      sampleDownloadItem(id: 'dl_1').copyWith(status: DownloadStatus.completed),
    );
    expect(
      (await db.getDownload('dl_1'))?.status,
      DownloadStatus.completed,
    );
    final recent = await db.getRecentCompleted(limit: 10);
    expect(recent.map((e) => e.id), containsAll(['dl_1', 'dl_2']));
    await db.close();
  });

  test('حذف ومسح السجل', () async {
    final db = await openTestDatabase();
    await db.insertDownload(sampleDownloadItem(id: 'dl_1'));
    await db.deleteDownload('dl_1');
    expect(await db.getDownload('dl_1'), isNull);
    await db.insertDownload(sampleDownloadItem(id: 'dl_2'));
    await db.clearDownloads();
    expect(await db.getAllDownloads(), isEmpty);
    await db.close();
  });

  test('إعدادات مفتاح/قيمة', () async {
    final db = await openTestDatabase();
    expect(await db.getSetting('default_quality'), isNull);
    await db.setSetting('default_quality', '720');
    expect(await db.getSetting('default_quality'), '720');
    await db.setSetting('default_quality', '1080');
    expect(await db.getSetting('default_quality'), '1080');
    await db.close();
  });

  test('حفظ واسترجاع مدة الوسائط', () async {
    final db = await openTestDatabase();
    await db.insertDownload(
      sampleDownloadItem(id: 'dl_dur').copyWith(
        status: DownloadStatus.completed,
        durationSeconds: 212.5,
      ),
    );
    final found = await db.getDownload('dl_dur');
    expect(found?.durationSeconds, 212.5);
    await db.close();
  });

  test('الترقية من الإصدار 2 إلى 3 تضيف عمود المدة وتحفظ البيانات', () async {
    sqfliteFfiInit();
    final path =
        '${Directory.systemTemp.path}/tahmeel_mig3_${DateTime.now().millisecondsSinceEpoch}.db';
    try {
      // قاعدة بمخطط الإصدار 2 (قبل عمود duration_seconds).
      final v2 = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE downloads(
                id TEXT PRIMARY KEY,
                url TEXT NOT NULL,
                title TEXT NOT NULL,
                platform TEXT NOT NULL DEFAULT '',
                media_type TEXT NOT NULL,
                format_id TEXT NOT NULL DEFAULT '',
                audio_format TEXT,
                quality_label TEXT NOT NULL DEFAULT '',
                output_path TEXT NOT NULL DEFAULT '',
                file_path TEXT,
                thumbnail TEXT,
                progress REAL NOT NULL DEFAULT 0,
                downloaded_bytes INTEGER,
                total_bytes INTEGER,
                status TEXT NOT NULL,
                error TEXT,
                file_size INTEGER,
                created_at INTEGER NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE settings(
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
              )
            ''');
          },
        ),
      );
      await v2.insert('downloads', <String, Object?>{
        'id': 'dl_mig3',
        'url': 'https://example.com/v',
        'title': 'قديم',
        'platform': 'YouTube',
        'media_type': 'video',
        'format_id': 'best',
        'quality_label': 'الأفضل',
        'output_path': '/tmp',
        'progress': 100,
        'status': 'completed',
        'created_at': 0,
      });
      await v2.close();

      // الفتح بمخطط الإصدار 3 يشغّل onUpgrade.
      final db = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      final found = await db.getDownload('dl_mig3');
      expect(found, isNotNull);
      expect(found!.title, 'قديم');
      expect(found.durationSeconds, isNull);
      await db.updateDownload(found.copyWith(durationSeconds: 95));
      final updated = await db.getDownload('dl_mig3');
      expect(updated?.durationSeconds, 95);
      await db.close();
    } finally {
      await File(path).delete().catchError((_) => File(path));
    }
  });

  test('حفظ واسترجاع المسار النهائي وصيغة الصوت', () async {
    final db = await openTestDatabase();
    await db.insertDownload(
      sampleDownloadItem(id: 'dl_9').copyWith(
        status: DownloadStatus.completed,
        filePath: '/storage/emulated/0/Download/Tahmeel/فيديو.mp4',
        audioFormat: 'mp3',
      ),
    );
    final found = await db.getDownload('dl_9');
    expect(
      found?.filePath,
      '/storage/emulated/0/Download/Tahmeel/فيديو.mp4',
    );
    expect(found?.audioFormat, 'mp3');
    expect(
      found?.resolvedFilePath,
      '/storage/emulated/0/Download/Tahmeel/فيديو.mp4',
    );
    await db.close();
  });

  test('الترقية من الإصدار 1 إلى 2 تضيف العمودين وتحفظ البيانات', () async {
    sqfliteFfiInit();
    final path =
        '${Directory.systemTemp.path}/tahmeel_mig_${DateTime.now().millisecondsSinceEpoch}.db';
    try {
      // قاعدة قديمة بمخطط الإصدار 1 (قبل عمودي file_path وaudio_format).
      final v1 = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE downloads(
                id TEXT PRIMARY KEY,
                url TEXT NOT NULL,
                title TEXT NOT NULL,
                platform TEXT NOT NULL DEFAULT '',
                media_type TEXT NOT NULL,
                format_id TEXT NOT NULL DEFAULT '',
                quality_label TEXT NOT NULL DEFAULT '',
                output_path TEXT NOT NULL DEFAULT '',
                thumbnail TEXT,
                progress REAL NOT NULL DEFAULT 0,
                downloaded_bytes INTEGER,
                total_bytes INTEGER,
                status TEXT NOT NULL,
                error TEXT,
                file_size INTEGER,
                created_at INTEGER NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE settings(
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
              )
            ''');
          },
        ),
      );
      await v1.insert('downloads', <String, Object?>{
        'id': 'dl_mig',
        'url': 'https://example.com/v',
        'title': 'قديم',
        'platform': 'YouTube',
        'media_type': 'video',
        'format_id': 'best',
        'quality_label': 'الأفضل',
        'output_path': '/tmp',
        'progress': 100,
        'status': 'completed',
        'created_at': 0,
      });
      await v1.close();

      // الفتح بمخطط الإصدار 2 يشغّل onUpgrade.
      final db = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      final found = await db.getDownload('dl_mig');
      expect(found, isNotNull);
      expect(found!.title, 'قديم');
      expect(found.filePath, isNull);
      expect(found.audioFormat, isNull);
      // والعمودان الجديدان قابلان للكتابة والقراءة.
      await db.updateDownload(
        found.copyWith(
          filePath: '/tmp/قديم.mp4',
          audioFormat: 'mp3',
        ),
      );
      final updated = await db.getDownload('dl_mig');
      expect(updated?.filePath, '/tmp/قديم.mp4');
      expect(updated?.audioFormat, 'mp3');
      await db.close();
    } finally {
      await File(path).delete().catchError((_) => File(path));
    }
  });
}
