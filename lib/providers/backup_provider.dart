import 'package:flutter/material.dart';
import '../services/backup_sync_service.dart';
import '../services/google_drive_service.dart';
import 'transaction_provider.dart';

class BackupProvider extends ChangeNotifier {
  GoogleAccountProfile? _account;
  String? _serverClientId;
  BackupSchedule _schedule = BackupSchedule.off;
  bool _wifiOnly = true;
  bool _includeReceipts = true;
  DateTime? _lastBackupAt;
  int? _lastBackupSizeBytes;
  List<DriveBackupFile> _driveBackups = [];

  bool _isInitialized = false;
  bool _isSigningIn = false;
  bool _isBackingUp = false;
  bool _isRestoring = false;
  bool _isLoadingDriveList = false;
  double _backupProgress = 0.0;
  String _backupStatusMessage = '';
  double _restoreProgress = 0.0;
  String _restoreStatusMessage = '';

  GoogleAccountProfile? get account => _account;
  bool get isSignedIn => _account != null;
  String? get serverClientId => _serverClientId;
  BackupSchedule get schedule => _schedule;
  bool get wifiOnly => _wifiOnly;
  bool get includeReceipts => _includeReceipts;
  DateTime? get lastBackupAt => _lastBackupAt;
  int? get lastBackupSizeBytes => _lastBackupSizeBytes;
  List<DriveBackupFile> get driveBackups => _driveBackups;

  bool get isInitialized => _isInitialized;
  bool get isSigningIn => _isSigningIn;
  bool get isBackingUp => _isBackingUp;
  bool get isRestoring => _isRestoring;
  bool get isLoadingDriveList => _isLoadingDriveList;
  double get backupProgress => _backupProgress;
  String get backupStatusMessage => _backupStatusMessage;
  double get restoreProgress => _restoreProgress;
  String get restoreStatusMessage => _restoreStatusMessage;

  BackupProvider({bool autoLoad = true}) {
    if (autoLoad) {
      loadSettings();
    }
  }

  Future<void> loadSettings() async {
    try {
      final config = await BackupSyncService.instance.loadConfig();
      _schedule = config.schedule;
      _wifiOnly = config.wifiOnly;
      _includeReceipts = config.includeReceipts;
      _lastBackupAt = config.lastBackupAt;
      _lastBackupSizeBytes = config.lastBackupSizeBytes;

      _serverClientId = await GoogleDriveService.instance.getServerClientId();
      _account = await GoogleDriveService.instance.getSavedProfile();

      if (_account != null) {
        // Notify listeners immediately from cached profile so Settings / UI render
        // name, email & local avatar without waiting on any network request.
        notifyListeners();

        // Only cache avatar photo once on disk if photoUrl is present and local file is missing.
        if (_account!.photoUrl != null &&
            _account!.photoUrl!.trim().isNotEmpty &&
            !_account!.hasLocalPhoto) {
          final updated = await GoogleDriveService.instance
              .cacheProfileAvatarIfNeeded(_account!);
          if (updated != null) {
            _account = updated;
          }
        }

        // Skip unnecessary silent sign-in calls just to read profile name; only
        // refresh session silently when background/auto-sync is active or profile was placeholder.
        final isPlaceholderProfile =
            _account!.displayName == 'Pengguna Google' ||
                _account!.email == 'Akun Google Terhubung';
        if (isPlaceholderProfile || _schedule != BackupSchedule.off) {
          _account = await GoogleDriveService.instance.trySilentSignIn() ??
              _account;
        }

        if (_schedule != BackupSchedule.off) {
          await BackupSyncService.instance.applyScheduleToWorkmanager(
            _schedule,
            wifiOnly: _wifiOnly,
          );
          await syncIfDue();
        }
      }
    } catch (e) {
      debugPrint('BackupProvider loadSettings error: $e');
    } finally {
      _isInitialized = true;
      notifyListeners();
    }
  }

  Future<void> saveServerClientId(String clientId) async {
    await GoogleDriveService.instance.saveServerClientId(clientId);
    _serverClientId = await GoogleDriveService.instance.getServerClientId();
    notifyListeners();
  }

