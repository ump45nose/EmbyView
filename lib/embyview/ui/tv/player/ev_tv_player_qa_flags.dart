import 'package:flutter/foundation.dart';

enum EvTvQaField { phase, failure, audioOutput, credits, intro, aiRun }

@immutable
class EvTvPlayerQaFlags {
  const EvTvPlayerQaFlags({
    this.pinTransient = false,
    this.frozen = const <EvTvQaField>{},
  });

  static const EvTvPlayerQaFlags none = EvTvPlayerQaFlags();

  /// 四边提示不淡出、倒计时停走、锁屏胶囊不淡出
  final bool pinTransient;

  /// 当前被冻结的快照字段
  final Set<EvTvQaField> frozen;

  bool isFrozen(EvTvQaField field) => frozen.contains(field);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is EvTvPlayerQaFlags &&
        other.pinTransient == pinTransient &&
        setEquals(other.frozen, frozen);
  }

  @override
  int get hashCode => Object.hash(pinTransient, Object.hashAllUnordered(frozen));
}

abstract interface class EvTvQaAware {
  ValueListenable<EvTvPlayerQaFlags> get qaFlags;
}
