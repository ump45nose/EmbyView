import 'package:flutter/foundation.dart';

enum EvGamepadProfile { ds5, xbox }

@immutable
class EmbyViewHostSnapshot {
  const EmbyViewHostSnapshot({
    this.supportsDownloads = true,
    this.launcherName,
    this.exitsToLauncher = false,
    this.gamepadPrimary = false,
    this.gamepadProfile = EvGamepadProfile.ds5,
    this.gamepadConnected = false,
  });

  /// Android TV disables downloads in every layout size.
  final bool supportsDownloads;

  /// 启动器名称（由 `--launcher=<Name>` 传入，如 `SOFALUD`；独立启动时为 `null`）。
  final String? launcherName;

  /// 是否由启动器拉起，退出后返回该启动器；独立打开为 `false`。
  /// Windows 根页的退出确认策略与这个标志独立。
  final bool exitsToLauncher;

  /// 当前宿主是否以手柄为主交互（Windows 为 `true`，Android TV 为 `false`）。
  final bool gamepadPrimary;

  /// 当前手柄键帽档案（DS5 显示 `×○□△ / L1 R1`，Xbox 显示 `A B X Y / LB RB`）。
  final EvGamepadProfile gamepadProfile;

  /// 当前是否至少连接了一支可用手柄。
  final bool gamepadConnected;

  EmbyViewHostSnapshot copyWith({
    bool? supportsDownloads,
    String? launcherName,
    bool clearLauncherName = false,
    bool? exitsToLauncher,
    bool? gamepadPrimary,
    EvGamepadProfile? gamepadProfile,
    bool? gamepadConnected,
  }) => EmbyViewHostSnapshot(
    supportsDownloads: supportsDownloads ?? this.supportsDownloads,
    launcherName: clearLauncherName
        ? null
        : (launcherName ?? this.launcherName),
    exitsToLauncher: exitsToLauncher ?? this.exitsToLauncher,
    gamepadPrimary: gamepadPrimary ?? this.gamepadPrimary,
    gamepadProfile: gamepadProfile ?? this.gamepadProfile,
    gamepadConnected: gamepadConnected ?? this.gamepadConnected,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EmbyViewHostSnapshot &&
          other.supportsDownloads == supportsDownloads &&
          other.launcherName == launcherName &&
          other.exitsToLauncher == exitsToLauncher &&
          other.gamepadPrimary == gamepadPrimary &&
          other.gamepadProfile == gamepadProfile &&
          other.gamepadConnected == gamepadConnected;

  @override
  int get hashCode => Object.hash(
    supportsDownloads,
    launcherName,
    exitsToLauncher,
    gamepadPrimary,
    gamepadProfile,
    gamepadConnected,
  );
}

abstract interface class EmbyViewHost {
  EmbyViewHostSnapshot get snapshot;
  Stream<EmbyViewHostSnapshot> get changes;

  String? get launcherName;
  bool get exitsToLauncher;
  bool get gamepadPrimary;
  EvGamepadProfile get gamepadProfile;
  bool get gamepadConnected;

  /// 优雅关闭活跃播放会话、完成偏好与数据库收尾后，以退出码 0 结束进程。
  Future<void> exit();
}
