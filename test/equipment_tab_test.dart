import 'dart:convert';
import 'dart:io';

import 'package:conning_tower/main.dart';
import 'package:conning_tower/models/data/kcsapi/start2/get_data_entity.dart';
import 'package:conning_tower/models/feature/kancolle/battle_info.dart';
import 'package:conning_tower/models/feature/kancolle/data.dart';
import 'package:conning_tower/models/feature/kancolle/data_info.dart';
import 'package:conning_tower/models/feature/kancolle/equipment.dart';
import 'package:conning_tower/models/feature/kancolle/fleet.dart';
import 'package:conning_tower/models/feature/kancolle/operation_queue.dart';
import 'package:conning_tower/models/feature/kancolle/sea_force_base.dart';
import 'package:conning_tower/models/feature/kancolle/ship.dart';
import 'package:conning_tower/models/feature/kancolle/squad.dart';
import 'package:conning_tower/pages/dashboard_pages/equipment_page.dart';
import 'package:conning_tower/providers/gear_bonus_provider.dart';
import 'package:conning_tower/providers/kancolle_data_provider.dart';
import 'package:conning_tower/widgets/equipment/ship_bonus_view.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

GetDataApiDataApiMstSlotitemEntity _item(int id, String name, List<int> type, {int houg = 0, int saku = 0, int houm = 0}) =>
    GetDataApiDataApiMstSlotitemEntity(
      apiId: id,
      apiSortno: id,
      apiName: name,
      apiType: type,
      apiTaik: 0,
      apiSouk: 0,
      apiHoug: houg,
      apiRaig: 0,
      apiSoku: 0,
      apiBaku: 0,
      apiTyku: 0,
      apiTais: 0,
      apiAtap: 0,
      apiHoum: houm,
      apiRaim: 0,
      apiHouk: 0,
      apiRaik: 0,
      apiBakk: 0,
      apiSaku: saku,
      apiSakb: 0,
      apiLuck: 0,
      apiLeng: 1,
      apiRare: 0,
      apiBroken: const [0, 0, 0, 0],
      apiUsebull: '0',
    );

GetDataApiDataApiMstShipEntity _ship(int id, String name, int stype, int ctype, {String? after}) => GetDataApiDataApiMstShipEntity(
      apiId: id,
      apiSortId: id,
      apiName: name,
      apiYomi: '',
      apiStype: stype,
      apiCtype: ctype,
      apiAftershipid: after,
    );

