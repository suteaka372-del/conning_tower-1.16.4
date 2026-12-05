// デッキビルダー形式: 制空権シミュレータ (noro6/kc-web) などの外部ツールが読み込める編成の形。
// 形式はツールの間で公開されているもの。kc-web が読む項目 (Home.vue の説明と convert.ts) に合わせている:
//   艦: id (艦の種類)・lv・luck (運)・hp (耐久)・asw (表示の対潜。装備込み)・exa (補強増設を開けているか)・items
//   装備: i1〜 (スロット順)・ix (補強増設)。それぞれ id (装備の種類)・rf (改修値)・mas (熟練度 0〜7)
//   艦隊: f1〜f4、艦は s1〜s7。f1 の t は連合艦隊の種類 (1 空母機動・2 水上打撃・3 輸送護衛)
//   基地航空隊: a1〜a3。mode は 0 待機・1 出撃・2 防空、items は i1〜i4

import 'dart:convert';

import 'air/air_base_store.dart';
import 'equipment.dart';
import 'ship.dart';

/// 制空権シミュレータ (kc-web) のページ。?predeck= にデッキビルダー形式を渡すと、その編成で開く
const String kKcWebUrl = 'https://noro6.github.io/kc-web/';

Map<String, dynamic>? _item(Equipment? e) {
  final id = e?.itemId;
  if (e == null || id == null || id <= 0) return null;
  return {'id': id, 'rf': e.level ?? 0, 'mas': e.proficiency ?? 0};
}

/// 艦1隻
Map<String, dynamic> deckBuilderShip(Ship ship) {
  final items = <String, dynamic>{};
  final equipment = ship.equipment ?? const <Equipment>[];
  for (var i = 0; i < equipment.length; i++) {
    final item = _item(equipment[i]);
    if (item != null) items['i${i + 1}'] = item;
  }
  final ex = _item((ship.exEquipment ?? const <Equipment>[]).firstOrNull);
  if (ex != null) items['ix'] = ex;
  final luck = ship.luck?.firstOrNull;
  final asw = ship.antiSubmarine?.firstOrNull;
  return {
    'id': ship.shipId,
    'lv': ship.level,
    if (luck != null && luck > 0) 'luck': luck,
    if (ship.maxHP > 0) 'hp': ship.maxHP,
    if (asw != null && asw > 0) 'asw': asw,
    if ((ship.slotEx ?? 0) != 0) 'exa': true,
    'items': items,
  };
}

/// 基地航空隊の動き (ゲームの api_action_kind) → デッキビルダー形式の mode (0 待機・1 出撃・2 防空)
int deckBuilderBaseMode(int actionKind) => switch (actionKind) {
      1 => 1,
      2 => 2,
      _ => 0,
    };

/// 編成全体。[fleets] は第1〜第4艦隊、[bases] は載せる海域の基地航空隊、[equipment] は装備の固有ID → 装備
Map<String, dynamic> deckBuilderOf({
  required int hqLevel,
  required List<({String name, List<Ship> ships})> fleets,
  int? combinedType,
  List<AirBaseData> bases = const [],
  Map<int, Equipment> equipment = const {},
}) {
  final json = <String, dynamic>{'version': 4, 'hqlv': hqLevel};
  for (var f = 0; f < fleets.length && f < 4; f++) {
    final fleet = fleets[f];
    if (fleet.ships.isEmpty) continue;
    json['f${f + 1}'] = {
      'name': fleet.name,
      if (f == 0 && (combinedType ?? 0) > 0) 't': combinedType,
      for (var s = 0; s < fleet.ships.length && s < 7; s++) 's${s + 1}': deckBuilderShip(fleet.ships[s]),
    };
  }
  final sortedBases = [...bases]..sort((a, b) => a.rid.compareTo(b.rid));
  for (var b = 0; b < sortedBases.length && b < 3; b++) {
    final base = sortedBases[b];
    final items = <String, dynamic>{};
    for (var i = 0; i < base.squadrons.length && i < 4; i++) {
      final squadron = base.squadrons[i];
      final item = squadron.slotId > 0 ? _item(equipment[squadron.slotId]) : null;
      if (item != null) items['i${i + 1}'] = item;
    }
    json['a${b + 1}'] = {'name': base.name, 'mode': deckBuilderBaseMode(base.actionKind), 'items': items};
  }
  return json;
}

/// 制空権シミュレータ (kc-web) をこの編成で開く URL
String kcWebUrlOf(Map<String, dynamic> deck) => '$kKcWebUrl?predeck=${Uri.encodeComponent(jsonEncode(deck))}';
