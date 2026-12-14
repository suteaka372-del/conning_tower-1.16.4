import 'package:conning_tower/helper.dart';
import 'package:conning_tower/main.dart';
import 'package:conning_tower/models/feature/kancolle/gear_bonus/gear_bonus_engine.dart';
import 'package:conning_tower/models/feature/kancolle/gear_bonus/gear_fit.dart';
import 'package:conning_tower/models/feature/kancolle/repair_timer.dart';
import 'package:conning_tower/models/feature/kancolle/ship.dart';
import 'package:conning_tower/providers/dashboard_tab_provider.dart';
import 'package:conning_tower/utils/local_navigator.dart';
import 'package:conning_tower/widgets/components/edge_insets_constants.dart';
import 'package:conning_tower/widgets/equipment/equipment_common.dart';
import 'package:conning_tower/widgets/equipment/equipment_detail_page.dart';
import 'package:conning_tower/widgets/equipment/ship_bonus_view.dart';
import 'package:conning_tower/widgets/kancolle_item_improve_viewer.dart';
import 'package:conning_tower/widgets/kancolle_quest_detail_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 「装備」タブ: 所持 / 装→艦 / 艦→装 / 改修
class EquipmentPage extends ConsumerStatefulWidget {
  const EquipmentPage({super.key});

  @override
  ConsumerState<EquipmentPage> createState() => _EquipmentPageState();
}

class _EquipmentPageState extends ConsumerState<EquipmentPage> with AutomaticKeepAliveClientMixin {
  static const _modeKey = 'equip_mode';

  /// 0 = 所持、1 = 装→艦、2 = 艦→装、3 = 改修
  int _mode = 0;

  @override
  void initState() {
    super.initState();
    try {
      _mode = (localStorage.getInt(_modeKey) ?? 0).clamp(0, 3);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Padding(
      padding: tabContentMargin,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10.0),
        child: LocalNavigatorBuilder(builder: (context) {
          return _EquipmentHome(
            mode: () => _mode,
            onMode: (v) {
              setState(() => _mode = v);
              try {
                localStorage.setInt(_modeKey, v);
              } catch (_) {}
            },
          );
        }),
      ),
    );
  }

  @override
  bool get wantKeepAlive => true;
}

/// タブの中身 (LocalNavigatorBuilder の中は最初の作り方を覚えているので、今の値は関数で読む)
class _EquipmentHome extends StatefulWidget {
  const _EquipmentHome({required this.mode, required this.onMode});

  final int Function() mode;
  final ValueChanged<int> onMode;

  @override
  State<_EquipmentHome> createState() => _EquipmentHomeState();
}

class _EquipmentHomeState extends State<_EquipmentHome> {
  @override
  Widget build(BuildContext context) {
    final mode = widget.mode();
    return CupertinoPageScaffold(
      backgroundColor: CupertinoColors.systemGroupedBackground.resolveFrom(context),
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: SizedBox(
                width: double.infinity,
                child: CupertinoSlidingSegmentedControl<int>(
                  groupValue: mode,
                  children: {
                    0: Text(repairText('所持', 'Owned')),
                    1: Text(repairText('装→艦', 'Gear→Ship')),
                    2: Text(repairText('艦→装', 'Ship→Gear')),
                    3: Text(repairText('改修', 'Improve')),
                  },
                  onValueChanged: (v) {
                    if (v == null) return;
                    widget.onMode(v);
                    setState(() {});
                  },
                ),
              ),
            ),
            Expanded(
              child: switch (mode) {
                1 => const GearToShipView(),
                2 => const ShipToGearView(),
                3 => const KancolleItemImproveViewer(),
                _ => const OwnedEquipmentView(),
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// 種類の絞り込み (横に並ぶボタン)
class _TypeChips extends StatelessWidget {
  const _TypeChips({required this.types, required this.selected, required this.onSelect});

  final Map<int, String> types;
  final int? selected;
  final ValueChanged<int?> onSelect;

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
        for (final e in types.entries) chip(e.value, selected == e.key, () => onSelect(e.key)),
      ]),
    );
  }
}

