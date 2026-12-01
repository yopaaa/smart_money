import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:smart_money/models/currency_model.dart';
import 'package:smart_money/providers/backup_provider.dart';
import 'package:smart_money/providers/theme_provider.dart';
import 'package:smart_money/providers/transaction_provider.dart';
import 'package:smart_money/screens/settings/account_info_screen.dart';
import 'package:smart_money/screens/settings/backup_restore_screen.dart';
import 'package:smart_money/screens/settings/settings_screen.dart';
import 'package:smart_money/screens/welcome/welcome_screen.dart';
import 'package:smart_money/services/backup_sync_service.dart';
import 'package:smart_money/services/google_drive_service.dart';
import 'package:smart_money/widgets/google_profile_avatar.dart';

class MockBackupProvider extends ChangeNotifier implements BackupProvider {
  GoogleAccountProfile? _account;
  String? _serverClientId;
  BackupSchedule _schedule;
  bool _wifiOnly;
  bool _includeReceipts;
  final DateTime? _lastBackupAt;
  final int? _lastBackupSizeBytes;
  final List<DriveBackupFile> _driveBackups;
  final bool _isBackingUp;
  final double _backupProgress;
  final String _backupStatusMessage;
  bool _isRestoring;
  double _restoreProgress;
  String _restoreStatusMessage;
  final Future<void> Function(String fileId, MockBackupProvider self)?
      _onRestoreFromDrive;

  MockBackupProvider({
    GoogleAccountProfile? account,
    String? serverClientId,
    BackupSchedule schedule = BackupSchedule.off,
    bool wifiOnly = true,
    bool includeReceipts = true,
    DateTime? lastBackupAt,
    int? lastBackupSizeBytes,
    List<DriveBackupFile> driveBackups = const [],
    bool isBackingUp = false,
    double backupProgress = 0.0,
    String backupStatusMessage = '',
    bool isRestoring = false,
    double restoreProgress = 0.0,
    String restoreStatusMessage = '',
    Future<void> Function(String fileId, MockBackupProvider self)?
        onRestoreFromDrive,
  })  : _account = account,
        _serverClientId = serverClientId,
        _schedule = schedule,
        _wifiOnly = wifiOnly,
        _includeReceipts = includeReceipts,
        _lastBackupAt = lastBackupAt,
        _lastBackupSizeBytes = lastBackupSizeBytes,
        _driveBackups = driveBackups,
        _isBackingUp = isBackingUp,
        _backupProgress = backupProgress,
        _backupStatusMessage = backupStatusMessage,
        _isRestoring = isRestoring,
        _restoreProgress = restoreProgress,
        _restoreStatusMessage = restoreStatusMessage,
        _onRestoreFromDrive = onRestoreFromDrive;

  @override
  GoogleAccountProfile? get account => _account;

  @override
  bool get isSignedIn => _account != null;

  @override
  String? get serverClientId => _serverClientId;

  @override
  BackupSchedule get schedule => _schedule;

  @override
  bool get wifiOnly => _wifiOnly;

  @override
  bool get includeReceipts => _includeReceipts;

  @override
  DateTime? get lastBackupAt => _lastBackupAt;

  @override
  int? get lastBackupSizeBytes => _lastBackupSizeBytes;

  @override
  List<DriveBackupFile> get driveBackups => _driveBackups;

  @override
  bool get isInitialized => true;

  @override
  bool get isSigningIn => false;

  @override
  bool get isBackingUp => _isBackingUp;

  @override
  double get backupProgress => _backupProgress;

  @override
  String get backupStatusMessage => _backupStatusMessage;

  @override
  bool get isRestoring => _isRestoring;

  @override
  double get restoreProgress => _restoreProgress;

  @override
  String get restoreStatusMessage => _restoreStatusMessage;

  void emitRestoreProgress(double progress, String statusMessage) {
    _isRestoring = true;
    _restoreProgress = progress;
    _restoreStatusMessage = statusMessage;
    notifyListeners();
  }

  @override
  bool get isLoadingDriveList => false;

  @override
  Future<void> refreshDriveBackups({bool interactive = true}) async {}

  @override
  Future<void> restoreFromDrive(
    String fileId,
    TransactionProvider txProvider,
  ) async {
    _isRestoring = true;
    notifyListeners();
    try {
      if (_onRestoreFromDrive != null) {
        await _onRestoreFromDrive(fileId, this);
      }
    } finally {
      _isRestoring = false;
      _restoreProgress = 0.0;
      _restoreStatusMessage = '';
      notifyListeners();
    }
  }