void main() {
  setUp(() => Intl.defaultLocale = 'ja');

  Future<void> pump(WidgetTester tester, Widget home) async {
    SharedPreferences.setMockInitialValues({});
    localStorage = await SharedPreferences.getInstance();
    // ネットワークに取りに行かないよう、取得済み (同梱ではない) として渡す
    GearBonusLoader.setForTest(
        GearBonusData.fromJson(jsonDecode(File('assets/kc3/gear_bonus.json').readAsStringSync()) as Map));
    tester.view.physicalSize = const Size(500, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final gun = Equipment(id: 1001, itemId: 266, level: 6, name: '12.7cm連装砲C型改二', type: const [1, 1, 1, 1, 0]);
    final gun2 = Equipment(id: 1002, itemId: 266, level: 0, name: '12.7cm連装砲C型改二', type: const [1, 1, 1, 1, 0]);
    final radar = Equipment(id: 1003, itemId: 28, level: 0, name: '22号対水上電探', type: const [5, 8, 12, 11, 0]);
    final shigure = Ship(
      uid: 1,
      shipId: 145,
      name: '時雨改二',
      level: 120,
      nowHP: 37,
      maxHP: 37,
      shipType: 2,
      equipment: [gun, radar],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        kancolleDataProvider.overrideWith((ref) => KancolleData(
              queue: OperationQueue(map: {}),
              squads: [Squad(id: 1, name: '第1艦隊', ships: [shigure])],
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
              fleet: Fleet(ships: [shigure], equipment: {1001: gun, 1002: gun2, 1003: radar}),
              ref: ref,
              dataInfo: DataInfo(
                shipInfo: {
                  for (final s in [_ship(145, '時雨改二', 2, 23), _ship(4, '赤城', 11, 14)]) s.apiId: s,
                },
                slotItemInfo: {
                  for (final i in [
                    _item(266, '12.7cm連装砲C型改二', [1, 1, 1, 1, 0], houg: 3),
                    _item(28, '22号対水上電探', [5, 8, 12, 11, 0], saku: 5, houm: 2),
                    _item(119, '15.2cm連装砲', [1, 2, 2, 4, 0], houg: 4),
                    _item(33, '改良型艦本式タービン', [6, 14, 17, 19, 0]),
                  ])
                    i.apiId: i,
                },
                equipmentTypeNameMap: {1: '小口径主砲', 2: '中口径主砲', 12: '小型電探', 17: '機関部強化'},
              ),
              battleInfo: BattleInfo(),
            )),
      ],
      child: CupertinoApp(home: CupertinoPageScaffold(child: home)),
    ));
    await tester.pump();
  }

  testWidgets('owned: list, search and the equipment page', (tester) async {
    await pump(tester, const EquipmentPage());
    expect(find.text('所持'), findsOneWidget);
    expect(find.text('装→艦'), findsOneWidget);
    expect(find.text('艦→装'), findsOneWidget);
    expect(find.text('12.7cm連装砲C型改二'), findsOneWidget);
    expect(find.textContaining('所持2・余り1・最高★6'), findsOneWidget);
    expect(find.textContaining('★6・★0'), findsOneWidget);
    // 検索 (ひらがなでも、大文字小文字の違いも気にしない)
    await tester.enterText(find.byType(CupertinoSearchTextField), '電探');
    await tester.pump();
    expect(find.text('12.7cm連装砲C型改二'), findsNothing);
    expect(find.text('22号対水上電探'), findsOneWidget);
    await tester.enterText(find.byType(CupertinoSearchTextField), 'c型');
    await tester.pump();
    expect(find.text('12.7cm連装砲C型改二'), findsOneWidget);
    // 装備のページ
    await tester.tap(find.text('12.7cm連装砲C型改二'));
    await tester.pumpAndSettle();
    expect(find.text('改修による効果'), findsOneWidget);
    expect(find.text('装備ボーナス (付く艦娘)'), findsOneWidget);
    expect(find.textContaining('時雨改二'), findsWidgets);
    expect(find.textContaining('KC3Kai (MIT License'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ship to gear: pick from the fleet, bonuses and current bonus', (tester) async {
    await pump(tester, const EquipmentPage());
    await tester.tap(find.text('艦→装'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CupertinoButton, '時雨改二'));
    await tester.pumpAndSettle();
    expect(find.text('時雨改二 Lv120'), findsOneWidget);
    // C型改二 (1つごとに火力+1) と水上電探の組み合わせ (火力+1 雷装+3 回避+1)
    expect(find.text('今ついている装備ボーナス'), findsOneWidget);
    expect(find.text('火力+2 雷装+3 回避+1'), findsOneWidget);
    expect(find.text('12.7cm連装砲C型改二'), findsOneWidget);
    expect(find.textContaining('組み合わせでさらに'), findsWidgets);
    // 開くと、その艦娘の分が上に出る
    await tester.tap(find.text('12.7cm連装砲C型改二'));
    await tester.pumpAndSettle();
    expect(find.text('時雨改二 に付くボーナス'), findsOneWidget);
    expect(find.text('★0 を2つ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ship to gear: the second row filters by equipment type', (tester) async {
    await pump(tester, const EquipmentPage());
    await tester.tap(find.text('艦→装'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CupertinoButton, '時雨改二'));
    await tester.pumpAndSettle();
    Finder chip(String label) => find.widgetWithText(CupertinoButton, label);
    bool isOn(Finder f) => tester.widget<CupertinoButton>(f).color == CupertinoColors.activeBlue;
    const gun = '12.7cm連装砲C型改二';
    const turbine = '改良型艦本式タービン';

    // ボーナスの付く装備の種類だけが並ぶ (15.2cm連装砲は付かないので、中口径主砲はない)
    expect(chip('すべて'), findsNWidgets(2));
    expect(chip('小口径主砲'), findsOneWidget);
    expect(chip('機関部強化'), findsOneWidget);
    expect(chip('中口径主砲'), findsNothing);
    expect(find.text('ボーナスが付く装備 (2)'), findsOneWidget);

    // 種類で絞る
    await tester.tap(chip('小口径主砲'));
    await tester.pumpAndSettle();
    expect(isOn(chip('小口径主砲')), isTrue);
    expect(find.text('ボーナスが付く装備 (1)'), findsOneWidget);
    expect(find.text(gun), findsOneWidget);
    expect(find.text(turbine), findsNothing);

    // 能力値と両方で絞る。種類の選択は残る
    await tester.tap(chip('火力'));
    await tester.pumpAndSettle();
    expect(isOn(chip('火力')), isTrue);
    expect(isOn(chip('小口径主砲')), isTrue);
    expect(chip('機関部強化'), findsNothing);
    expect(find.text(gun), findsOneWidget);

    // 選んでいた種類がない能力値にすると「すべて」に戻る。あとで能力値を戻しても、勝手に絞られない
    await tester.ensureVisible(chip('速力'));
    await tester.pumpAndSettle();
    await tester.tap(chip('速力'));
    await tester.pumpAndSettle();
    expect(chip('小口径主砲'), findsNothing);
    expect(isOn(chip('すべて').at(1)), isTrue);
    expect(find.text(turbine), findsOneWidget);
    await tester.ensureVisible(chip('すべて').first);
    await tester.pumpAndSettle();
    await tester.tap(chip('すべて').first);
    await tester.pumpAndSettle();
    expect(find.text('ボーナスが付く装備 (2)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the ship detail tile opens the same list', (tester) async {
    await pump(tester, Builder(builder: (context) {
      return ListView(children: [
        ShipBonusTile(
          ship: Ship(uid: 1, shipId: 145, name: '時雨改二', level: 99, nowHP: 37, maxHP: 37, shipType: 2),
        ),
      ]);
    }));
    await tester.tap(find.text('この艦娘に付く装備ボーナス'));
    await tester.pumpAndSettle();
    expect(find.byType(ShipBonusPage), findsOneWidget);
    expect(find.text('時雨改二 の装備ボーナス'), findsOneWidget);
    expect(find.textContaining('ボーナスが付く装備'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
