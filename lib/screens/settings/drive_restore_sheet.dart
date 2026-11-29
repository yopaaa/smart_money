import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../constants/app_colors.dart';
import '../../providers/backup_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../services/backup_sync_service.dart';
import '../../services/google_drive_service.dart';

String _formatSnapshotBytes(int? bytes) {
  if (bytes == null || bytes <= 0) return '-';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
}

/// Shared local `.smbak` / `.zip` / `.db` / `.sqlite` file picker and restore helper.
Future<bool> restoreFromLocalBackupFile({
  required BuildContext context,
  required TransactionProvider? txProvider,
  BackupProvider? backupProvider,
  bool confirmOverwrite = true,
}) async {
  if (confirmOverwrite) {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Restore'),
        content: const Text(
          'Restoring will replace all current data with the backup file. Are you sure?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Yes, Restore'),
          ),
        ],
      ),
    );
    if (confirmed != true) return false;
  }

  try {
    final files = await FilePicker.pickFiles(type: FileType.any);
    if (files.isEmpty || files.first.path == null) {
      return false;
    }

    final pickedPath = files.first.path!;
    final lowerPath = pickedPath.toLowerCase();
    if (!lowerPath.endsWith('.smbak') &&
        !lowerPath.endsWith('.zip') &&
        !lowerPath.endsWith('.db') &&
        !lowerPath.endsWith('.sqlite')) {
      throw Exception('File harus berformat .smbak, .zip, .db, atau .sqlite');
    }

    final bytes = await File(pickedPath).readAsBytes();
    await BackupSyncService.instance.restoreFromBackupBytes(bytes);

    await txProvider?.loadData();
    await backupProvider?.loadSettings();

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Database restored successfully!'),
          backgroundColor: AppColors.income,
        ),
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Restore failed: $e'),
          backgroundColor: AppColors.expense,
        ),
      );
    }
    return false;
  }
}

/// Shows the Google Drive `appDataFolder` snapshot picker and handles restore
/// with a live progress dialog while downloading snapshots and receipt images.
Future<bool> showGoogleDriveRestoreSheet({
  required BuildContext context,
  required BackupProvider backup,
  required TransactionProvider txProvider,
}) async {
  final rootNavigator = Navigator.of(context, rootNavigator: true);
  final messenger = ScaffoldMessenger.maybeOf(context);

  final selectedBackup = await showModalBottomSheet<DriveBackupFile>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetCtx) => _DriveRestoreListSheet(backup: backup),
  );

  if (selectedBackup == null || !context.mounted) return false;

  final dateText =
      DateFormat('dd MMM yyyy, HH:mm').format(selectedBackup.createdTime);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dCtx) => AlertDialog(
      title: const Text('Restore dari Google Drive?'),
      content: Text(
        'Semua data lokal saat ini akan diganti dengan backup tanggal $dateText.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dCtx, false),
          child: const Text('Batal'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.red,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.pop(dCtx, true),
          child: const Text('Restore'),
        ),
      ],
    ),
  );

  if (confirmed != true || !rootNavigator.mounted) return false;

  final result = await showDialog<Object?>(
    context: rootNavigator.context,
    useRootNavigator: true,
    barrierDismissible: false,
    builder: (_) => _DriveRestoreProgressDialog(
      backup: backup,
      txProvider: txProvider,
      fileId: selectedBackup.id,
    ),
  );

  if (result == true) {
    messenger?.showSnackBar(
      const SnackBar(
        content: Text('Data berhasil dipulihkan dari Google Drive!'),
        backgroundColor: AppColors.income,
      ),
    );
    return true;
  }

  if (result != null && result != false) {
    messenger?.showSnackBar(
      SnackBar(
        content: Text('Gagal restore: $result'),
        backgroundColor: AppColors.expense,
      ),
    );
  }
  return false;
}

class _DriveRestoreListSheet extends StatefulWidget {
  final BackupProvider backup;

  const _DriveRestoreListSheet({required this.backup});

  @override
  State<_DriveRestoreListSheet> createState() => _DriveRestoreListSheetState();
}

