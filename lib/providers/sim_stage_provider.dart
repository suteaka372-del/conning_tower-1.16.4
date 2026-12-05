import 'package:conning_tower/main.dart';
import 'package:conning_tower/models/feature/kancolle/compass/compass_maps.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// シミュタブの3つ (羅針盤・制空権・ダメージ) で共通の海域とゲージ
class SimStage {
  const SimStage(this.mapId, this.phase);

  /// 海域 (compassMapOf で引ける ID)
  final int mapId;

  /// ゲージが複数ある海域で、どのゲージか (0 から)
  final int phase;

  @override
  bool operator ==(Object other) => other is SimStage && other.mapId == mapId && other.phase == phase;

  @override
  int get hashCode => Object.hash(mapId, phase);

  @override
  String toString() => 'SimStage($mapId, $phase)';
}

class SimStageNotifier extends Notifier<SimStage> {
  static const mapKey = 'sim_map';
  static const phaseKey = 'sim_phase';

  /// 以前はシミュごとに別々に覚えていた (羅針盤・制空権・ダメージ)
  static const _oldKeys = [('compass_map', 'compass_phase'), ('air_map', 'air_phase'), ('dmg_map', 'dmg_phase')];

  @override
  SimStage build() => load();

  /// 端末に覚えている海域。共通のものがなければ、最後に開いていたシミュ、羅針盤、制空権、ダメージの順に以前の値を使う
  static SimStage load() {
    int? map;
    int? phase;
    try {
      map = localStorage.getInt(mapKey);
      phase = localStorage.getInt(phaseKey);
      if (map == null) {
        final mode = localStorage.getInt('sim_mode') ?? 0;
        final order = [if (mode >= 0 && mode < _oldKeys.length) _oldKeys[mode], ..._oldKeys];
        for (final (mapKey, phaseKey) in order) {
          map = localStorage.getInt(mapKey);
          if (map != null) {
            phase = localStorage.getInt(phaseKey);
            break;
          }
        }
      }
    } catch (_) {}
    final mapId = compassMapOf(map ?? 0)?.mapId ?? kCompassMaps.first.mapId;
    return SimStage(mapId, phase ?? 0);
  }

  /// 海域とゲージを変える (どのシミュで変えても、ほかのシミュも同じ海域になる)
  void select(int mapId, int phase) {
    final next = SimStage(mapId, phase);
    if (next == state) return;
    state = next;
    try {
      localStorage.setInt(mapKey, mapId);
      localStorage.setInt(phaseKey, phase);
    } catch (_) {}
  }
}

final simStageProvider = NotifierProvider<SimStageNotifier, SimStage>(SimStageNotifier.new);
