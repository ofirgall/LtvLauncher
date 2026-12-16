import 'dart:io';

import 'package:flauncher/providers/apps_service.dart';
import 'package:flauncher/providers/backup_service.dart';
import 'package:flauncher/providers/settings_service.dart';
import 'package:flutter/services.dart';

/// Answers ConfigProvider.java, which lets ADB read and replace the configuration.
/// It uses the backup format, so a file works both here and in the restore screen.
class AdbConfigService {
  static const channel = MethodChannel('me.efesser.flauncher/config');

  final BackupService _backupService;
  final SettingsService _settingsService;
  final AppsService _appsService;

  AdbConfigService(this._backupService, this._settingsService, this._appsService) {
    channel.setMethodCallHandler(_handle);
  }

  Future<Object?> _handle(MethodCall call) async {
    switch (call.method) {
      case 'read':
        return _backupService.buildBackupJson(_settingsService);
      case 'load':
        await _backupService.importBackup(File(call.arguments as String), _settingsService);
        await _appsService.refreshState();
        return null;
      default:
        throw MissingPluginException();
    }
  }
}
