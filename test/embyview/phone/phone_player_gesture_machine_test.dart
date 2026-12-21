import 'dart:math';

import 'package:flutter_test/flutter_test.dart' show expect, test;
import 'package:moonfin/embyview/ui/phone/player/phone_player_gesture_machine.dart';

typedef A = PlayerGestureAction;
typedef S = PlayerGesturePhase;
typedef P = Point<double>;

const left = P(180, 195);
const pause = P(435, 180);
const lock = P(40, 195);
const bar = P(700, 325);
const track = Rectangle<double>(36, 312.4, 772, 26);

void main() {
  PlayerGestureMachine machine({bool locked = false, bool seekable = true}) =>
      PlayerGestureMachine(
        doubleTapSlop: 100,
        touchSlop: 18,
        locked: locked,
        seekable: seekable,
      );

  void first(PlayerGestureMachine g, P at, {int ms = 0}) {
    expect(g.down(1, at, ms), A.capture);
    expect(g.phase, S.pressed);
    expect(g.up(1, at, ms, width: 844), A.toggle);
    expect(g.phase, S.waiting);
  }

  void second(PlayerGestureMachine g, P at, int ms, A result, {int hold = 0}) {
    expect(g.route(at, ms), A.capture);
    expect(g.down(2, at, ms, bar: track), A.capture);
    expect(g.phase, S.second);
    if (hold > 0) expect(g.timeout(), A.none);
    expect(g.up(2, at, ms + hold, width: 844), result);
    expect(g.phase, S.idle);
  }

  void button(PlayerGestureMachine g, P at, int ms) {
    expect(g.route(at, ms), A.pass);
    expect(g.down(2, at, ms, control: true), A.pass);
    expect(g.phase, S.idle);
  }

  test('R1-1 暂停、锁、进度条原坐标双击只撤回并跳转', () {
    for (final at in [pause, lock, bar]) {
      final g = machine();
      first(g, at);
      second(g, at, 100, at == lock ? A.revertBack : A.revertForward);
    }
  });

  test('R1-2 锁屏双击只撤回解锁提示', () {
    final g = machine(locked: true);
    first(g, lock);
    second(g, lock, 100, A.revert);
  });

  test('R1-3 双语字幕与底栏使用的显隐不因缓冲切换', () {
    final g = machine();
    first(g, left);
    expect(g.bufferingChanged(true), A.none);
    expect(g.phase, S.waiting);
    expect(g.timeout(), A.none);
    expect(g.bufferingChanged(false), A.none);
    expect(g.phase, S.idle);
  });

  test('R1-4 缓冲中的暂停交给原按钮', () {
    final g = machine();
    expect(g.bufferingChanged(true), A.none);
    button(g, pause, 100);
  });

  test('R1-5 2.6s 后双击发撤回动作，保留原自动隐藏截止时间', () {
    final g = machine();
    first(g, left, ms: 2600);
    second(g, left, 2700, A.revertBack);
    expect(g.timeout(), A.none);
    expect(g.phase, S.idle);
  });

  test('R1-6 85ms 连续四次弹层按钮不进入双击窗口', () {
    final g = machine();
    for (var i = 0; i < 4; i++) {
      button(g, const P(660, 365), i * 85);
    }
  });

  test('R2-1 跨过 3s / 2.5s 截止时间仍撤回单击', () {
    for (final locked in [false, true]) {
      final g = machine(locked: locked);
      final start = locked ? 2450 : 2950;
      final at = locked ? const P(400, 200) : left;
      first(g, at, ms: start);
      second(g, at, start + 100, locked ? A.revert : A.revertBack);
    }
  });

  test('R2-2 片头胶囊刚出现时双击不会误跳片头', () {
    final g = machine();
    const at = P(814, 335);
    first(g, at);
    second(g, at, 100, A.revertForward);
  });

  test('R2-3 150ms 后从远处进度条起手，由进度条接收后续拖动', () {
    final g = machine();
    first(g, const P(200, 180));
    button(g, bar, 150);
    for (var i = 1; i <= 5; i++) {
      expect(g.move(2, P(700 - i * 36.0, 325), width: 844), A.none);
    }
    expect(g.up(2, const P(520, 325), 400, width: 844), A.none);
    expect(g.phase, S.idle);
  });

  test('R2-4 215ms 按下并保持 70ms 仍按双击处理', () {
    final g = machine();
    first(g, pause);
    second(g, pause, 215, A.revertForward, hold: 70);
  });

  test('R2-5 画中画缓冲不产生额外播放动作', () {
    final g = machine();
    expect(g.pipChanged(true), A.none);
    expect(g.bufferingChanged(true), A.none);
    expect(g.down(1, pause, 100), A.none);
    expect(g.bufferingChanged(false), A.none);
    expect(g.pipChanged(false), A.none);
    expect(g.phase, S.idle);
  });

  test('R3-1 两轴各 15px 已越过触摸阈值，松手后暂停可点', () {
    final g = machine();
    first(g, left);
    expect(g.down(2, left, 100), A.capture);
    expect(g.move(2, const P(195, 210), width: 844), A.startHorizontal);
    expect(g.up(2, const P(195, 210), 120, width: 844), A.commit);
    button(g, pause, 620);
  });

  test('R3-2 锁定横竖拖及零时长横拖均释放候选', () {
    for (final locked in [true, false]) {
      for (final end in [const P(225, 195), if (locked) const P(180, 240)]) {
        final g = machine(locked: locked, seekable: locked);
        first(g, left, ms: 2800);
        expect(g.down(2, left, 2900), A.capture);
        expect(g.move(2, end, width: 844), A.none);
        expect(g.phase, S.idle);
        expect(g.up(2, end, 2950, width: 844), A.none);
        button(g, locked ? lock : pause, 3450);
      }
    }
  });

  test('R3-3 窗口中进入画中画，返回后片尾卡可点', () {
    final g = machine();
    first(g, left);
    expect(g.pipChanged(true), A.none);
    expect(g.phase, S.idle);
    expect(g.timeout(), A.none);
    expect(g.pipChanged(false), A.none);
    button(g, const P(651, 335), 1100);
  });

  test('R3-4 进度条以按下时范围为准，斜移优先交给进度条', () {
    for (final diagonal in [false, true]) {
      final g = machine();
      final at = diagonal ? bar : const P(700, 341);
      final rect = diagonal
          ? track
          : const Rectangle<double>(36, 316.6, 772, 26);
      // The reported far press goes to the real bar. The same motion near
      // tap one must use the bar snapshot even though the button was bypassed.
      first(g, const P(200, 180));
      button(g, at, diagonal ? 150 : 60);
      if (diagonal) {
        expect(g.move(2, const P(690, 305), width: 844), A.none);
      }
      final end = P(520, at.y);
      expect(g.move(2, end, width: 844), A.none);
      expect(g.up(2, end, 300, width: 844), A.none);
      expect(g.phase, S.idle);

      first(g, at, ms: 500);
      expect(g.down(2, at, diagonal ? 650 : 560, bar: rect), A.capture);
      expect(
        g.move(2, diagonal ? const P(690, 305) : const P(640, 341), width: 844),
        A.startBar,
      );
      expect(g.activeBar, rect);
      expect(g.move(2, end, width: 844), A.updateBar);
      expect(g.up(2, end, 800, width: 844), A.commit);
      expect(g.phase, S.idle);
      expect(g.activeBar, null);
    }
  });

  test('R3-5 按下后 35ms 缓冲双向切换不夺走控件或画面点击', () {
    for (final entering in [true, false]) {
      final g = machine();
      expect(g.bufferingChanged(!entering), A.none);
      button(g, pause, 0);
      expect(g.bufferingChanged(entering), A.none);
      expect(g.up(2, pause, 35, width: 844), A.none);
      expect(g.down(1, left, 100), A.capture);
      expect(g.bufferingChanged(!entering), A.none);
      expect(g.up(1, left, 135, width: 844), A.toggle);
      expect(g.timeout(), A.none);
      expect(g.phase, S.idle);
    }
  });

  test('交互冲突：200/259ms 远处按钮立即放行，窗口也随之关闭', () {
    for (final ms in [200, 259]) {
      final g = machine();
      first(g, const P(180, 180));
      button(g, pause, ms);
      expect(g.route(left, ms), A.pass);
    }
  });

  test('距离、时间边界和远处画面重新起算', () {
    final g = machine();
    first(g, left);
    expect(g.route(const P(280, 195), 259), A.capture);
    expect(g.route(const P(281, 195), 259), A.pass);
    expect(g.route(left, 261), A.pass);
    first(g, pause, ms: 261);
    expect(g.timeout(), A.none);
    expect(g.phase, S.idle);
  });

  test('结束路径统一清理，旧指针和迟到计时器不能触发动作', () {
    for (final end in [
      (PlayerGestureMachine g) => g.cancel(2),
      (PlayerGestureMachine g) => g.interrupt(),
      (PlayerGestureMachine g) => g.lockChanged(true),
      (PlayerGestureMachine g) => g.seekableChanged(false),
      (PlayerGestureMachine g) => g.pipChanged(true),
      (PlayerGestureMachine g) => g.dispose(),
    ]) {
      for (final dragging in [false, true]) {
        final g = machine();
        first(g, left);
        expect(g.down(2, left, 100), A.capture);
        if (dragging) {
          expect(g.move(2, const P(250, 195), width: 844), A.startHorizontal);
        }
        expect(end(g), dragging ? A.cancelScrub : A.none);
        expect(g.phase, S.idle);
        expect(g.up(2, left, 101, width: 844), A.none);
        expect(g.timeout(), A.none);
        expect(g.phase, S.idle);
      }
    }
    final g = machine(locked: true);
    first(g, left);
    expect(g.lockChanged(false), A.none);
    expect(g.phase, S.idle);
  });

  test('进度条候选被取消，第二根手指和旧抬手均不能提交跳转', () {
    final g = machine();
    first(g, bar);
    expect(g.down(2, bar, 100, bar: track), A.capture);
    expect(g.move(2, const P(690, 305), width: 844), A.startBar);
    expect(g.down(3, left, 110), A.none);
    expect(g.cancel(3), A.none);
    expect(g.phase, S.bar);
    expect(g.cancel(2), A.cancelScrub);
    expect(g.activeBar, null);
    expect(g.up(2, bar, 200, width: 844), A.none);
    expect(g.phase, S.idle);
  });

  test('首段拖动计入按下到越过阈值的全部位移，抬手清零', () {
    for (final (start, delta, action, distance) in [
      (left, const P(422, 0), A.startHorizontal, 422),
      (left, const P(0, -100), A.startBrightness, -100),
      (pause, const P(0, 100), A.startVolume, 100),
    ]) {
      final g = machine();
      first(g, start);
      expect(g.down(2, start, 50), A.capture);
      expect(g.move(2, start + delta * 0.03, width: 844), A.none);
      expect(g.move(2, start + delta, width: 844), action);
      expect(g.initialDragDelta, distance);
      expect(
        g.up(2, start + delta, 90, width: 844),
        action == A.startHorizontal ? A.commit : A.endLevel,
      );
      expect(g.initialDragDelta, 0);
      expect(g.phase, S.idle);
    }
  });

  test('纵向拖动只调起手一侧的亮度或音量，松手回到空闲', () {
    for (final at in [left, pause]) {
      final g = machine();
      first(g, at);
      expect(g.down(2, at, 100), A.capture);
      expect(
        g.move(2, at + const P(0, 45), width: 844),
        at == left ? A.startBrightness : A.startVolume,
      );
      expect(
        g.move(2, at + const P(0, 75), width: 844),
        at == left ? A.brightness : A.volume,
      );
      expect(g.up(2, at, 200, width: 844), A.endLevel);
      expect(g.phase, S.idle);
    }
  });

  test('W4.6 安全区外起手（顶边、底边、左右边缘）不触发亮度或音量，也不误触单击', () {
    const safeArea = PlayerVerticalSafeArea(
      top: 72, // statusBar 24 + 48
      bottom: 96,
      left: 40, // systemGesture 24 + 16
      right: 40,
    );
    const outPoints = [
      P(200, 10), // 顶边下拉通知栏区域
      P(200, 72), // 刚好等于 top 边界
      P(660, 310), // 底边进度条/底栏区域 (390 - 96 = 294)
      P(30, 195), // 左边缘手势区
      P(810, 195), // 右边缘手势区
    ];
    for (final start in outPoints) {
      final g = machine();
      expect(g.down(1, start, 0), A.capture);
      expect(
        g.move(
          1,
          P(start.x, start.y + 40),
          width: 844,
          height: 390,
          safeArea: safeArea,
        ),
        A.none,
      );
      expect(g.phase, S.idle);
      expect(g.up(1, P(start.x, start.y + 40), 100, width: 844), A.none);
    }
  });

  test('W4.6 竖向判定阈值：位移须 > 24dp 且 dy > 2 * dx，面板打开时阻止', () {
    const safeArea = PlayerVerticalSafeArea(
      top: 72,
      bottom: 96,
      left: 40,
      right: 40,
    );
    const start = P(200, 195);

    // 1. 位移 22dp (<= 24dp) 不触发，继续滑到 30dp 后触发亮度
    final g1 = machine();
    expect(g1.down(1, start, 0), A.capture);
    expect(
      g1.move(1, const P(200, 173), width: 844, height: 390, safeArea: safeArea),
      A.none,
    );
    expect(
      g1.move(1, const P(200, 165), width: 844, height: 390, safeArea: safeArea),
      A.startBrightness,
    );

    // 2. 斜拖 dy=30, dx=18 (dy <= 2*dx) 不触发亮度，松手也不误触单击
    final g2 = machine();
    expect(g2.down(1, start, 0), A.capture);
    expect(
      g2.move(1, const P(218, 165), width: 844, height: 390, safeArea: safeArea),
      A.none,
    );
    expect(g2.up(1, const P(218, 165), 100, width: 844), A.none);

    // 3. 抽屉/面板打开时，安全区内竖拖也不触发
    final g3 = machine();
    g3.panelOpenChanged(true);
    expect(g3.down(1, const P(660, 195), 0), A.capture);
    expect(
      g3.move(1, const P(660, 150), width: 844, height: 390, safeArea: safeArea),
      A.none,
    );
    expect(g3.phase, S.idle);
  });
}
