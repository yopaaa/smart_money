import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:workmanager/workmanager.dart';
import 'database_helper.dart';
import 'google_drive_service.dart';
import 'monthly_recap_service.dart';

enum BackupSchedule {
  off('off', 'Mati (Manual)', Duration.zero),
  daily('daily', 'Harian', Duration(hours: 24)),
  weekly('weekly', 'Mingguan', Duration(days: 7)),
  monthly('monthly', 'Bulanan', Duration(days: 30));

  final String key;
  final String label;
  final Duration interval;

  const BackupSchedule(this.key, this.label, this.interval);

  static BackupSchedule fromKey(String? key) {
    for (final s in values) {
      if (s.key == key) return s;
    }
    return BackupSchedule.off;
  }
}

class BackupPackageResult {
  final Uint8List bytes;
  final int accountCount;
  final int transactionCount;
  final int receiptCount;
  final int recapCount;

  const BackupPackageResult({
    required this.bytes,
    required this.accountCount,
    required this.transactionCount,
    required this.receiptCount,
    this.recapCount = 0,
  });
}

class DriveSyncResult {
  final DriveBackupFile file;
  final int newReceiptsUploaded;
  final int totalReceiptsSynced;
  final int newRecapsUploaded;
  final int totalRecapsSynced;

  const DriveSyncResult({
    required this.file,
    required this.newReceiptsUploaded,
    required this.totalReceiptsSynced,
    this.newRecapsUploaded = 0,
    this.totalRecapsSynced = 0,
  });
}

class BackupProgress {
  final double progress;
  final String statusText;

  const BackupProgress({
    required this.progress,
    required this.statusText,
  });

  int get percent => (progress.clamp(0.0, 1.0) * 100).round();
}

class BackupSyncConfig {
  final BackupSchedule schedule;
  final bool wifiOnly;
  final bool includeReceipts;
  final DateTime? lastBackupAt;
  final int? lastBackupSizeBytes;
  final DateTime? lastDataChangeAt;

  const BackupSyncConfig({
    required this.schedule,
    required this.wifiOnly,
    required this.includeReceipts,
    this.lastBackupAt,
    this.lastBackupSizeBytes,
    this.lastDataChangeAt,
  });
}

@pragma('vm:entry-point')
void backupCallbackDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      await BackupSyncService.instance.performBackgroundSyncTask();
    } catch (e) {
      debugPrint('Background backup task error: $e');
    }
    return true;
  });
}

class BackupSyncService {
  BackupSyncService._();
  static final BackupSyncService instance = BackupSyncService._();

  static const String uniqueWorkName = 'smart_money_gdrive_auto_backup';
  static const String workTaskName = 'gdrive_auto_backup';

  static const String settingScheduleKey = '@backup_schedule';
  static const String settingWifiOnlyKey = '@backup_wifi_only';
  static const String settingIncludeReceiptsKey = '@backup_include_receipts';
  static const String settingLastBackupAtKey = '@gdrive_last_backup_at';
  static const String settingLastBackupSizeKey = '@gdrive_last_backup_size';
  static const String settingLastDataChangeKey = '@backup_last_data_change_at';

  bool _workmanagerInitialized = false;
  bool _isSyncInProgress = false;

  Future<void> initializeWorkmanager() async {
    if (_workmanagerInitialized) return;
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
    try {
      await Workmanager().initialize(backupCallbackDispatcher);
      _workmanagerInitialized = true;
    } catch (e) {
      debugPrint('BackupSyncService initializeWorkmanager error: $e');
    }
  }

  Future<BackupSyncConfig> loadConfig() async {
    try {
      final db = DatabaseHelper.instance;
      final scheduleRaw = await db.getSetting(settingScheduleKey);
      final wifiRaw = await db.getSetting(settingWifiOnlyKey);
      final receiptsRaw = await db.getSetting(settingIncludeReceiptsKey);
      final lastBackupRaw = await db.getSetting(settingLastBackupAtKey);
      final lastSizeRaw = await db.getSetting(settingLastBackupSizeKey);
      final lastChangeRaw = await db.getSetting(settingLastDataChangeKey);

      final lastBackupMs = int.tryParse(lastBackupRaw?.toString() ?? '');
      final lastChangeMs = int.tryParse(lastChangeRaw?.toString() ?? '');

      return BackupSyncConfig(
        schedule: BackupSchedule.fromKey(scheduleRaw?.toString()),
        wifiOnly: wifiRaw == null ? true : (wifiRaw == true || wifiRaw == 1),
        includeReceipts:
            receiptsRaw == null ? true : (receiptsRaw == true || receiptsRaw == 1),
        lastBackupAt: lastBackupMs != null
            ? DateTime.fromMillisecondsSinceEpoch(lastBackupMs)
            : null,
        lastBackupSizeBytes: int.tryParse(lastSizeRaw?.toString() ?? ''),
        lastDataChangeAt: lastChangeMs != null
            ? DateTime.fromMillisecondsSinceEpoch(lastChangeMs)
            : null,
      );
    } catch (e) {
      debugPrint('BackupSyncService loadConfig error: $e');
      return const BackupSyncConfig(
        schedule: BackupSchedule.off,
        wifiOnly: true,
        includeReceipts: true,
      );
    }
  }

