import 'dart:convert';

import 'package:conning_tower/main.dart';
import 'package:conning_tower/models/feature/kancolle/air/air_base_store.dart';
import 'package:conning_tower/models/feature/kancolle/battle_info.dart';
import 'package:conning_tower/models/feature/kancolle/data.dart';
import 'package:conning_tower/models/feature/kancolle/data_info.dart';
import 'package:conning_tower/models/feature/kancolle/deck_builder.dart';
import 'package:conning_tower/models/feature/kancolle/equipment.dart';
import 'package:conning_tower/models/feature/kancolle/fleet.dart';
import 'package:conning_tower/models/feature/kancolle/operation_queue.dart';
import 'package:conning_tower/models/feature/kancolle/sea_force_base.dart';
import 'package:conning_tower/models/feature/kancolle/ship.dart';
import 'package:conning_tower/models/feature/kancolle/squad.dart';
import 'package:conning_tower/pages/dashboard_pages/simulator_page.dart';
import 'package:conning_tower/providers/kancolle_data_provider.dart';
import 'package:conning_tower/widgets/side_browser.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show MaterialApp, Scaffold;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toastification/toastification.dart';

Equipment _eq(int id, int itemId, {int level = 0, int proficiency = 0}) =>
    Equipment(id: id, itemId: itemId, level: level, proficiency: proficiency);

Ship _ship(int uid, int shipId,
        {int level = 99, List<Equipment> equipment = const [], List<Equipment> ex = const [], int slotEx = 0}) =>
    Ship(
      uid: uid,
      shipId: shipId,
      name: 's$uid',
      level: level,
      nowHP: 30,
      maxHP: 37,
      shipType: 2,
      luck: [52, 99],
      antiSubmarine: [96, 96],
      slotEx: slotEx,
      equipment: [...equipment],
      exEquipment: [...ex],
    );

