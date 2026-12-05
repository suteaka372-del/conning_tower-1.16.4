import 'package:conning_tower/main.dart';
import 'package:conning_tower/models/feature/kancolle/battle_info.dart';
import 'package:conning_tower/models/feature/kancolle/compass/compass_maps.dart';
import 'package:conning_tower/models/feature/kancolle/data.dart';
import 'package:conning_tower/models/feature/kancolle/data_info.dart';
import 'package:conning_tower/models/feature/kancolle/fleet.dart';
import 'package:conning_tower/models/feature/kancolle/operation_queue.dart';
import 'package:conning_tower/models/feature/kancolle/sea_force_base.dart';
import 'package:conning_tower/models/feature/kancolle/ship.dart';
import 'package:conning_tower/models/feature/kancolle/squad.dart';
import 'package:conning_tower/pages/dashboard_pages/simulator_page.dart';
import 'package:conning_tower/providers/kancolle_data_provider.dart';
import 'package:conning_tower/providers/sim_stage_provider.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _prefs(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues(values);
  localStorage = await SharedPreferences.getInstance();
}

void main() {
  setUp(() => Intl.defaultLocale = 'ja');

  test('the shared stage falls back to what each simulator remembered before', () async {
    await _prefs({});
    expect(SimStageNotifier.load(), SimStage(kCompassMaps.first.mapId, 0));

    // 共通の値がなければ、最後に開いていたシミュ (制空権) の値
    await _prefs({'sim_mode': 1, 'compass_map': 15, 'air_map': 25, 'air_phase': 0, 'dmg_map': 75});
    expect(SimStageNotifier.load(), const SimStage(25, 0));
    // 最後に開いていたシミュの値がなければ、羅針盤 → 制空権 → ダメージの順
    await _prefs({'sim_mode': 2, 'compass_map': 15, 'compass_phase': 0, 'air_map': 25});
    expect(SimStageNotifier.load(), const SimStage(15, 0));
    // 共通の値があればそれ
    await _prefs({'sim_map': 75, 'sim_phase': 2, 'compass_map': 15});
    expect(SimStageNotifier.load(), const SimStage(75, 2));
    // 知らない海域なら最初の海域
    await _prefs({'sim_map': 999});
    expect(SimStageNotifier.load().mapId, kCompassMaps.first.mapId);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(simStageProvider.notifier).select(25, 0);
    expect(container.read(simStageProvider), const SimStage(25, 0));
    expect((localStorage.getInt('sim_map'), localStorage.getInt('sim_phase')), (25, 0));
  });

  testWidgets('a simulator follows a stage chosen in another one', (tester) async {
    await _prefs({'sim_map': 15});
    tester.view.physicalSize = const Size(402, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    var uid = 1;
    Ship dd() => Ship(uid: uid++, shipId: 1, name: '吹雪', level: 50, nowHP: 30, maxHP: 30, shipType: kDD, speed: 10, scout: [10, 10]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        kancolleDataProvider.overrideWith((ref) => KancolleData(
              queue: OperationQueue(map: {}),
              squads: [Squad(id: 1, name: '第1艦隊', ships: [dd(), dd(), dd(), dd()])],
              seaForceBase: SeaForceBase(
                resource: const SeaForceBaseResource(
                    fuel: 0,
                    ammo: 0,
                    steel: 0,
                    bauxite: 0,
                    instantCreateShip: 0,
                    instantRepairs: 0,
                    developmentMaterials: 0,
                    improvementMaterials: 0),
                admiral: const Admiral(name: '', level: 120, rank: 10, maxShip: 0, maxItem: 0),
              ),
              fleet: Fleet(ships: [], equipment: {}),
              ref: ref,
              dataInfo: DataInfo(),
              battleInfo: BattleInfo(),
            )),
      ],
      child: const CupertinoApp(home: CupertinoPageScaffold(child: CompassView())),
    ));
    await tester.pump();
    expect(find.text('1-5 鎮守府近海'), findsOneWidget);

    // 制空権やダメージで 7-5 の第3ゲージに変えた
    final container = ProviderScope.containerOf(tester.element(find.byType(CompassView)));
    container.read(simStageProvider.notifier).select(75, 2);
    await tester.pump();
    expect(find.text('7-5 ジャワ島沖'), findsOneWidget);
    expect(find.text('ボス (Tマス) に着く確率'), findsOneWidget);

    // 羅針盤で変えると、共通の海域も変わる
    await tester.tap(find.text('2-x'));
    await tester.pumpAndSettle();
    expect(container.read(simStageProvider).mapId, compassMapOf(21)!.mapId);
    expect(tester.takeException(), isNull);
  });
}