  Future<void> saveSchedule(
    BackupSchedule schedule, {
    required bool wifiOnly,
  }) async {
    await DatabaseHelper.instance.saveSetting(settingScheduleKey, schedule.key);
    await DatabaseHelper.instance.saveSetting(settingWifiOnlyKey, wifiOnly);
    await applyScheduleToWorkmanager(schedule, wifiOnly: wifiOnly);
  }

  Future<void> saveWifiOnly(
    bool wifiOnly, {
    required BackupSchedule currentSchedule,
  }) async {
    await DatabaseHelper.instance.saveSetting(settingWifiOnlyKey, wifiOnly);
    await applyScheduleToWorkmanager(currentSchedule, wifiOnly: wifiOnly);
  }

  Future<void> saveIncludeReceipts(bool includeReceipts) async {
    await DatabaseHelper.instance
        .saveSetting(settingIncludeReceiptsKey, includeReceipts);
  }

  Future<void> markDataChanged() async {
    try {
      await DatabaseHelper.instance.saveSetting(
        settingLastDataChangeKey,
        DateTime.now().millisecondsSinceEpoch,
      );
    } catch (e) {
      debugPrint('BackupSyncService markDataChanged error: $e');
    }
  }

  Future<void> applyScheduleToWorkmanager(
    BackupSchedule schedule, {
    required bool wifiOnly,
  }) async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
    try {
      await initializeWorkmanager();
      if (schedule == BackupSchedule.off) {
        await Workmanager().cancelByUniqueName(uniqueWorkName);
        return;
      }

      await Workmanager().registerPeriodicTask(
        uniqueWorkName,
        workTaskName,
        frequency: schedule.interval,
        initialDelay: const Duration(minutes: 15),
        constraints: Constraints(
          networkType:
              wifiOnly ? NetworkType.unmetered : NetworkType.connected,
        ),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.replace,
      );
    } catch (e) {
      debugPrint('BackupSyncService applyScheduleToWorkmanager error: $e');
    }
  }

  /// Packs SQLite DB + metadata.json (plus optional embedded receipt photos and
  /// monthly PDF recaps for portable local .smbak sharing).
  Future<BackupPackageResult> createBackupPackage({
    bool includeReceipts = true,
    bool embedReceiptsInZip = true,
  }) async {
    final dbPath = await getDatabasesPath();
    final dbFile = File(p.join(dbPath, 'smart_money.db'));
    if (!await dbFile.exists()) {
      throw Exception('Database file belum tersedia.');
    }

    final db = await DatabaseHelper.instance.database;
    try {
      await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE);');
    } catch (_) {}

    final dbBytes = await dbFile.readAsBytes();
    final accounts = await DatabaseHelper.instance.getAccounts();
    final transactions = await DatabaseHelper.instance.getTransactions();

    final archive = Archive();
    archive.addFile(ArchiveFile('smart_money.db', dbBytes.length, dbBytes));

    int receiptCount = 0;
    final addedNames = <String>{};

    if (includeReceipts) {
      for (final tx in transactions) {
        final imgPath = tx.img?.trim() ?? '';
        if (imgPath.isEmpty) continue;
        final file = File(imgPath);
        if (!await file.exists()) continue;

        final fileName = p.basename(imgPath);
        if (addedNames.contains(fileName)) continue;

        if (embedReceiptsInZip) {
          final imgBytes = await file.readAsBytes();
          archive.addFile(
            ArchiveFile('receipts/$fileName', imgBytes.length, imgBytes),
          );
        }
        addedNames.add(fileName);
        receiptCount++;
      }
    }

    int recapCount = 0;
    List<File> recapFiles = const [];
    try {
      recapFiles = await MonthlyRecapService.instance.getLocalRecapFiles();
    } catch (_) {}

    for (final recapFile in recapFiles) {
      final fileName = p.basename(recapFile.path);
      if (fileName.isEmpty) continue;
      if (embedReceiptsInZip) {
        final pdfBytes = await recapFile.readAsBytes();
        archive.addFile(
          ArchiveFile('recaps/$fileName', pdfBytes.length, pdfBytes),
        );
      }
      recapCount++;
    }

    final metadataJson = utf8.encode(
      jsonEncode({
        'formatVersion': 2,
        'createdAt': DateTime.now().toIso8601String(),
        'accountCount': accounts.length,
        'transactionCount': transactions.length,
        'receiptCount': receiptCount,
        'recapCount': recapCount,
        'includeReceipts': includeReceipts,
        'incrementalReceipts': !embedReceiptsInZip,
      }),
    );
    archive.addFile(
      ArchiveFile('metadata.json', metadataJson.length, metadataJson),
    );

    final encoded = ZipEncoder().encode(archive);
    return BackupPackageResult(
      bytes: Uint8List.fromList(encoded),
      accountCount: accounts.length,
      transactionCount: transactions.length,
      receiptCount: receiptCount,
      recapCount: recapCount,
    );
  }

  /// Restores from either a v2 ZIP backup bundle (.smbak/.zip) or a legacy raw
  /// SQLite backup file (.smbak/.db/.sqlite).
  Future<void> restoreFromBackupBytes(Uint8List bytes) async {
    if (bytes.length < 4) {
      throw const FormatException('File backup rusak atau terlalu kecil.');
    }

    final isZip = bytes[0] == 0x50 && bytes[1] == 0x4B; // 'PK'
    final isSqlite = bytes.length >= 15 &&
        ascii.decode(bytes.sublist(0, 15), allowInvalid: true) ==
            'SQLite format 3';

    if (!isZip && !isSqlite) {
      throw const FormatException(
        'Format file backup tidak dikenali (harus .smbak, .zip, .db, atau .sqlite).',
      );
    }

    final dbPath = await getDatabasesPath();
    final targetDbPath = p.join(dbPath, 'smart_money.db');

    if (isSqlite) {
      await _replaceDatabaseFile(targetDbPath, bytes);
      await DatabaseHelper.instance.database;
      return;
    }

    // ZIP Archive v2 restore
    final archive = ZipDecoder().decodeBytes(bytes);
    ArchiveFile? dbEntry;
    final receiptEntries = <ArchiveFile>[];
    final recapEntries = <ArchiveFile>[];

    for (final file in archive) {
      if (!file.isFile) continue;
      if (file.name == 'smart_money.db' ||
          p.basename(file.name) == 'smart_money.db') {
        dbEntry = file;
      } else if (file.name.startsWith('receipts/')) {
        receiptEntries.add(file);
      } else if (file.name.startsWith('recaps/')) {
        recapEntries.add(file);
      }
    }

    if (dbEntry == null) {
      throw const FormatException(
        'Arsip backup tidak berisi file smart_money.db.',
      );
    }

    final dbContent = dbEntry.content as List<int>;
    await _replaceDatabaseFile(targetDbPath, Uint8List.fromList(dbContent));

    // Restore receipt photos into new device's ApplicationDocumentsDirectory
    if (receiptEntries.isNotEmpty) {
      final appDir = await getApplicationDocumentsDirectory();
      final restoredReceiptPaths = <String, String>{};

      for (final entry in receiptEntries) {
        final baseName = p.basename(entry.name);
        if (baseName.isEmpty) continue;
        final targetImgFile = File(p.join(appDir.path, baseName));
        await targetImgFile.writeAsBytes(
          entry.content as List<int>,
          flush: true,
        );
        restoredReceiptPaths[baseName] = targetImgFile.path;
      }

      // Remap transaction img paths in restored SQLite DB
      final db = await DatabaseHelper.instance.database;
      final txs = await DatabaseHelper.instance.getTransactions();
      final batch = db.batch();
      for (final tx in txs) {
        final oldImg = tx.img?.trim() ?? '';
        if (oldImg.isEmpty) continue;
        final baseName = p.basename(oldImg);
        final newPath = restoredReceiptPaths[baseName];
        if (newPath != null && newPath != oldImg) {
          batch.update(
            DatabaseHelper.transactionTableName,
            {'img': newPath},
            where: 'id = ?',
            whereArgs: [tx.id],
          );
        }
      }
      await batch.commit(noResult: true);
    } else {
      await DatabaseHelper.instance.database;
    }

    // Restore monthly recap PDFs and reconcile stored metadata paths
    if (recapEntries.isNotEmpty) {
      final recapsDir = await MonthlyRecapService.instance.getRecapsDirectory();
      for (final entry in recapEntries) {
        final baseName = p.basename(entry.name);
        if (baseName.isEmpty) continue;
        final targetPdf = File(p.join(recapsDir.path, baseName));
        await targetPdf.writeAsBytes(
          entry.content as List<int>,
          flush: true,
        );
      }
      await MonthlyRecapService.instance.listRecaps();
    }
  }

  Future<void> _replaceDatabaseFile(String targetDbPath, Uint8List bytes) async {
    await DatabaseHelper.instance.closeAndReset();

    final walFile = File('$targetDbPath-wal');
    if (await walFile.exists()) {
      try {
        await walFile.delete();
      } catch (_) {}
    }
    final shmFile = File('$targetDbPath-shm');
    if (await shmFile.exists()) {
      try {
        await shmFile.delete();
      } catch (_) {}
    }

    await File(targetDbPath).writeAsBytes(bytes, flush: true);
  }

  /// Computes which unique local receipt filenames are missing from Drive.
  List<String> findMissingReceiptNames({
    required Iterable<String> localReceiptPaths,
    required Map<String, String> remoteSyncedReceipts,
  }) {
    final missing = <String>[];
    final seen = <String>{};
    for (final path in localReceiptPaths) {
      final trimmed = path.trim();
      if (trimmed.isEmpty) continue;
      final baseName = p.basename(trimmed);
      if (baseName.isEmpty || seen.contains(baseName)) continue;
      seen.add(baseName);
      if (!remoteSyncedReceipts.containsKey(baseName)) {
        missing.add(baseName);
      }
    }
    return missing;
  }

  String _imageMimeType(String fileName) {
    final ext = p.extension(fileName).toLowerCase();
    switch (ext) {
      case '.png':
        return 'image/png';
      case '.webp':
        return 'image/webp';
      default:
        return 'image/jpeg';
    }
  }

  /// Shared incremental upload loop for both receipt images and monthly PDF recaps.
  Future<int> _uploadMissingFilesIncrementally({
    required Map<String, File> localFilesByName,
    required Map<String, String> remoteSyncedByName,
    required String kind,
    required String namePropertyKey,
    required String filePrefix,
    required String Function(String fileName) mimeTypeFor,
    required String itemLabel,
    required bool interactive,
    required double startProgress,
    required double endProgress,
    void Function(BackupProgress progress)? onProgress,
  }) async {
    final missingNames = findMissingReceiptNames(
      localReceiptPaths: localFilesByName.keys,
      remoteSyncedReceipts: remoteSyncedByName,
    );

    if (missingNames.isEmpty) return 0;

    final span = (endProgress - startProgress).clamp(0.01, 1.0);
    final totalMissing = missingNames.length;
    int uploadedCount = 0;

    for (int i = 0; i < totalMissing; i++) {
      final baseName = missingNames[i];
      final file = localFilesByName[baseName];
      if (file == null) continue;

      final sliceStart = startProgress + span * (i / totalMissing);
      final sliceEnd = startProgress + span * ((i + 1) / totalMissing);
      final label = 'Mengunggah $itemLabel ${i + 1}/$totalMissing...';

      onProgress?.call(BackupProgress(progress: sliceStart, statusText: label));
      final bytes = await file.readAsBytes();
      await GoogleDriveService.instance.uploadBackupBytes(
        bytes: bytes,
        fileName: '$filePrefix$baseName',
        mimeType: mimeTypeFor(baseName),
        pruneOldSnapshots: false,
        interactive: interactive,
        appProperties: {
          'kind': kind,
          namePropertyKey: baseName,
        },
        onSendProgress: (sent, total) {
          final ratio = total > 0 ? sent / total : 1.0;
          final current = sliceStart + (sliceEnd - sliceStart) * ratio;
          onProgress?.call(
            BackupProgress(progress: current, statusText: label),
          );
        },
      );
      uploadedCount++;
    }

    return uploadedCount;
  }

  /// Incrementally uploads only NEW receipt photos that do not exist in Drive yet.
  Future<({int newUploaded, int totalLocal})> syncReceiptsIncrementally({
    required bool interactive,
    void Function(BackupProgress progress)? onProgress,
    double startProgress = 0.05,
    double endProgress = 0.72,
  }) async {
    onProgress?.call(
      BackupProgress(
        progress: startProgress,
        statusText: 'Memeriksa daftar foto di Drive...',
      ),
    );

    final transactions = await DatabaseHelper.instance.getTransactions();
    final Map<String, File> localFilesByName = {};

    for (final tx in transactions) {
      final imgPath = tx.img?.trim() ?? '';
      if (imgPath.isEmpty) continue;
      final fileName = p.basename(imgPath);
      if (fileName.isEmpty || localFilesByName.containsKey(fileName)) continue;
      final file = File(imgPath);
      if (await file.exists()) {
        localFilesByName[fileName] = file;
      }
    }

    if (localFilesByName.isEmpty) {
      return (newUploaded: 0, totalLocal: 0);
    }

    final remoteReceipts = await GoogleDriveService.instance
        .listSyncedReceipts(interactive: interactive);
    final uploadedCount = await _uploadMissingFilesIncrementally(
      localFilesByName: localFilesByName,
      remoteSyncedByName: remoteReceipts,
      kind: 'receipt',
      namePropertyKey: 'receiptName',
      filePrefix: 'receipt_sync_',
      mimeTypeFor: _imageMimeType,
      itemLabel: 'foto',
      interactive: interactive,
      startProgress: startProgress,
      endProgress: endProgress,
      onProgress: onProgress,
    );

    return (newUploaded: uploadedCount, totalLocal: localFilesByName.length);
  }

  /// Incrementally uploads only NEW monthly PDF recaps that do not exist in Drive yet.
  Future<({int newUploaded, int totalLocal})> syncRecapsIncrementally({
    required bool interactive,
    void Function(BackupProgress progress)? onProgress,
    double startProgress = 0.73,
    double endProgress = 0.84,
  }) async {
    final recapFiles = await MonthlyRecapService.instance.getLocalRecapFiles();
    if (recapFiles.isEmpty) {
      return (newUploaded: 0, totalLocal: 0);
    }

    onProgress?.call(
      BackupProgress(
        progress: startProgress,
        statusText: 'Memeriksa daftar rekap PDF di Drive...',
      ),
    );

    final localFilesByName = {
      for (final f in recapFiles) p.basename(f.path): f,
    };
    final remoteRecaps = await GoogleDriveService.instance
        .listSyncedRecaps(interactive: interactive);

    final uploadedCount = await _uploadMissingFilesIncrementally(
      localFilesByName: localFilesByName,
      remoteSyncedByName: remoteRecaps,
      kind: 'recap',
      namePropertyKey: 'recapName',
      filePrefix: 'recap_sync_',
      mimeTypeFor: (_) => 'application/pdf',
      itemLabel: 'rekap PDF',
      interactive: interactive,
      startProgress: startProgress,
      endProgress: endProgress,
      onProgress: onProgress,
    );

    return (newUploaded: uploadedCount, totalLocal: localFilesByName.length);
  }

  /// Syncs only new receipt photos & monthly PDF recaps incrementally, then
  /// uploads a lightweight DB snapshot to Google Drive appDataFolder.
  Future<DriveSyncResult> backupToGoogleDrive({
    bool includeReceipts = true,
    bool interactive = true,
    void Function(BackupProgress progress)? onProgress,
  }) async {
    int newReceiptsUploaded = 0;
    int totalReceiptsSynced = 0;
    int newRecapsUploaded = 0;
    int totalRecapsSynced = 0;

    onProgress?.call(
      const BackupProgress(
        progress: 0.02,
        statusText: 'Menyiapkan data backup...',
      ),
    );

    if (includeReceipts) {
      final syncRes = await syncReceiptsIncrementally(
        interactive: interactive,
        onProgress: onProgress,
        startProgress: 0.05,
        endProgress: 0.72,
      );
      newReceiptsUploaded = syncRes.newUploaded;
      totalReceiptsSynced = syncRes.totalLocal;
    }

    final recapRes = await syncRecapsIncrementally(
      interactive: interactive,
      onProgress: onProgress,
      startProgress: includeReceipts ? 0.73 : 0.15,
      endProgress: 0.84,
    );
    newRecapsUploaded = recapRes.newUploaded;
    totalRecapsSynced = recapRes.totalLocal;

    final dbPhaseStart = (includeReceipts && newReceiptsUploaded > 0) ||
            newRecapsUploaded > 0
        ? 0.85
        : (includeReceipts ? 0.60 : 0.30);
    onProgress?.call(
      BackupProgress(
        progress: dbPhaseStart,
        statusText: 'Mengemas database...',
      ),
    );

    // Only package DB + metadata for Drive (photos & PDFs are synced separately!)
    final package = await createBackupPackage(
      includeReceipts: includeReceipts,
      embedReceiptsInZip: false,
    );
    final dateStr = DateFormat('yyyy-MM-dd_HH-mm-ss').format(DateTime.now());
    final fileName = 'smart_money_backup_$dateStr.smbak';

    const dbUploadEnd = 0.96;
    onProgress?.call(
      BackupProgress(
        progress: dbPhaseStart + 0.03,
        statusText: 'Mengunggah database ke Drive...',
      ),
    );

    final uploaded = await GoogleDriveService.instance.uploadBackupBytes(
      bytes: package.bytes,
      fileName: fileName,
      mimeType: 'application/zip',
      pruneOldSnapshots: true,
      interactive: interactive,
      appProperties: {
        'kind': 'db_snapshot',
        'accountCount': package.accountCount.toString(),
        'transactionCount': package.transactionCount.toString(),
        'receiptCount': package.receiptCount.toString(),
        'recapCount': package.recapCount.toString(),
        'newReceiptsUploaded': newReceiptsUploaded.toString(),
        'newRecapsUploaded': newRecapsUploaded.toString(),
      },
      onSendProgress: (sent, total) {
        final ratio = total > 0 ? sent / total : 1.0;
        final uploadStart = dbPhaseStart + 0.03;
        final current = uploadStart + (dbUploadEnd - uploadStart) * ratio;
        onProgress?.call(
          BackupProgress(
            progress: current,
            statusText: 'Mengunggah database ke Drive...',
          ),
        );
      },
    );

    onProgress?.call(
      const BackupProgress(
        progress: 0.98,
        statusText: 'Menyelesaikan sinkronisasi...',
      ),
    );

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await DatabaseHelper.instance.saveSetting(settingLastBackupAtKey, nowMs);
    await DatabaseHelper.instance
        .saveSetting(settingLastBackupSizeKey, package.bytes.length);

    onProgress?.call(
      const BackupProgress(
        progress: 1.0,
        statusText: 'Backup selesai!',
      ),
    );

    return DriveSyncResult(
      file: uploaded,
      newReceiptsUploaded: newReceiptsUploaded,
      totalReceiptsSynced: totalReceiptsSynced,
      newRecapsUploaded: newRecapsUploaded,
      totalRecapsSynced: totalRecapsSynced,
    );
  }

  /// Separates transactions missing a valid file at their stored `img` path
  /// into images already present in [appDirPath] (remap-only, no download)
  /// vs images genuinely missing locally that need to be downloaded from Drive.
  @visibleForTesting
  ({
    Map<String, ({String targetPath, List<String> txIds})> alreadyLocal,
    Map<String, ({String targetPath, List<String> txIds})> toDownload,
  }) partitionReceiptsForRestore({
    required Iterable<({String id, String? img})> transactions,
    required String appDirPath,
  }) {
    final alreadyLocal =
        <String, ({String targetPath, List<String> txIds})>{};
    final toDownload =
        <String, ({String targetPath, List<String> txIds})>{};

    for (final tx in transactions) {
      final img = tx.img?.trim() ?? '';
      if (img.isEmpty) continue;
      final currentFile = File(img);
      if (currentFile.existsSync() && currentFile.lengthSync() > 0) {
        continue;
      }

      final base = p.basename(img);
      if (base.isEmpty) continue;

      final targetPath = p.join(appDirPath, base);
      final targetFile = File(targetPath);
      if (targetFile.existsSync() && targetFile.lengthSync() > 0) {
        alreadyLocal
            .putIfAbsent(
              base,
              () => (targetPath: targetPath, txIds: <String>[]),
            )
            .txIds
            .add(tx.id);
      } else {
        toDownload
            .putIfAbsent(
              base,
              () => (targetPath: targetPath, txIds: <String>[]),
            )
            .txIds
            .add(tx.id);
      }
    }

    return (alreadyLocal: alreadyLocal, toDownload: toDownload);
  }

  /// Downloads a DB snapshot from Google Drive, restores SQLite, and downloads
  /// only missing receipt photos that do not already exist locally.
  Future<void> restoreFromGoogleDriveSnapshot(
    String fileId, {
    bool interactive = true,
    void Function(BackupProgress progress)? onProgress,
  }) async {
    onProgress?.call(
      const BackupProgress(
        progress: 0.02,
        statusText: 'Menyiapkan proses restore...',
      ),
    );

    const dbDownloadStart = 0.05;
    const dbDownloadEnd = 0.25;
    onProgress?.call(
      const BackupProgress(
        progress: dbDownloadStart,
        statusText: 'Mengunduh snapshot database...',
      ),
    );

    final bytes = await GoogleDriveService.instance.downloadBackup(
      fileId,
      interactive: interactive,
      onReceiveProgress: (received, total) {
        final ratio = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.5;
        final current =
            dbDownloadStart + (dbDownloadEnd - dbDownloadStart) * ratio;
        onProgress?.call(
          BackupProgress(
            progress: current,
            statusText: 'Mengunduh snapshot database...',
          ),
        );
      },
    );

    onProgress?.call(
      const BackupProgress(
        progress: 0.28,
        statusText: 'Memulihkan database lokal...',
      ),
    );
    await restoreFromBackupBytes(bytes);

    onProgress?.call(
      const BackupProgress(
        progress: 0.32,
        statusText: 'Memeriksa foto struk transaksi...',
      ),
    );

    final txs = await DatabaseHelper.instance.getTransactions();
    final appDir = await getApplicationDocumentsDirectory();
    final partitioned = partitionReceiptsForRestore(
      transactions: txs.map((tx) => (id: tx.id, img: tx.img)),
      appDirPath: appDir.path,
    );

    if (partitioned.alreadyLocal.isNotEmpty || partitioned.toDownload.isNotEmpty) {
      final db = await DatabaseHelper.instance.database;
      final batch = db.batch();
      bool hasPathUpdates = false;

      for (final entry in partitioned.alreadyLocal.values) {
        for (final txId in entry.txIds) {
          batch.update(
            DatabaseHelper.transactionTableName,
            {'img': entry.targetPath},
            where: 'id = ?',
            whereArgs: [txId],
          );
          hasPathUpdates = true;
        }
      }

      try {
        if (partitioned.toDownload.isNotEmpty) {
          final remoteReceipts = await GoogleDriveService.instance
              .listSyncedReceipts(interactive: interactive);

          const receiptsStart = 0.36;
          const receiptsEnd = 0.80;
          const receiptsSpan = receiptsEnd - receiptsStart;
          final entries = partitioned.toDownload.entries.toList();
          final totalReceipts = entries.length;

          for (int i = 0; i < totalReceipts; i++) {
            final entry = entries[i];
            final baseName = entry.key;
            final localTarget = File(entry.value.targetPath);

            final sliceStart =
                receiptsStart + receiptsSpan * (i / totalReceipts);
            final sliceEnd =
                receiptsStart + receiptsSpan * ((i + 1) / totalReceipts);
            final label = 'Mengunduh foto struk ${i + 1}/$totalReceipts...';

            onProgress?.call(
              BackupProgress(progress: sliceStart, statusText: label),
            );

            final remoteFileId = remoteReceipts[baseName];
            if (remoteFileId == null) continue;
            try {
              final imgBytes = await GoogleDriveService.instance.downloadBackup(
                remoteFileId,
                interactive: interactive,
                onReceiveProgress: (received, total) {
                  final ratio =
                      total > 0 ? (received / total).clamp(0.0, 1.0) : 0.5;
                  final current =
                      sliceStart + (sliceEnd - sliceStart) * ratio;
                  onProgress?.call(
                    BackupProgress(progress: current, statusText: label),
                  );
                },
              );
              if (imgBytes.isEmpty) continue;
              await localTarget.writeAsBytes(imgBytes, flush: true);
            } catch (e) {
              debugPrint('Failed downloading synced receipt $baseName: $e');
              continue;
            }

            for (final txId in entry.value.txIds) {
              batch.update(
                DatabaseHelper.transactionTableName,
                {'img': localTarget.path},
                where: 'id = ?',
                whereArgs: [txId],
              );
              hasPathUpdates = true;
            }
          }
        }
      } finally {
        if (hasPathUpdates) {
          onProgress?.call(
            const BackupProgress(
              progress: 0.81,
              statusText: 'Memperbarui referensi foto...',
            ),
          );
          await batch.commit(noResult: true);
        }
      }
    }

    await _restoreMissingRecapsFromDrive(
      interactive: interactive,
      onProgress: onProgress,
      startProgress: 0.82,
      endProgress: 0.94,
    );

    onProgress?.call(
      const BackupProgress(
        progress: 0.95,
        statusText: 'Menyelesaikan pemulihan...',
      ),
    );
  }

  /// Incrementally downloads any monthly PDF recaps from Google Drive that do
  /// not yet exist in local `monthly_recaps/` storage, then reconciles metadata.
  Future<void> _restoreMissingRecapsFromDrive({
    required bool interactive,
    void Function(BackupProgress progress)? onProgress,
    double startProgress = 0.82,
    double endProgress = 0.94,
  }) async {
    onProgress?.call(
      BackupProgress(
        progress: startProgress,
        statusText: 'Memeriksa file rekap keuangan di Drive...',
      ),
    );

    Map<String, String> remoteRecaps;
    try {
      remoteRecaps = await GoogleDriveService.instance
          .listSyncedRecaps(interactive: interactive);
    } catch (e) {
      debugPrint('Failed listing synced recaps from Drive: $e');
      await MonthlyRecapService.instance.listRecaps();
      return;
    }

    if (remoteRecaps.isEmpty) {
      await MonthlyRecapService.instance.listRecaps();
      return;
    }

    final recapsDir = await MonthlyRecapService.instance.getRecapsDirectory();
    final missingEntries = <MapEntry<String, String>>[];
    for (final entry in remoteRecaps.entries) {
      final localFile = File(p.join(recapsDir.path, entry.key));
      if (!await localFile.exists() || await localFile.length() == 0) {
        missingEntries.add(entry);
      }
    }

    if (missingEntries.isNotEmpty) {
      final span = (endProgress - startProgress).clamp(0.01, 1.0);
      final total = missingEntries.length;
      for (int i = 0; i < total; i++) {
        final entry = missingEntries[i];
        final fileName = entry.key;
        final fileId = entry.value;
        final localTarget = File(p.join(recapsDir.path, fileName));

        final sliceStart = startProgress + span * (i / total);
        final sliceEnd = startProgress + span * ((i + 1) / total);
        final label = 'Mengunduh rekap keuangan ${i + 1}/$total...';

        onProgress?.call(
          BackupProgress(progress: sliceStart, statusText: label),
        );

        try {
          final pdfBytes = await GoogleDriveService.instance.downloadBackup(
            fileId,
            interactive: interactive,
            onReceiveProgress: (received, totalBytes) {
              final ratio = totalBytes > 0
                  ? (received / totalBytes).clamp(0.0, 1.0)
                  : 0.5;
              final current = sliceStart + (sliceEnd - sliceStart) * ratio;
              onProgress?.call(
                BackupProgress(progress: current, statusText: label),
              );
            },
          );
          if (pdfBytes.isNotEmpty) {
            await localTarget.writeAsBytes(pdfBytes, flush: true);
          }
        } catch (e) {
          debugPrint('Failed downloading synced recap $fileName: $e');
        }
      }
    }

    await MonthlyRecapService.instance.listRecaps();
  }

  /// Returns true when a scheduled backup interval has elapsed since the last
  /// successful backup AND (if known) data changed after that backup.
  bool isBackupDue(BackupSyncConfig config, {DateTime? now}) {
    if (config.schedule == BackupSchedule.off) return false;
    final current = now ?? DateTime.now();
    final lastBackup = config.lastBackupAt;
    if (lastBackup == null) return true;

    final elapsed = current.difference(lastBackup);
    if (elapsed < config.schedule.interval) return false;

    final lastChange = config.lastDataChangeAt;
    if (lastChange != null && !lastChange.isAfter(lastBackup)) {
      // No local data changed since the last backup
      return false;
    }

    return true;
  }

  /// Runs silently in foreground on app launch/resume or after data mutations
  /// when a scheduled backup is due and user is connected to Google.
  Future<bool> syncIfDue({bool interactive = false}) async {
    if (_isSyncInProgress) return false;
    _isSyncInProgress = true;
    try {
      final profile = await GoogleDriveService.instance.getSavedProfile();
      if (profile == null) return false;

      final config = await loadConfig();
      if (!isBackupDue(config)) return false;

      await backupToGoogleDrive(
        includeReceipts: config.includeReceipts,
        interactive: interactive,
      );
      return true;
    } catch (e) {
      debugPrint('BackupSyncService syncIfDue skipped/failed: $e');
      return false;
    } finally {
      _isSyncInProgress = false;
    }
  }

  /// Executed by Android WorkManager in a background isolate.
  Future<void> performBackgroundSyncTask() async {
    await MonthlyRecapService.instance.autoGenerateDueRecapsIfEnabled();

    final profile = await GoogleDriveService.instance.trySilentSignIn();
    if (profile == null) return;

    final config = await loadConfig();
    if (!isBackupDue(config)) return;

    await backupToGoogleDrive(
      includeReceipts: config.includeReceipts,
      interactive: false,
    );
  }
}