  @override
  Future<void> setSchedule(BackupSchedule newSchedule) async {
    _schedule = newSchedule;
    notifyListeners();
  }

  @override
  Future<void> setWifiOnly(bool value) async {
    _wifiOnly = value;
    notifyListeners();
  }

  @override
  Future<void> setIncludeReceipts(bool value) async {
    _includeReceipts = value;
    notifyListeners();
  }

  @override
  Future<void> saveServerClientId(String clientId) async {
    _serverClientId = clientId;
    notifyListeners();
  }

  @override
  Future<void> signOut() async {
    _account = null;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class MockSimpleTxProvider extends ChangeNotifier
    implements TransactionProvider {
  @override
  CurrencyModel get currency => CurrencyModel.defaultCurrency;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('BackupSyncService Schedule & Validation Unit Tests', () {
    test('isBackupDue handles off, elapsed intervals, and dirty check accurately',
        () {
      final now = DateTime(2026, 11, 26, 14, 0);

      // Off schedule -> never due
      expect(
        BackupSyncService.instance.isBackupDue(
          const BackupSyncConfig(
            schedule: BackupSchedule.off,
            wifiOnly: true,
            includeReceipts: true,
          ),
          now: now,
        ),
        isFalse,
      );

      // Daily schedule with no previous backup -> due immediately
      expect(
        BackupSyncService.instance.isBackupDue(
          const BackupSyncConfig(
            schedule: BackupSchedule.daily,
            wifiOnly: true,
            includeReceipts: true,
          ),
          now: now,
        ),
        isTrue,
      );

      // Daily schedule backed up 10 hours ago -> not due yet
      expect(
        BackupSyncService.instance.isBackupDue(
          BackupSyncConfig(
            schedule: BackupSchedule.daily,
            wifiOnly: true,
            includeReceipts: true,
            lastBackupAt: now.subtract(const Duration(hours: 10)),
            lastDataChangeAt: now.subtract(const Duration(hours: 1)),
          ),
          now: now,
        ),
        isFalse,
      );

      // Daily schedule backed up 25 hours ago WITH newer data change -> due
      expect(
        BackupSyncService.instance.isBackupDue(
          BackupSyncConfig(
            schedule: BackupSchedule.daily,
            wifiOnly: true,
            includeReceipts: true,
            lastBackupAt: now.subtract(const Duration(hours: 25)),
            lastDataChangeAt: now.subtract(const Duration(hours: 2)),
          ),
          now: now,
        ),
        isTrue,
      );

      // Daily schedule backed up 25 hours ago WITHOUT any changes since -> skip
      expect(
        BackupSyncService.instance.isBackupDue(
          BackupSyncConfig(
            schedule: BackupSchedule.daily,
            wifiOnly: true,
            includeReceipts: true,
            lastBackupAt: now.subtract(const Duration(hours: 25)),
            lastDataChangeAt: now.subtract(const Duration(hours: 30)),
          ),
          now: now,
        ),
        isFalse,
      );
    });

    test('restoreFromBackupBytes rejects unrecognized invalid bytes', () async {
      await expectLater(
        BackupSyncService.instance
            .restoreFromBackupBytes(Uint8List.fromList([1, 2, 3, 4, 5, 6])),
        throwsFormatException,
      );
    });

    test(
        'findMissingReceiptNames only selects new photos not yet synced on Drive',
        () {
      final missing = BackupSyncService.instance.findMissingReceiptNames(
        localReceiptPaths: [
          '/data/user/0/app/receipt_1001.jpg',
          '/data/user/0/app/receipt_1002.jpg',
          '/data/user/0/app/receipt_1003.png',
          '/data/user/0/app/receipt_1003.png', // duplicate reference
          '',
        ],
        remoteSyncedReceipts: {
          'receipt_1001.jpg': 'drive_id_1',
          'receipt_1002.jpg': 'drive_id_2',
        },
      );

      expect(missing, ['receipt_1003.png']);
    });

    test(
        'partitionReceiptsForRestore skips valid local files and already-downloaded appDir files',
        () async {
      final tempDir =
          await Directory.systemTemp.createTemp('smart_money_restore_part_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final appDir = Directory(p.join(tempDir.path, 'app_docs'))..createSync();
      final otherDir = Directory(p.join(tempDir.path, 'other'))..createSync();

      // 1. Valid file directly at stored tx.img path -> completely skipped
      final exactFile = File(p.join(otherDir.path, 'exact.jpg'))
        ..writeAsBytesSync([1, 2, 3]);
      // 2. Old path in tx.img, but already downloaded in appDir -> remap only (no download)
      final cachedInAppDir = File(p.join(appDir.path, 'cached.jpg'))
        ..writeAsBytesSync([4, 5, 6]);
      // 3. Old path in tx.img, 0-byte empty file in appDir -> must re-download
      File(p.join(appDir.path, 'empty.jpg')).writeAsBytesSync([]);

      final res = BackupSyncService.instance.partitionReceiptsForRestore(
        transactions: [
          (id: 'tx1', img: exactFile.path),
          (id: 'tx2', img: '/old/device/path/cached.jpg'),
          (id: 'tx3', img: '/old/device/path/empty.jpg'),
          (id: 'tx4', img: '/old/device/path/missing.jpg'),
          (id: 'tx5', img: '/old/device/path/missing.jpg'),
        ],
        appDirPath: appDir.path,
      );

      expect(res.alreadyLocal.keys, ['cached.jpg']);
      expect(res.alreadyLocal['cached.jpg']?.targetPath, cachedInAppDir.path);
      expect(res.alreadyLocal['cached.jpg']?.txIds, ['tx2']);

      expect(res.toDownload.keys.toSet(), {'empty.jpg', 'missing.jpg'});
      expect(res.toDownload['missing.jpg']?.txIds, ['tx4', 'tx5']);
    });

    test('DriveBackupFile parses snapshot kind and newReceiptsUploaded', () {
      final file = DriveBackupFile.fromJson({
        'id': 'f_1',
        'name': 'smart_money_backup_2026.smbak',
        'size': '45000',
        'createdTime': '2026-11-26T12:00:00Z',
        'modifiedTime': '2026-11-26T12:00:00Z',
        'appProperties': {
          'kind': 'db_snapshot',
          'accountCount': '4',
          'transactionCount': '30',
          'receiptCount': '12',
          'newReceiptsUploaded': '2',
        },
      });

      expect(file.kind, 'db_snapshot');
      expect(file.accountCount, 4);
      expect(file.transactionCount, 30);
      expect(file.receiptCount, 12);
      expect(file.newReceiptsUploaded, 2);
    });
  });

  group('SettingsScreen Profile Banner & AccountInfoScreen UI Tests', () {
    const sampleProfile = GoogleAccountProfile(
      id: 'uid_1',
      email: 'yopa.dev@gmail.com',
      displayName: 'Yopa Pratama',
      photoUrl: null,
    );

    testWidgets(
        'SettingsScreen shows top Profile Banner with name and email when signed in',
        (tester) async {
      final mockBackup = MockBackupProvider(
        account: sampleProfile,
        schedule: BackupSchedule.daily,
      );
      final mockTx = MockSimpleTxProvider();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider<TransactionProvider>.value(value: mockTx),
            ChangeNotifierProvider<BackupProvider>.value(value: mockBackup),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );

      await tester.pumpAndSettle();

      // Top profile banner shows display name & email & schedule
      expect(find.text('Yopa Pratama'), findsOneWidget);
      expect(find.text('yopa.dev@gmail.com'), findsWidgets);
      expect(find.text('Auto-Backup: Harian'), findsOneWidget);

      // Tapping Account Information opens AccountInfoScreen
      await tester.tap(find.text('Account Information'));
      await tester.pumpAndSettle();

      expect(find.byType(AccountInfoScreen), findsOneWidget);
      expect(find.text('Google Drive Terhubung'), findsOneWidget);
      expect(find.text('Keluar dari Akun Google'), findsOneWidget);
    });

    testWidgets(
        'AccountInfoScreen displays sign-in onboarding when signed out',
        (tester) async {
      final mockBackup = MockBackupProvider(account: null);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider<BackupProvider>.value(value: mockBackup),
          ],
          child: const MaterialApp(home: AccountInfoScreen()),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Hubungkan Akun Google Anda'), findsOneWidget);
      expect(find.text('Masuk dengan Google'), findsOneWidget);
      expect(find.text('Web Client ID (OAuth)'), findsNothing);
    });

    testWidgets(
        'BackupRestoreScreen displays Google Drive section, schedule & local backup',
        (tester) async {
      final mockBackup = MockBackupProvider(
        account: sampleProfile,
        schedule: BackupSchedule.weekly,
        wifiOnly: true,
        includeReceipts: true,
        lastBackupAt: DateTime(2026, 11, 25, 10, 0),
        lastBackupSizeBytes: 512000,
      );
      final mockTx = MockSimpleTxProvider();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider<TransactionProvider>.value(value: mockTx),
            ChangeNotifierProvider<BackupProvider>.value(value: mockBackup),
          ],
          child: const MaterialApp(home: BackupRestoreScreen()),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Google Drive Backup'), findsOneWidget);
      expect(find.text('Backup ke Google Drive'), findsOneWidget);
      expect(find.text('Restore Drive'), findsNothing);
      expect(find.text('Jadwal Backup Otomatis'), findsOneWidget);
      expect(find.text('Hanya Backup Saat Wi-Fi'), findsOneWidget);
      expect(find.text('Sertakan Foto Struk Transaksi'), findsOneWidget);
      expect(find.text('Backup Lokal (.smbak)'), findsOneWidget);
      expect(find.text('Restore dari File Lokal'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'WelcomeScreen requires Google Sign-In above GET STARTED before showing Drive restore',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // 1. Signed-out state: shows "Masuk dengan Google" above GET STARTED,
      // and RESTORE DATA only shows local file restore (not Google Drive).
      final signedOutBackup = MockBackupProvider(account: null);
      final mockTx = MockSimpleTxProvider();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider<TransactionProvider>.value(value: mockTx),
            ChangeNotifierProvider<BackupProvider>.value(
              value: signedOutBackup,
            ),
          ],
          child: const MaterialApp(home: WelcomeScreen()),
        ),
      );

      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Masuk dengan Google'), findsOneWidget);
      expect(find.text('GET STARTED'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Masuk dengan Google')).dy,
        lessThan(tester.getTopLeft(find.text('GET STARTED')).dy),
      );

      await tester.tap(find.text('RESTORE DATA'));
      await tester.pumpAndSettle();

      expect(find.text('Restore dari File Lokal'), findsWidgets);
      expect(find.text('Restore dari Google Drive'), findsNothing);
      Navigator.pop(tester.element(find.text('Restore dari File Lokal').last));
      await tester.pumpAndSettle();

      // 2. Signed-in state: shows Google banner + Restore Drive above GET STARTED
      // and RESTORE DATA includes Restore dari Google Drive.
      final signedInBackup = MockBackupProvider(account: sampleProfile);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider<TransactionProvider>.value(value: mockTx),
            ChangeNotifierProvider<BackupProvider>.value(value: signedInBackup),
          ],
          child: const MaterialApp(home: WelcomeScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Yopa Pratama'), findsOneWidget);
      expect(find.text('Restore Drive'), findsOneWidget);

      await tester.tap(find.text('RESTORE DATA'));
      await tester.pumpAndSettle();

      expect(find.text('Pilih Sumber Restore'), findsOneWidget);
      expect(find.text('Restore dari Google Drive'), findsOneWidget);
      expect(find.text('Restore dari File Lokal'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'BackupRestoreScreen renders live upload progress bar & percentage while backing up',
        (tester) async {
      final mockBackup = MockBackupProvider(
        account: sampleProfile,
        isBackingUp: true,
        backupProgress: 0.42,
        backupStatusMessage: 'Mengunggah foto 5/12...',
      );
      final mockTx = MockSimpleTxProvider();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider<TransactionProvider>.value(value: mockTx),
            ChangeNotifierProvider<BackupProvider>.value(value: mockBackup),
          ],
          child: const MaterialApp(home: BackupRestoreScreen()),
        ),
      );

      await tester.pump();

      expect(find.text('Mengunggah... 42%'), findsOneWidget);
      expect(find.text('Mengunggah foto 5/12...'), findsOneWidget);
      expect(find.text('42%'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'BackupRestoreScreen 3-dot menu has Restore dari Google Drive and shows progress dialog while restoring',
        (tester) async {
      final restoreCompleter = Completer<void>();
      String? restoredFileId;

      final sampleBackups = [
        DriveBackupFile(
          id: 'backup_latest',
          name: 'smart_money_backup_2026-11-29.smbak',
          sizeBytes: 245760,
          createdTime: DateTime(2026, 11, 29, 19, 30),
          modifiedTime: DateTime(2026, 11, 29, 19, 30),
          transactionCount: 45,
          receiptCount: 10,
        ),
        DriveBackupFile(
          id: 'backup_older',
          name: 'smart_money_backup_2026-11-28.smbak',
          sizeBytes: 220000,
          createdTime: DateTime(2026, 11, 28, 10, 0),
          modifiedTime: DateTime(2026, 11, 28, 10, 0),
          transactionCount: 40,
          receiptCount: 8,
        ),
      ];

      final mockBackup = MockBackupProvider(
        account: sampleProfile,
        driveBackups: sampleBackups,
        onRestoreFromDrive: (fileId, self) async {
          restoredFileId = fileId;
          self.emitRestoreProgress(0.54, 'Mengunduh foto struk 2/5...');
          await restoreCompleter.future;
        },
      );
      final mockTx = MockSimpleTxProvider();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider<TransactionProvider>.value(value: mockTx),
            ChangeNotifierProvider<BackupProvider>.value(value: mockBackup),
          ],
          child: const MaterialApp(home: BackupRestoreScreen()),
        ),
      );

      await tester.pumpAndSettle();

      // Open 3-dot menu in AppBar
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();

      expect(find.text('Restore dari Google Drive'), findsOneWidget);
      await tester.tap(find.text('Restore dari Google Drive'));
      await tester.pumpAndSettle();

      // Backup list sheet opens with latest backup tagged 'Terbaru'
      expect(find.text('Riwayat Backup di Google Drive'), findsOneWidget);
      expect(find.text('Terbaru'), findsOneWidget);
      expect(find.text('Restore'), findsNWidgets(2));

      // Tap Restore on the newest (first) backup
      await tester.tap(find.text('Restore').first);
      await tester.pumpAndSettle();

      // Confirm restore dialog
      expect(find.text('Restore dari Google Drive?'), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Restore'));
      await tester.pump();
      await tester.pump();

      // Restore progress dialog is visible with live percentage & status text
      expect(find.text('Memulihkan dari Drive'), findsOneWidget);
      expect(find.text('Mengunduh foto struk 2/5...'), findsOneWidget);
      expect(find.text('54%'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(restoredFileId, 'backup_latest');

      // Complete restore -> progress dialog closes and success SnackBar appears
      restoreCompleter.complete();
      await tester.pumpAndSettle();

      expect(find.text('Memulihkan dari Drive'), findsNothing);
      expect(find.text('Data berhasil dipulihkan dari Google Drive!'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test(
        'GoogleAccountProfile persists localPhotoPath and caches avatar locally once without re-fetching',
        () async {
      final tempDir =
          await Directory.systemTemp.createTemp('smart_money_avatar_cache_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final targetAvatar = File(p.join(tempDir.path, 'avatar.jpg'));
      final initialProfile = GoogleAccountProfile(
        id: 'uid_cache',
        email: 'cached@gmail.com',
        displayName: 'Cached User',
        photoUrl: 'https://example.com/avatar.jpg',
      );

      int fetchCalls = 0;
      final cachedProfile =
          await GoogleDriveService.instance.cacheProfileAvatarIfNeeded(
        initialProfile,
        targetPathOverride: targetAvatar.path,
        fetcherOverride: (_) async {
          fetchCalls++;
          return Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
        },
      );

      expect(fetchCalls, 1);
      expect(cachedProfile, isNotNull);
      expect(cachedProfile!.localPhotoPath, targetAvatar.path);
      expect(cachedProfile.hasLocalPhoto, isTrue);

      // Calling again on the cached profile must NOT fetch over the network again
      final secondCall =
          await GoogleDriveService.instance.cacheProfileAvatarIfNeeded(
        cachedProfile,
        targetPathOverride: targetAvatar.path,
        fetcherOverride: (_) async {
          fetchCalls++;
          return Uint8List.fromList([1, 2, 3]);
        },
      );
      expect(secondCall, isNull);
      expect(fetchCalls, 1);

      // Serialization preserves localPhotoPath and cachedAtMs
      final restored = GoogleAccountProfile.fromMap(cachedProfile.toMap());
      expect(restored.localPhotoPath, targetAvatar.path);
      expect(restored.cachedAtMs, isNotNull);
    });

    testWidgets(
        'GoogleProfileAvatar prefers cached local FileImage over NetworkImage',
        (tester) async {
      final tempDir =
          Directory.systemTemp.createTempSync('smart_money_avatar_widget_');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      // 1x1 transparent PNG bytes
      final avatarFile = File(p.join(tempDir.path, 'avatar.png'))
        ..writeAsBytesSync(const [
          0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00,
          0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00,
          0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89,
          0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63,
          0x00, 0x01, 0x00, 0x00, 0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4,
          0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60,
          0x82,
        ]);

      final cachedProfile = GoogleAccountProfile(
        id: 'uid_w',
        email: 'cached@gmail.com',
        displayName: 'Cached User',
        photoUrl: 'https://example.com/should-not-hit-network.png',
        localPhotoPath: avatarFile.path,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GoogleProfileAvatar(
              profile: cachedProfile,
              radius: 24,
              backgroundColor: Colors.blue,
            ),
          ),
        ),
      );

      final avatar = tester.widget<CircleAvatar>(find.byType(CircleAvatar));
      expect(avatar.backgroundImage, isA<FileImage>());
      expect(tester.takeException(), isNull);
    });
  });
}
