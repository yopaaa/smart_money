import 'dart:io';
import 'package:flutter/material.dart';
import '../services/google_drive_service.dart';

/// Displays a cached Google account avatar from local storage first, falling
/// back to network URL only when no local cached file exists yet, or initial
/// letter if offline / unavailable.
class GoogleProfileAvatar extends StatelessWidget {
  final GoogleAccountProfile profile;
  final double radius;
  final Color backgroundColor;
  final Color textColor;
  final double fontSize;

  const GoogleProfileAvatar({
    super.key,
    required this.profile,
    required this.radius,
    required this.backgroundColor,
    this.textColor = Colors.white,
    this.fontSize = 18,
  });

  @override
  Widget build(BuildContext context) {
    final localPath = profile.localPhotoPath?.trim() ?? '';
    final localFile = localPath.isNotEmpty ? File(localPath) : null;
    final hasLocalFile = localFile != null &&
        localFile.existsSync() &&
        localFile.lengthSync() > 0;

    final remoteUrl = profile.photoUrl?.trim() ?? '';
    final hasRemoteUrl = remoteUrl.isNotEmpty;

    ImageProvider? imageProvider;
    if (hasLocalFile) {
      imageProvider = FileImage(localFile);
    } else if (hasRemoteUrl) {
      imageProvider = NetworkImage(remoteUrl);
    }

    final initial = profile.displayName.isNotEmpty
        ? profile.displayName[0].toUpperCase()
        : 'G';

    return CircleAvatar(
      radius: radius,
      backgroundColor: backgroundColor,
      backgroundImage: imageProvider,
      onBackgroundImageError: imageProvider != null ? (_, _) {} : null,
      child: imageProvider == null
          ? Text(
              initial,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            )
          : null,
    );
  }
}