  Future<GoogleAccountProfile> signIn() async {
    _isSigningIn = true;
    notifyListeners();
    try {
      final profile = await GoogleDriveService.instance.signInInteractive();
      _account = profile;
      notifyListeners();
      await refreshDriveBackups(interactive: false);
      return profile;
    } finally {
      _isSigningIn = false;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    await GoogleDriveService.instance.signOut();
    _account = null;
    _driveBackups = [];
    notifyListeners();
  }

  Future<void> setSchedule(BackupSchedule newSchedule) async {
    _schedule = newSchedule;
    notifyListeners();
    await BackupSyncService.instance.saveSchedule(
      newSchedule,
      wifiOnly: _wifiOnly,
    );
    if (newSchedule != BackupSchedule.off && _account != null) {
      await syncIfDue();
    }
  }

  Future<void> setWifiOnly(bool value) async {
    _wifiOnly = value;
    notifyListeners();
    await BackupSyncService.instance.saveWifiOnly(
      value,
      currentSchedule: _schedule,
    );
  }

  Future<void> setIncludeReceipts(bool value) async {
    _includeReceipts = value;
    notifyListeners();
    await BackupSyncService.instance.saveIncludeReceipts(value);
  }

  void Function(BackupProgress progress) _throttledProgressReporter({
    required String initialStatus,
    required void Function(double progress, String statusText) onUpdate,
  }) {
    int lastPercent = -1;
    String lastStatus = initialStatus;
    return (p) {
      final pct = p.percent;
      if (pct != lastPercent || p.statusText != lastStatus) {
        lastPercent = pct;
        lastStatus = p.statusText;
        onUpdate(p.progress.clamp(0.0, 1.0), p.statusText);
        notifyListeners();
      }
    };
  }

  Future<DriveSyncResult> backupToDriveNow() async {
    if (_isBackingUp) {
      throw Exception('Proses backup sedang berjalan.');
    }
    _isBackingUp = true;
    _backupProgress = 0.0;
    _backupStatusMessage = 'Menghubungkan ke Google Drive...';
    notifyListeners();

    try {
      _account ??= await GoogleDriveService.instance.signInInteractive();
      final result = await BackupSyncService.instance.backupToGoogleDrive(
        includeReceipts: _includeReceipts,
        interactive: true,
        onProgress: _throttledProgressReporter(
          initialStatus: _backupStatusMessage,
          onUpdate: (progress, statusText) {
            _backupProgress = progress;
            _backupStatusMessage = statusText;
          },
        ),
      );
      final config = await BackupSyncService.instance.loadConfig();
      _lastBackupAt = config.lastBackupAt ?? DateTime.now();
      _lastBackupSizeBytes =
          config.lastBackupSizeBytes ?? result.file.sizeBytes;

      await refreshDriveBackups(interactive: false);
      return result;
    } finally {
      _isBackingUp = false;
      _backupProgress = 0.0;
      _backupStatusMessage = '';
      notifyListeners();
    }
  }

  Future<void> refreshDriveBackups({bool interactive = true}) async {
    if (_account == null) return;
    _isLoadingDriveList = true;
    notifyListeners();
    try {
      _driveBackups = await GoogleDriveService.instance.listBackups(
        interactive: interactive,
      );
    } catch (e) {
      debugPrint('BackupProvider refreshDriveBackups error: $e');
      if (interactive) rethrow;
    } finally {
      _isLoadingDriveList = false;
      notifyListeners();
    }
  }

  Future<void> restoreFromDrive(
    String fileId,
    TransactionProvider txProvider,
  ) async {
    if (_isRestoring) {
      throw Exception('Proses restore sedang berjalan.');
    }
    _isRestoring = true;
    _restoreProgress = 0.0;
    _restoreStatusMessage = 'Menghubungkan ke Google Drive...';
    notifyListeners();
    try {
      await BackupSyncService.instance.restoreFromGoogleDriveSnapshot(
        fileId,
        interactive: true,
        onProgress: _throttledProgressReporter(
          initialStatus: _restoreStatusMessage,
          onUpdate: (progress, statusText) {
            _restoreProgress = progress;
            _restoreStatusMessage = statusText;
          },
        ),
      );
      _restoreProgress = 0.96;
      _restoreStatusMessage = 'Memuat ulang data aplikasi...';
      notifyListeners();

      await txProvider.loadData();
      await loadSettings();

      _restoreProgress = 1.0;
      _restoreStatusMessage = 'Restore selesai!';
      notifyListeners();
    } finally {
      _isRestoring = false;
      _restoreProgress = 0.0;
      _restoreStatusMessage = '';
      notifyListeners();
    }
  }

  Future<void> deleteDriveBackup(String fileId) async {
    await GoogleDriveService.instance.deleteBackup(fileId, interactive: true);
    _driveBackups.removeWhere((b) => b.id == fileId);
    notifyListeners();
  }

  Future<bool> syncIfDue() async {
    final synced = await BackupSyncService.instance.syncIfDue();
    if (synced) {
      final config = await BackupSyncService.instance.loadConfig();
      _lastBackupAt = config.lastBackupAt;
      _lastBackupSizeBytes = config.lastBackupSizeBytes;
      notifyListeners();
    }
    return synced;
  }
}
