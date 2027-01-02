import 'package:flutter/widgets.dart';

/// ゲーム画面 (ブラウザ) が iOS に終了させられたときに、自動で読み込み直してよいかを決める。
///
/// 読み込み直してもすぐまた止まる (メモリが足りないままなど) ときに、延々と繰り返さないよう、
/// [window] の間に [limit] 回までにする。超えたら止めて、ボタンで選んでもらう
class GameAutoReload {
  GameAutoReload({this.limit = 3, this.window = const Duration(minutes: 10)});

  final int limit;
  final Duration window;

  final List<DateTime> _reloads = [];

  /// 自動で読み込み直してよければ true (1回と数える)
  bool tryReload(DateTime now) {
    _reloads.removeWhere((t) => now.difference(t) >= window);
    if (_reloads.length >= limit) return false;
    _reloads.add(now);
    return true;
  }

  /// 自分でボタンを押して読み込み直したら、数え直す
  void reset() => _reloads.clear();
}

/// アプリが裏にあるか。裏で読み込み直してもまた終了させられやすいので、表に戻るまで待つ
bool isAppInBackground(AppLifecycleState? state) =>
    state == AppLifecycleState.hidden || state == AppLifecycleState.paused || state == AppLifecycleState.detached;