class _DriveRestoreListSheetState extends State<_DriveRestoreListSheet> {
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadBackups());
  }

  Future<void> _loadBackups() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      await widget.backup.refreshDriveBackups(interactive: true);
    } catch (e) {
      if (mounted) {
        _error = '$e';
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.backup,
      builder: (context, _) {
        final backups = widget.backup.driveBackups;
        final isInitialLoad = _isLoading && backups.isEmpty;

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade400,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Riwayat Backup di Google Drive',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Muat ulang',
                      visualDensity: VisualDensity.compact,
                      onPressed: _isLoading ? null : _loadBackups,
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                    ),
                  ],
                ),
                Text(
                  'Disimpan aman di App Data Folder (${backups.length}/${GoogleDriveService.maxRetainedBackups} snapshot)',
                  style: const TextStyle(fontSize: 12.5, color: Colors.grey),
                ),
                if (_isLoading && backups.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: const LinearProgressIndicator(minHeight: 3),
                  ),
                ],
                const SizedBox(height: 14),
                if (isInitialLoad)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 12),
                          Text(
                            'Memuat daftar backup dari Google Drive...',
                            style: TextStyle(color: Colors.grey, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (_error != null && backups.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: AppColors.expense,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _loadBackups,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Coba Lagi'),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (backups.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Text(
                        'Belum ada file backup di Google Drive.',
                        style: TextStyle(color: Colors.grey),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 340),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: backups.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, idx) {
                        final item = backups[idx];
                        final isLatest = idx == 0;
                        final dateText = DateFormat('dd MMM yyyy, HH:mm')
                            .format(item.createdTime);
                        final metaParts = <String>[
                          _formatSnapshotBytes(item.sizeBytes),
                          if (item.transactionCount > 0)
                            '${item.transactionCount} tx',
                          if (item.receiptCount > 0) '${item.receiptCount} foto',
                          if (item.recapCount > 0) '${item.recapCount} rekap',
                        ];

                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            backgroundColor: isLatest
                                ? AppColors.primary.withValues(alpha: 0.14)
                                : const Color(0xFFEFF6FF),
                            child: const Icon(
                              Icons.cloud_done_outlined,
                              color: AppColors.primary,
                              size: 20,
                            ),
                          ),
                          title: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  dateText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              if (isLatest) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.primary
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'Terbaru',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          subtitle: Text(
                            metaParts.join(' • '),
                            style: const TextStyle(fontSize: 12),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(
                                  Icons.delete_outline,
                                  color: Colors.grey,
                                  size: 20,
                                ),
                                onPressed: () async {
                                  await widget.backup.deleteDriveBackup(item.id);
                                },
                              ),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                onPressed: () => Navigator.pop(context, item),
                                child: const Text(
                                  'Restore',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DriveRestoreProgressDialog extends StatefulWidget {
  final BackupProvider backup;
  final TransactionProvider txProvider;
  final String fileId;

  const _DriveRestoreProgressDialog({
    required this.backup,
    required this.txProvider,
    required this.fileId,
  });

  @override
  State<_DriveRestoreProgressDialog> createState() =>
      _DriveRestoreProgressDialogState();
}

class _DriveRestoreProgressDialogState
    extends State<_DriveRestoreProgressDialog> {
  @override
  void initState() {
    super.initState();
    Future.microtask(_runRestore);
  }

  Future<void> _runRestore() async {
    try {
      await widget.backup.restoreFromDrive(widget.fileId, widget.txProvider);
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        Navigator.of(context).pop(e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: ListenableBuilder(
        listenable: widget.backup,
        builder: (context, _) {
          final progress = widget.backup.restoreProgress.clamp(0.0, 1.0);
          final percent = (progress * 100).round();
          final status = widget.backup.restoreStatusMessage.isNotEmpty
              ? widget.backup.restoreStatusMessage
              : 'Menyiapkan proses restore...';

          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.cloud_download_outlined,
                      color: AppColors.primary,
                      size: 24,
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Memulihkan dari Drive',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        status,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Colors.grey,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '$percent%',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: progress > 0 ? progress : null,
                    minHeight: 8,
                    backgroundColor: AppColors.primary.withValues(alpha: 0.14),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      AppColors.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Mohon jangan tutup aplikasi sampai proses selesai.',
                  style: TextStyle(fontSize: 11.5, color: Colors.grey),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