/// 検索の欄
class _Search extends StatelessWidget {
  const _Search({required this.onChanged, this.placeholder});

  final ValueChanged<String> onChanged;
  final String? placeholder;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: CupertinoSearchTextField(placeholder: placeholder ?? repairText('名前で探す', 'Search by name'), onChanged: onChanged),
      );
}

/// 所持: 持っている装備と個数 (検索・種類で絞り込み)
class OwnedEquipmentView extends ConsumerStatefulWidget {
  const OwnedEquipmentView({super.key});

  @override
  ConsumerState<OwnedEquipmentView> createState() => _OwnedEquipmentViewState();
}

class _OwnedEquipmentViewState extends ConsumerState<OwnedEquipmentView> {
  String _query = '';
  int? _type;

  @override
  Widget build(BuildContext context) {
    final data = watchKancolleData(ref, context);
    final owned = OwnedEquipmentIndex.of(data);
    final masters = data.dataInfo.slotItemInfo;
    final typeNames = data.dataInfo.equipmentTypeNameMap ?? const <int, String>{};
    final secondary = secondaryTextStyle(context);
    final ids = owned.byGear.keys.where((id) => masters?[id] != null).toList()
      ..sort((a, b) {
        final ta = masters![a]!.apiType[2], tb = masters[b]!.apiType[2];
        return ta != tb ? ta.compareTo(tb) : masters[a]!.apiSortno.compareTo(masters[b]!.apiSortno);
      });
    final types = <int, String>{
      for (final id in ids) masters![id]!.apiType[2]: typeNames[masters[id]!.apiType[2]] ?? '${masters[id]!.apiType[2]}',
    };
    final shown = [
      for (final id in ids)
        if ((_type == null || masters![id]!.apiType[2] == _type) && matchesSearch(masters![id]!.apiName, _query)) id,
    ];
    final total = owned.byGear.values.fold(0, (sum, list) => sum + list.length);
    return Column(
      children: [
        _Search(onChanged: (v) => setState(() => _query = v)),
        _TypeChips(types: types, selected: _type, onSelect: (v) => setState(() => _type = v)),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(repairText('${shown.length}種 (全部で$total個)', '${shown.length} kinds ($total in all)'), style: secondary),
          ),
        ),
        Expanded(
          child: ids.isEmpty
              ? Center(child: Text(repairText('ゲームを起動すると表示されます', 'Start the game to see this'), style: secondary))
              : CupertinoScrollbar(
                  child: ListView.builder(
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: shown.length,
                    itemBuilder: (context, i) {
                      final id = shown[i];
                      final gears = owned.gearsOf(id);
                      return CupertinoListTile(
                        title: Text(masters![id]!.apiName, style: const TextStyle(fontSize: 14)),
                        subtitle: Text('${ownedSummary(gears)}\n${starsBreakdown(gears)}', maxLines: 3),
                        trailing: const CupertinoListTileChevron(),
                        onTap: () => navigatorToCupertino(context, EquipmentDetailPage(gearId: id)),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

/// 装→艦: 装備の一覧 (ボーナス・補正のある装備)。タップで装備のページ
class GearToShipView extends ConsumerStatefulWidget {
  const GearToShipView({super.key});

  @override
  ConsumerState<GearToShipView> createState() => _GearToShipViewState();
}

class _GearToShipViewState extends ConsumerState<GearToShipView> {
  String _query = '';
  int? _type;

  /// 持っている装備だけ
  bool _ownedOnly = true;

  @override
  Widget build(BuildContext context) {
    final data = watchKancolleData(ref, context);
    final typeNames = data.dataInfo.equipmentTypeNameMap ?? const <int, String>{};
    return GearBonusBuilder(builder: (context, bonus) {
      final ctx = gearBonusContextOf(data, bonus);
      final secondary = secondaryTextStyle(context);
      if (ctx == null || ctx.gearMasters.isEmpty) {
        return Center(child: Text(repairText('ゲームを起動すると表示されます', 'Start the game to see this'), style: secondary));
      }
      final owned = OwnedEquipmentIndex.of(data);
      bool hasBonus(BonusGearMaster g) => gearHasBonusEntry(ctx.bonus.table, g);
      bool hasFit(BonusGearMaster g) => fitNotesForGear(g.id).isNotEmpty || battleshipGunFitsForGear(ctx.bonus.gunfit, g.id).isNotEmpty;
      final candidates = [
        for (final g in ctx.gearMasters.values)
          if ((!_ownedOnly || owned.byGear.containsKey(g.id)) && (hasBonus(g) || hasFit(g))) g,
      ]..sort((a, b) => a.type2 != b.type2 ? a.type2.compareTo(b.type2) : a.id.compareTo(b.id));
      final types = <int, String>{for (final g in candidates) g.type2: typeNames[g.type2] ?? '${g.type2}'};
      final shown = [
        for (final g in candidates)
          if ((_type == null || g.type2 == _type) && matchesSearch(g.name, _query)) g,
      ];
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<bool>(
                groupValue: _ownedOnly,
                children: {
                  true: Text(repairText('持っている装備', 'Owned')),
                  false: Text(repairText('全部の装備', 'All')),
                },
                onValueChanged: (v) => setState(() => _ownedOnly = v ?? true),
              ),
            ),
          ),
          _Search(onChanged: (v) => setState(() => _query = v)),
          _TypeChips(types: types, selected: _type, onSelect: (v) => setState(() => _type = v)),
          Expanded(
            child: CupertinoScrollbar(
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: 24),
                itemCount: shown.length + 1,
                itemBuilder: (context, i) {
                  if (i == shown.length) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Text(
                          '${repairText('装備ボーナスか隠れた補正のある装備だけを並べています。', 'Only equipment with bonuses or fit is listed. ')}${gearBonusCredit()}',
                          style: secondary),
                    );
                  }
                  final g = shown[i];
                  final tags = [
                    if (hasBonus(g)) repairText('装備ボーナス', 'bonus'),
                    if (hasFit(g)) repairText('隠れた補正', 'fit'),
                  ].join('・');
                  return CupertinoListTile(
                    title: Text(g.name, style: const TextStyle(fontSize: 14)),
                    subtitle: Text('$tags\n${ownedSummary(owned.gearsOf(g.id))}', maxLines: 2),
                    trailing: const CupertinoListTileChevron(),
                    onTap: () => navigatorToCupertino(context, EquipmentDetailPage(gearId: g.id)),
                  );
                },
              ),
            ),
          ),
        ],
      );
    });
  }
}