void main() {
  setUp(() => Intl.defaultLocale = 'ja');

  test('fleets, equipment and the reinforcement slot', () {
    final deck = deckBuilderOf(
      hqLevel: 120,
      fleets: [
        (
          name: '第1艦隊',
          ships: [
            _ship(1, 2001, equipment: [_eq(10, 229, level: 10), _eq(11, 47, level: 4)], ex: [_eq(12, 44)], slotEx: 12),
            _ship(2, 2002, level: 175),
          ],
        ),
        (name: '第2艦隊', ships: []),
        (name: '第3艦隊', ships: [_ship(3, 2003, slotEx: -1)]),
      ],
    );
    expect(deck['version'], 4);
    expect(deck['hqlv'], 120);
    expect(deck.containsKey('f2'), isFalse); // 空の艦隊は入れない
    final s1 = (deck['f1'] as Map)['s1'] as Map;
    expect(s1, {
      'id': 2001,
      'lv': 99,
      'luck': 52,
      'hp': 37,
      'asw': 96,
      'exa': true,
      'items': {
        'i1': {'id': 229, 'rf': 10, 'mas': 0},
        'i2': {'id': 47, 'rf': 4, 'mas': 0},
        'ix': {'id': 44, 'rf': 0, 'mas': 0},
      },
    });
    expect(((deck['f1'] as Map)['s2'] as Map)['lv'], 175);
    expect(((deck['f1'] as Map)['s2'] as Map).containsKey('exa'), isFalse); // 補強増設を開けていない
    expect(((deck['f3'] as Map)['s1'] as Map)['exa'], isTrue); // 開けて空 (-1)
    expect((deck['f1'] as Map)['name'], '第1艦隊');
    expect((deck['f1'] as Map).containsKey('t'), isFalse);
  });

  test('combined fleets and land bases', () {
    final equipment = {
      100: _eq(100, 168, level: 2, proficiency: 7), // 陸攻
      101: _eq(101, 225, proficiency: 7),
    };
    final deck = deckBuilderOf(
      hqLevel: 110,
      fleets: [
        (name: '第1艦隊', ships: [_ship(1, 1)]),
        (name: '第2艦隊', ships: [_ship(2, 2)]),
      ],
      combinedType: 2,
      bases: const [
        AirBaseData(areaId: 7, rid: 2, name: '第2基地航空隊', actionKind: 2, squadrons: [
          AirBaseSquadron(id: 1, state: 1, slotId: 101),
        ]),
        AirBaseData(areaId: 7, rid: 1, name: '第1基地航空隊', actionKind: 1, squadrons: [
          AirBaseSquadron(id: 1, state: 1, slotId: 100),
          AirBaseSquadron(id: 2, state: 0, slotId: 0),
          AirBaseSquadron(id: 3, state: 1, slotId: 999), // 知らない装備は入れない
        ]),
      ],
      equipment: equipment,
    );
    expect((deck['f1'] as Map)['t'], 2);
    expect((deck['f2'] as Map).containsKey('t'), isFalse);
    expect(deck['a1'], {
      'name': '第1基地航空隊',
      'mode': 1,
      'items': {
        'i1': {'id': 168, 'rf': 2, 'mas': 7},
      },
    });
    expect((deck['a2'] as Map)['mode'], 2);
    expect([0, 1, 2, 3, 4].map(deckBuilderBaseMode), [0, 1, 2, 0, 0]); // 退避・休息は待機

    final url = kcWebUrlOf(deck);
    expect(url, startsWith('https://noro6.github.io/kc-web/?predeck='));
    expect(url.contains('{'), isFalse);
    expect(jsonDecode(Uri.decodeComponent(url.split('predeck=')[1])), deck);
  });

  test('the side browser does not remember simulator pages', () {
    expect(SideBrowser.shouldSaveUrl('https://book.dmm.com/shelf/'), isTrue);
    expect(SideBrowser.shouldSaveUrl('$kKcWebUrl?predeck=%7B%7D'), isFalse);
    expect(SideBrowser.shouldSaveUrl('http://example.com/'), isFalse);
  });

  testWidgets('the sim tab sends the fleet to the side browser or the clipboard', (tester) async {
    SharedPreferences.setMockInitialValues({'sim_map': 15});
    localStorage = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(402, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    var ships = <Ship>[];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        kancolleDataProvider.overrideWith((ref) => KancolleData(
              queue: OperationQueue(map: {}),
              squads: [Squad(id: 1, name: '第1艦隊', ships: ships)],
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
      child: const ToastificationWrapper(child: MaterialApp(home: Scaffold(body: SimulatorPage()))),
    ));
    await tester.pump();
    final container = ProviderScope.containerOf(tester.element(find.byType(SimulatorPage)));

    // ゲームのデータがまだないとき
    await tester.tap(find.byKey(const ValueKey('simExport')));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('ゲームを起動すると使えます'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    ships = [_ship(1, 2001)];
    container.invalidate(kancolleDataProvider);
    await tester.pump();

    // コピー
    await tester.tap(find.byKey(const ValueKey('simExport')));
    await tester.pumpAndSettle();
    expect(find.text('今の編成を外部のシミュレーターで使う'), findsOneWidget);
    await tester.tap(find.text('デッキビルダー形式をコピー'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    final copiedDeck = jsonDecode(copied!) as Map;
    expect(((copiedDeck['f1'] as Map)['s1'] as Map)['id'], 2001);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // 横のブラウザで開く
    await tester.tap(find.byKey(const ValueKey('simExport')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('制空権シミュレータで開く (横のブラウザ)'));
    await tester.pumpAndSettle();
    final url = container.read(sideBrowserRequestProvider);
    expect(url, startsWith('$kKcWebUrl?predeck='));
    expect(jsonDecode(Uri.decodeComponent(url!.split('predeck=')[1])), copiedDeck);
    expect(tester.takeException(), isNull);
  });
}
