import 'package:conning_tower/models/feature/kancolle/data.dart';
import 'package:conning_tower/models/feature/kancolle/equipment.dart';
import 'package:conning_tower/models/feature/kancolle/gear_bonus/gear_bonus_context.dart';
import 'package:conning_tower/models/feature/kancolle/repair_timer.dart';
import 'package:conning_tower/models/feature/kancolle/ship.dart';
import 'package:conning_tower/providers/gear_bonus_provider.dart';
import 'package:flutter/cupertino.dart';

/// 持っている装備1つ (と、積んでいる艦)
class OwnedGear {
  const OwnedGear(this.item, this.ship);

  final Equipment item;
  final Ship? ship;

  int get stars => item.level ?? 0;
}

/// 持っている装備・艦の一覧 (装備の種類ごと)
class OwnedEquipmentIndex {
  OwnedEquipmentIndex._(this.byGear, this.ships, this._source);

  /// 装備の ID → 持っている分 (★の高い順)
  final Map<int, List<OwnedGear>> byGear;

  /// 持っている艦
  final List<Ship> ships;
  final Object _source;

  Set<int> get shipMasterIds => {for (final s in ships) s.shipId};

  static OwnedEquipmentIndex? _last;

  static OwnedEquipmentIndex of(KancolleData data) {
    final last = _last;
    if (last != null && identical(last._source, data.fleet)) return last;
    final equippedBy = <int, Ship>{};
    for (final ship in data.fleet.ships) {
      for (final e in [...?ship.equipment, ...?ship.exEquipment]) {
        equippedBy[e.id] = ship;
      }
    }
    final byGear = <int, List<OwnedGear>>{};
    for (final e in data.fleet.equipment.values) {
      final id = e.itemId;
      if (id == null) continue;
      (byGear[id] ??= []).add(OwnedGear(e, equippedBy[e.id]));
    }
    for (final list in byGear.values) {
      list.sort((a, b) => b.stars.compareTo(a.stars));
    }
    return _last = OwnedEquipmentIndex._(byGear, data.fleet.ships, data.fleet);
  }

  List<OwnedGear> gearsOf(int gearId) => byGear[gearId] ?? const [];
}

/// ★の内訳 (★10×2・★6・★0×5)
String starsBreakdown(Iterable<OwnedGear> gears) {
  final counts = <int, int>{};
  for (final g in gears) {
    counts[g.stars] = (counts[g.stars] ?? 0) + 1;
  }
  final keys = counts.keys.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final k in keys) '${k == 0 ? '★0' : (k >= 10 ? '★max' : '★$k')}${counts[k]! > 1 ? '×${counts[k]}' : ''}',
  ].join('・');
}

/// 所持のまとめ (所持 5・余り 2・最高★8)
String ownedSummary(List<OwnedGear> gears) {
  if (gears.isEmpty) return repairText('持っていない', 'Not owned');
  final free = gears.where((g) => g.ship == null).length;
  final best = gears.map((g) => g.stars).fold(0, (a, b) => a > b ? a : b);
  return repairText('所持${gears.length}・余り$free${best > 0 ? '・最高★$best' : ''}',
      '${gears.length} owned, $free free${best > 0 ? ', best ★$best' : ''}');
}

/// 出典の文章 (各画面の下に出す)
String gearBonusCredit() {
  final data = GearBonusLoader.data;
  final fetched = data?.fetchedAt;
  final date = fetched == null ? '' : repairText('・表の日付 $fetched', ', table of $fetched');
  final bundled = data?.bundled == true ? repairText(' (アプリに同梱した分)', ' (bundled)') : '';
  return repairText(
    '装備ボーナス・改修による効果・隠れた補正は、KC3Kai (MIT License, github.com/KC3Kai/KC3Kai) の表と計算方法を使わせてもらっています$date$bundled。'
        'KC3Kai でも確かめ切れていないものがあります。',
    'Equipment bonuses, improvement effects and gun fit use the tables and formulas of KC3Kai (MIT License)$date$bundled. Some are unverified there too.',
  );
}

/// ボーナスのデータを読み込み、変わったら作り直す
class GearBonusBuilder extends StatefulWidget {
  const GearBonusBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, GearBonusData? data) builder;

  @override
  State<GearBonusBuilder> createState() => _GearBonusBuilderState();
}

class _GearBonusBuilderState extends State<GearBonusBuilder> {
  @override
  void initState() {
    super.initState();
    // 新しければ何もしない (1日たっていたら KC3Kai から取り直す)。画面を作っている最中に知らせないよう、作り終えてから
    WidgetsBinding.instance.addPostFrameCallback((_) => GearBonusLoader.load());
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: GearBonusLoader.revision,
        builder: (context, _, __) => widget.builder(context, GearBonusLoader.data),
      );
}

/// ボーナスの計算に使うものをまとめて取る (データがまだなければ null)
GearBonusContext? gearBonusContextOf(KancolleData data, GearBonusData? bonus) {
  if (bonus == null) return null;
  return GearBonusContext.of(bonus, data.dataInfo.shipInfo, data.dataInfo.slotItemInfo);
}

/// 小さな説明の文字
TextStyle secondaryTextStyle(BuildContext context) =>
    TextStyle(fontSize: 12, color: CupertinoColors.secondaryLabel.resolveFrom(context));

/// 絞り込みのボタン (横に並ぶ。先頭は「すべて」)
class FilterChips<T> extends StatelessWidget {
  const FilterChips({super.key, required this.options, required this.selected, required this.onSelect});

  /// 値 → ボタンの文字
  final Map<T, String> options;

  /// 選んでいる値 (null = すべて)
  final T? selected;
  final ValueChanged<T?> onSelect;

  @override
  Widget build(BuildContext context) {
    Widget chip(String label, bool on, VoidCallback tap) => Padding(
          padding: const EdgeInsets.only(right: 6),
          child: CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            minSize: 28,
            color: on ? CupertinoColors.activeBlue : CupertinoColors.tertiarySystemFill,
            borderRadius: BorderRadius.circular(14),
            onPressed: tap,
            child: Text(label,
                style: TextStyle(fontSize: 13, color: on ? CupertinoColors.white : CupertinoColors.label.resolveFrom(context))),
          ),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Row(children: [
        chip(repairText('すべて', 'All'), selected == null, () => onSelect(null)),
        for (final e in options.entries) chip(e.value, selected == e.key, () => onSelect(e.key)),
      ]),
    );
  }
}

/// 検索の文字に合うか (大文字・小文字、ひらがな・カタカナを区別しない)
bool matchesSearch(String name, String query) {
  final q = _fold(query.trim());
  if (q.isEmpty) return true;
  return _fold(name).contains(q);
}

String _fold(String s) {
  final buffer = StringBuffer();
  for (final c in s.toLowerCase().runes) {
    // ひらがな → カタカナ
    buffer.writeCharCode(c >= 0x3041 && c <= 0x3096 ? c + 0x60 : c);
  }
  return buffer.toString();
}