/// 艦→装: 艦娘を選ぶと、ボーナスが付く装備と隠れた補正
class ShipToGearView extends ConsumerStatefulWidget {
  const ShipToGearView({super.key});

  @override
  ConsumerState<ShipToGearView> createState() => _ShipToGearViewState();
}

class _ShipToGearViewState extends ConsumerState<ShipToGearView> {
  static const _shipKey = 'equip_ship';
  static const _uidKey = 'equip_ship_uid';

  int? _shipMasterId;
  int? _shipUid;
  String _query = '';

  /// 検索で持っている艦娘だけを出す
  bool _ownedOnly = true;

  @override
  void initState() {
    super.initState();
    try {
      _shipMasterId = localStorage.getInt(_shipKey);
      _shipUid = localStorage.getInt(_uidKey);
    } catch (_) {}
  }

  void _select(int masterId, {int? uid}) {
    setState(() {
      _shipMasterId = masterId;
      _shipUid = uid;
      _query = '';
    });
    try {
      localStorage.setInt(_shipKey, masterId);
      if (uid == null) {
        localStorage.remove(_uidKey);
      } else {
        localStorage.setInt(_uidKey, uid);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final data = watchKancolleData(ref, context);
    final secondary = secondaryTextStyle(context);
    final ships = data.fleet.ships;
    Ship? selectedShip;
    if (_shipUid != null) {
      for (final s in ships) {
        if (s.uid == _shipUid) selectedShip = s;
      }
    }
    final masterId = selectedShip?.shipId ?? _shipMasterId;
    final shipInfo = data.dataInfo.shipInfo;

    // 検索の結果
    final results = <(int masterId, int? uid, String label)>[];
    if (_query.trim().isNotEmpty) {
      if (_ownedOnly) {
        for (final s in ships) {
          if (matchesSearch(s.name ?? '', _query)) results.add((s.shipId, s.uid, '${s.name} Lv${s.level}'));
        }
        results.sort((a, b) => a.$3.compareTo(b.$3));
      } else {
        for (final m in (shipInfo ?? const {}).values) {
          if (ShipForms.isRegularShipId(m.apiId) && matchesSearch(m.apiName, _query)) results.add((m.apiId, null, m.apiName));
        }
      }
    }

    return CupertinoScrollbar(
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          // 第1〜第4艦隊からすぐ選ぶ
          for (final (i, squad) in data.squads.take(4).indexed)
            if (squad.ships.isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                child: Row(children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Text(repairText('第${i + 1}', '#${i + 1}'), style: secondary),
                  ),
                  for (final s in squad.ships)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: CupertinoButton(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        minSize: 28,
                        color: s.uid == _shipUid ? CupertinoColors.activeBlue : CupertinoColors.tertiarySystemFill,
                        borderRadius: BorderRadius.circular(14),
                        onPressed: () => _select(s.shipId, uid: s.uid),
                        child: Text(s.name ?? '',
                            style: TextStyle(
                                fontSize: 13,
                                color: s.uid == _shipUid ? CupertinoColors.white : CupertinoColors.label.resolveFrom(context))),
                      ),
                    ),
                ]),
              ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: CupertinoSlidingSegmentedControl<bool>(
              groupValue: _ownedOnly,
              children: {
                true: Text(repairText('持っている艦娘', 'My ships')),
                false: Text(repairText('全艦娘', 'All ships')),
              },
              onValueChanged: (v) => setState(() => _ownedOnly = v ?? true),
            ),
          ),
          _Search(onChanged: (v) => setState(() => _query = v), placeholder: repairText('艦娘の名前で探す', 'Search ships')),
          if (results.isNotEmpty)
            QuestDetailSection(
              title: repairText('見つかった艦娘 (${results.length})', 'Ships found (${results.length})'),
              children: [
                for (final r in results.take(50))
                  CupertinoListTile(
                    title: Text(r.$3, style: const TextStyle(fontSize: 14)),
                    trailing: const CupertinoListTileChevron(),
                    onTap: () => _select(r.$1, uid: r.$2),
                  ),
              ],
            ),
          if (masterId == null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(repairText('艦娘を選んでください', 'Choose a ship'), style: secondary),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                selectedShip != null
                    ? '${selectedShip.name} Lv${selectedShip.level}'
                    : (shipInfo?[masterId]?.apiName ?? '#$masterId'),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
            ),
            ShipBonusList(key: ValueKey(masterId), shipMasterId: masterId, ownedShip: selectedShip),
          ],
        ],
      ),
    );
  }
}

/// 艦娘の詳細画面に置く「この艦娘に付く装備ボーナス」
class ShipBonusTile extends StatelessWidget {
  const ShipBonusTile({super.key, required this.ship});

  final Ship ship;

  @override
  Widget build(BuildContext context) => CupertinoListSection.insetGrouped(
        children: [
          CupertinoListTile(
            title: Text(repairText('この艦娘に付く装備ボーナス', 'Equipment bonuses for this ship')),
            subtitle: Text(repairText('装備ボーナス・隠れた補正 (装備タブの「艦→装」と同じ)', 'Bonuses and hidden fit')),
            trailing: const CupertinoListTileChevron(),
            onTap: () => navigatorToCupertino(context, ShipBonusPage(ship: ship)),
          ),
        ],
      );
}

