import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../domain/pet_collect.dart';
import '../../../services/pet_collect_ops.dart';
import '../../../tasks/task.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../empty_state.dart';
import '../toast.dart';
import '../zm5_button.dart';
import '../zm5_dropdown.dart';

/// 「灵宠采集」的专用配置正文（`TaskParamKind.custom` + `editor: 'petCollect'`）。
///
/// **横向 3 个采集位**（用户 2026-10-23）：三框并排，每框内「宠物 / 采集时间 / 采集材料」
/// 三个下拉框竖直排布；整体收到 560~620 宽，不铺大片空白。
///
/// 每个位的标题直接写当前情况（`采集位1·采集9个·剩余90分钟`），不再另起一行状态字；
/// 位下方有一个按钮，文案对齐官方客户端：**采集 / 召回 / 领取 / 再次采集**。
/// * 召回只响应用户**手动点击**；任务自动执行只领 / 再次采集，从不召回。
/// * 位上有历史记录时把宠物 / 时长 / 材料预填进字段（官方「再次采集」口径）。
/// * 宠物：只列已拥有、没在采集、也没被其他位选中的；三位互斥；
///   正在采集的置灰并注明「采集中」。
/// * 时间：按 VIP `collectGear` 只显示允许档；当前值超限时置灰并提示。
/// * 材料：下拉是 **N 行（每个大地图）× 3 列（布 / 矿 / 木）**，与官方 `Collect` 表同序；
///   只列已解锁地图的材料，宠物擅长的**类型列**标「★」。
class PetCollectEditor extends StatefulWidget {
  const PetCollectEditor({
    super.key,
    required this.ctx,
    required this.config,
    required this.onChanged,
    this.ops,
    this.refresh,
  });

  final DailyContext ctx;
  final Map<String, Object?> config;
  final ValueChanged<Map<String, Object?>> onChanged;

  /// 采集位操作（由配置对话框宿主注入）；null = 只读预览，按钮置灰。
  final PetCollectOps? ops;

  /// 全局每分钟刷新（日常页/批量页已经在跑的 `runs.trace`）。
  ///
  /// 用户 2026-10-24 拍板：弹窗**不再自己起 30 秒定时器**，跟这个刷新走；
  /// 代价是「到点可领」的按钮最多晚一分钟翻转。null = 不刷新（测试 / 只读预览）。
  final Listenable? refresh;

  @override
  State<PetCollectEditor> createState() => _PetCollectEditorState();
}

class _PetCollectEditorState extends State<PetCollectEditor> {
  static const int _maxRows = 3;

  late List<PetCollectRow> _rows;
  Map<String, Object?>? _lastSent;

  /// 正在发包的位（按钮显示「处理中」并防重复点击）。
  final Set<int> _busy = <int>{};

  @override
  void initState() {
    super.initState();
    _rows = _draftRows(widget.config);
    // 跟随全局每分钟刷新重算「剩余分钟 / 到点可领」，不再自己起 30 秒定时器。
    widget.refresh?.addListener(_onRefresh);
    // 打开就把「当前采集情况 / 上次配置」写回对话框：这样点确定或直接运行
    // 都沿用这份配置，不用每次重新选（对齐官方客户端的「再次采集」）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final json = petCollectConfigJson(_rows);
      _lastSent = json;
      widget.onChanged(json);
    });
  }

  @override
  void dispose() {
    widget.refresh?.removeListener(_onRefresh);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant PetCollectEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.refresh, widget.refresh)) {
      oldWidget.refresh?.removeListener(_onRefresh);
      widget.refresh?.addListener(_onRefresh);
    }
    // 自己 emit 出去的 Map 不再回灌（否则会重置本地草稿）。
    if (!identical(widget.config, _lastSent)) {
      _rows = _draftRows(widget.config);
    }
  }

  void _onRefresh() {
    if (mounted) setState(() {});
  }

  /// 读到的最新存档：优先会话镜像（对话框里操作后能立刻看到），
  /// 没有镜像时退回打开对话框时的快照。
  Object? get _rawInfo => widget.ops?.info ?? widget.ctx.rawInfo;

  /// 3 个采集位的当前实际情况。
  List<PetCollectSlot> get _slots => petCollectSlots(_rawInfo);

  /// 当前服务器时间（优先会话镜像；没有就用打开对话框时那份）。
  int get _nowMs => (widget.ops?.serverTime ?? widget.ctx.serverTime)
      .millisecondsSinceEpoch;

  List<PetCollectRow> _draftRows(Map<String, Object?> config) {
    final rows = <PetCollectRow>[
      for (var i = 0; i < _maxRows; i++)
        PetCollectRow(pos: i, pet: '', gear: 0, collectId: 0),
    ];
    // 配置按位存放；旧配置没 pos 时 `petCollectRowsOf` 已按下标补齐。
    for (final r in petCollectRowsOf(config)) {
      if (r.pos >= 0 && r.pos < _maxRows) rows[r.pos] = r;
    }
    // 某位还没配置 → 用这一位当前的采集记录补上（官方「再次采集」的口径）：
    // 正在采集的显示当前宠物 / 材料 / 时长，已领取的也能一键沿用。
    final slots = petCollectSlots(_rawInfo);
    for (var i = 0; i < _maxRows && i < slots.length; i++) {
      if (rows[i].isTouched) continue;
      final s = slots[i];
      if (s.collectId > 0) {
        rows[i] = PetCollectRow(
          pos: i,
          pet: s.petEntityId,
          gear: s.gear,
          collectId: s.collectId,
        );
      }
    }
    return rows;
  }

  List<PetCollectPet> get _pets => petCollectPets(_rawInfo);

  List<PetCollectMaterial> get _materials => petCollectMaterials(
        collectTable: widget.ctx.tables?.call('Collect'),
        dungeonTable: widget.ctx.tables?.call('Dungeon'),
        passedLevels: widget.ctx.passedLevels,
      );

  Object? get _petTable => widget.ctx.tables?.call('Pet');

  int get _maxGear =>
      petCollectVipGear(widget.ctx.tables?.call('VIP'), widget.ctx.vipLevel);

  void _setRow(int index, PetCollectRow row) {
    setState(() => _rows[index] = row);
    final json = petCollectConfigJson(_rows);
    _lastSent = json;
    widget.onChanged(json);
  }

  @override
  Widget build(BuildContext context) {
    final pets = _pets;
    final materials = _materials;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (pets.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: EmptyState(
                message: '没有可采集的宠物\n先获得一只灵宠再来配置',
                icon: Icons.pets_outlined,
              ),
            )
          else
            // 三个框等高、左右边缘对齐（某一格多一行提示时也不歪）。
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (var i = 0; i < _maxRows; i++) ...<Widget>[
                    if (i > 0) const SizedBox(width: Gaps.sm),
                    Expanded(
                      child: _slotBox(context, i, pets, materials),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// 一个采集位：标题（含当前情况）+ 三个竖向字段（宠物 / 时间 / 材料）+ 操作按钮。
  Widget _slotBox(
    BuildContext context,
    int index,
    List<PetCollectPet> pets,
    List<PetCollectMaterial> materials,
  ) {
    final row = _rows[index];
    final note = _rowNote(index, row, pets, materials);
    final slot = index < _slots.length ? _slots[index] : null;
    final active = slot != null && slot.active;
    return Container(
      key: ValueKey<String>('pet-collect-slot-$index'),
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(Radii.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            _slotHeader(index, row, pets, materials),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: Zm5Text.caption,
              fontWeight: FontWeight.w500,
              color: active
                  ? Theme.of(context).colorScheme.onSurface
                  : context.zc.muted,
            ),
          ),
          const SizedBox(height: Gaps.xs + 1),
          _petSelect(context, index, row, pets, materials),
          const SizedBox(height: Gaps.xs),
          _gearSelect(context, index, row),
          const SizedBox(height: Gaps.xs),
          _materialSelect(context, index, row, materials, pets),
          if (note != null) ...<Widget>[
            const SizedBox(height: 3),
            Text(
              note.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: Zm5Text.captionSm,
                color: note.danger ? context.zc.danger : context.zc.warn,
              ),
            ),
          ],
          const SizedBox(height: Gaps.xs + 1),
          _slotAction(context, index, row, note),
        ],
      ),
    );
  }

  Widget _petSelect(
    BuildContext context,
    int index,
    PetCollectRow row,
    List<PetCollectPet> pets,
    List<PetCollectMaterial> materials,
  ) {
    final usedByOther = <String>{
      for (var i = 0; i < _rows.length; i++)
        if (i != index && _rows[i].pet.isNotEmpty) _rows[i].pet,
    };
    final items = <Zm5Option<String>>[
      const Zm5Option<String>('', '不选'),
    ];
    for (final p in pets) {
      if (usedByOther.contains(p.entityId)) continue;
      items.add(
        Zm5Option<String>(
          p.entityId,
          '${_petLabel(p)}${p.collecting ? ' · 采集中' : ''}',
          enabled: !p.collecting,
        ),
      );
    }
    if (row.pet.isNotEmpty && !items.any((o) => o.value == row.pet)) {
      final p = petCollectPetOf(pets, row.pet);
      final used = usedByOther.contains(row.pet);
      items.add(
        Zm5Option<String>(
          row.pet,
          p == null
              ? '已失效的宠物'
              : used
                  ? '${_petLabel(p)} · 其他位已选'
                  : '${_petLabel(p)} · 已失效',
          enabled: false,
        ),
      );
    }
    return Zm5Select<String>(
      key: ValueKey<String>('pet-collect-row-$index-pet'),
      value: row.pet,
      items: items,
      hint: '选择宠物',
      onChanged: (v) => _setRow(
        index,
        _rowWithPet(index, row, v, pets, materials),
      ),
    );
  }

  /// 换宠物后**自动带上默认值**（用户 2026-10-23）：
  /// 采集时间 = 当前 VIP 允许的最长档；材料 = 已解锁材料里**最新一张图**的材料
  /// （同一张图优先这只宠物擅长的类型）。这样选完宠物就能直接点「采集」。
  PetCollectRow _rowWithPet(
    int index,
    PetCollectRow row,
    String entityId,
    List<PetCollectPet> pets,
    List<PetCollectMaterial> materials,
  ) {
    if (entityId.isEmpty || entityId == row.pet) {
      // 清空宠物 / 重选同一只 → 不动时间与材料（别把用户手选的覆盖掉）。
      return PetCollectRow(
        pos: index,
        pet: entityId,
        gear: row.gear,
        collectId: row.collectId,
      );
    }
    final pet = petCollectPetOf(pets, entityId);
    return PetCollectRow(
      pos: index,
      pet: entityId,
      gear: _maxGear,
      collectId: pet == null ? 0 : _newestMaterialKey(materials, pet),
    );
  }

  /// 「最新材料」：材料表按官方 `order` 升序，**第一张图就是最新解锁的图**；
  /// 同一张图有多个材料时，优先选宠物擅长的类型，没有擅长的取第一个。
  int _newestMaterialKey(
    List<PetCollectMaterial> materials,
    PetCollectPet pet,
  ) {
    if (materials.isEmpty) return 0;
    final newestMap = materials.first.dungeonId;
    final good = petCollectGoodOf(_petTable, pet.configId);
    int? first;
    for (final m in materials) {
      if (m.dungeonId != newestMap) continue;
      first ??= m.key;
      if (good != 0 && m.propType == good) return m.key;
    }
    return first ?? materials.first.key;
  }

  Widget _gearSelect(BuildContext context, int index, PetCollectRow row) {
    final maxGear = _maxGear;
    final items = <Zm5Option<int>>[];
    for (var g = 0; g < kPetCollectHours.length; g++) {
      if (g <= maxGear) {
        items.add(Zm5Option<int>(g, kPetCollectGearLabels[g]));
      } else if (g == row.gear) {
        // 当前值超限（换账号 / VIP 降级）→ 置灰并提示，别把配置悄悄改掉。
        items.add(
          Zm5Option<int>(
            g,
            '${kPetCollectGearLabels[g]}（VIP 不足）',
            enabled: false,
          ),
        );
      }
    }
    return Zm5Select<int>(
      key: ValueKey<String>('pet-collect-row-$index-gear'),
      value: row.gear,
      items: items,
      hint: '选择时间',
      onChanged: (v) => _setRow(
        index,
        PetCollectRow(pos: index, pet: row.pet, gear: v, collectId: row.collectId),
      ),
    );
  }

  Widget _materialSelect(
    BuildContext context,
    int index,
    PetCollectRow row,
    List<PetCollectMaterial> materials,
    List<PetCollectPet> pets,
  ) {
    final pet = petCollectPetOf(pets, row.pet);
    final good = pet == null
        ? 0
        : petCollectGoodOf(_petTable, pet.configId);
    return _MaterialPicker(
      key: ValueKey<String>('pet-collect-row-$index-material'),
      value: row.collectId,
      materials: materials,
      goodType: good,
      onChanged: (v) => _setRow(
        index,
        PetCollectRow(pos: index, pet: row.pet, gear: row.gear, collectId: v),
      ),
    );
  }

  /// 采集位标题（用户 2026-10-23 的格式）：
  /// `采集位1·采集9个·剩余90分钟` / `·可领取` / `·已领取` / `·未开始` / `·未选完`。
  String _slotHeader(
    int index,
    PetCollectRow row,
    List<PetCollectPet> pets,
    List<PetCollectMaterial> materials,
  ) {
    final head = '采集位${index + 1}';
    final slot = index < _slots.length ? _slots[index] : null;
    final now = _nowMs;
    if (slot != null && slot.active) {
      final count = slot.outputCount > 0 ? '采集${slot.outputCount}个' : '采集中';
      if (slot.claimable(now)) return '$head·$count·可领取';
      return '$head·$count·剩余${petCollectRemainMinutes(slot, now)}分钟';
    }
    if (slot != null && slot.collectId > 0 && slot.reward != 0) {
      final count = slot.outputCount > 0 ? '采集${slot.outputCount}个·' : '';
      return '$head·$count已领取';
    }
    if (row.isComplete) {
      final output = petCollectOutputOf(
        materials: materials,
        pets: pets,
        row: row,
        petTable: _petTable,
      );
      return output == null ? '$head·未开始' : '$head·采集$output个·未开始';
    }
    return head;
  }

  /// 位下方的操作按钮 —— 文案对齐官方：
  /// 空位 = 采集（`btn_add`）、采集中 = 召回（`btn_return`）、到点 = 领取（`btn_get`）、
  /// 已领取 = 再次采集（`btn_reGo`）。
  Widget _slotAction(
    BuildContext context,
    int index,
    PetCollectRow row,
    ({String label, bool danger})? note,
  ) {
    final slot = index < _slots.length ? _slots[index] : null;
    final now = _nowMs;
    final busy = _busy.contains(index);
    final claimable = slot != null && slot.active && slot.claimable(now);
    final String label;
    if (slot != null && slot.active) {
      label = claimable ? '领取' : '召回';
    } else if (slot != null && slot.collectId > 0 && slot.reward != 0) {
      label = '再次采集';
    } else {
      label = '采集';
    }
    final canStart = row.isComplete && !(note?.danger ?? false);
    final ops = widget.ops;
    Future<PetCollectOpResult> Function()? action;
    if (ops != null) {
      if (slot != null && slot.active) {
        action = () async {
          // 点下去这一刻**再判一次**：对话框开着的时候到点了，就改成领取，
          // 避免把已结束的采集「召回」掉、白丢奖励。
          final live = index < _slots.length ? _slots[index] : null;
          if (live == null || !live.active) {
            return const PetCollectOpResult(ok: false, message: '这一位已经不在采集');
          }
          if (live.claimable(_nowMs)) return ops.claim(live.pos);
          return ops.recall(live.pos);
        };
      } else if (canStart) {
        action = () => ops.collect(
              pos: index,
              collectId: row.collectId,
              entityId: row.pet,
              gear: row.gear,
            );
      }
    }
    final act = action;
    return SizedBox(
      width: double.infinity,
      height: 26,
      child: Zm5Button(
        key: ValueKey<String>('pet-collect-action-$index'),
        label: busy ? '处理中' : label,
        kind: Zm5ButtonKind.ghost,
        height: 26,
        onPressed: act == null || busy ? null : () => _runAction(index, act),
      ),
    );
  }

  /// 点按钮 → 发一条官方路由 → 成功后**重读会话镜像**（标题 / 按钮立刻变）。
  Future<void> _runAction(
    int index,
    Future<PetCollectOpResult> Function() action,
  ) async {
    if (_busy.contains(index)) return;
    setState(() => _busy.add(index));
    PetCollectOpResult result;
    try {
      result = await action();
    } on Object catch (e) {
      result = PetCollectOpResult(ok: false, message: '$e');
    }
    if (!mounted) return;
    // 镜像已由 `PetCollectOps` 写回；这里 setState 让 `_slots` 重新现算。
    setState(() => _busy.remove(index));
    showTopToast(
      context,
      result.message.isEmpty ? (result.ok ? '操作成功' : '操作失败') : result.message,
      danger: !result.ok,
    );
  }

  /// 行下提示（第一条成立的）：重复 / 采集中 / 未解锁 / 超 VIP。
  ({String label, bool danger})? _rowNote(
    int index,
    PetCollectRow row,
    List<PetCollectPet> pets,
    List<PetCollectMaterial> materials,
  ) {
    if (!row.isTouched) return null;
    if (!row.isComplete) return null;
    for (var i = 0; i < index; i++) {
      if (_rows[i].pet == row.pet && _rows[i].pet.isNotEmpty) {
        return (label: '宠物不能重复', danger: true);
      }
    }
    final pet = petCollectPetOf(pets, row.pet);
    if (pet == null) return (label: '宠物不在背包里', danger: true);
    final slots = _slots;
    final slot = index < slots.length ? slots[index] : null;
    final collectingHere =
        slot != null && slot.active && slot.petEntityId == pet.entityId;
    if (pet.collecting && !collectingHere) {
      return (label: '宠物正在采集', danger: true);
    }
    if (petCollectMaterialOf(materials, row.collectId) == null) {
      return (label: '材料还没解锁', danger: true);
    }
    if (row.gear > _maxGear) {
      return (label: '时长超出 VIP 上限', danger: true);
    }
    return null;
  }

  String _petLabel(PetCollectPet p) {
    final name = p.name.isNotEmpty ? p.name : '宠物';
    return '$name Lv.${p.level}';
  }
}

/// 材料下拉：**每行一个大地图、每列一种材料类型**（与官方 `Collect` 表的结构一致）。
///
/// 行序 = `Collect.order` 升序（官方 `CollectSelectPropView.as:46-57` 的展示顺序：
/// 越靠后的主线图排得越前）；列固定为 **布 → 矿 → 木**（同一张图内的 `order`）。
/// 只列已解锁地图的材料；宠物擅长的**类型列**在列头标「★」。
/// 只有一种材料的图（如地图 1 只有木）其余列留空。
class _MaterialPicker extends StatelessWidget {
  const _MaterialPicker({
    super.key,
    required this.value,
    required this.materials,
    required this.goodType,
    required this.onChanged,
  });

  final int value;
  final List<PetCollectMaterial> materials;
  final int goodType;
  final ValueChanged<int> onChanged;

  static const double _maxPopupWidth = 620;

  /// 行首「地图名」那一列的宽度（四个汉字以内够用，超出省略）。
  static const double _mapWidth = 58;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final current = petCollectMaterialOf(materials, value);
    final columns = _columns();
    final screen = MediaQuery.sizeOf(context).width;
    final width = math.min(_maxPopupWidth, math.max(320.0, screen - 48));
    return PopupMenuButton<int>(
      tooltip: '',
      position: PopupMenuPosition.under,
      offset: const Offset(0, 4),
      color: scheme.surface,
      elevation: 2,
      constraints: BoxConstraints.tightFor(width: width),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.field),
        side: BorderSide(color: Theme.of(context).dividerColor),
      ),
      onSelected: onChanged,
      itemBuilder: (context) => <PopupMenuEntry<int>>[
        PopupMenuItem<int>(
          value: 0,
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            '不选',
            style: TextStyle(fontSize: Zm5Text.caption),
          ),
        ),
        _header(context, columns),
        for (final row in _mapRows()) _rowEntry(context, row, columns),
      ],
      child: _field(context, current),
    );
  }

  /// 列顺序：布 → 矿 → 木；已解锁材料里没出现的类型不占列
  /// （以后新增的类型补在后面，别让材料凭空消失）。
  List<int> _columns() {
    final out = <int>[
      for (final t in kPetCollectTypeColumns)
        if (materials.any((m) => m.propType == t)) t,
    ];
    final extra = <int>{
      for (final m in materials)
        if (!out.contains(m.propType)) m.propType,
    }.toList()
      ..sort();
    return <int>[...out, ...extra];
  }

  /// 每个大地图一行（`Collect` 表每图每类型只有一行；真重复时保留先出现的）。
  List<_MapMaterials> _mapRows() {
    final byMap = <int, _MapMaterials>{};
    for (final m in materials) {
      final row = byMap.putIfAbsent(
        m.dungeonId,
        () => _MapMaterials(m.dungeonId, m.mapName),
      );
      row.byType.putIfAbsent(m.propType, () => m);
    }
    return byMap.values.toList(growable: false);
  }

  /// 列头：类型名；宠物擅长的类型标 ★（整列标出来）。
  PopupMenuEntry<int> _header(BuildContext context, List<int> columns) {
    return PopupMenuItem<int>(
      enabled: false,
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: <Widget>[
          const SizedBox(width: _mapWidth),
          const SizedBox(width: Gaps.xs),
          for (var i = 0; i < columns.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: Gaps.xs),
            Expanded(
              child: Text(
                '${kPetCollectTypeNames[columns[i]] ?? '其他'}'
                '${goodType == columns[i] ? ' ★' : ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: Zm5Text.captionSm,
                  fontWeight: FontWeight.w500,
                  color: goodType == columns[i]
                      ? context.zc.info
                      : context.zc.muted,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 一行：地图名 + 各类型的材料格（缺列留空）。
  PopupMenuEntry<int> _rowEntry(
    BuildContext context,
    _MapMaterials row,
    List<int> columns,
  ) {
    return PopupMenuItem<int>(
      enabled: false,
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: _mapWidth,
            child: Text(
              row.mapName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: Zm5Text.micro,
                color: context.zc.muted,
              ),
            ),
          ),
          const SizedBox(width: Gaps.xs),
          for (var i = 0; i < columns.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: Gaps.xs),
            Expanded(child: _cell(row.byType[columns[i]])),
          ],
        ],
      ),
    );
  }

  Widget _cell(PetCollectMaterial? material) {
    if (material == null) return const SizedBox.shrink();
    return _MaterialCell(
      material: material,
      selected: material.key == value,
    );
  }

  Widget _field(BuildContext context, PetCollectMaterial? current) {
    final scheme = Theme.of(context).colorScheme;
    final star = current != null && goodType != 0 && goodType == current.propType;
    return Container(
      padding: const EdgeInsets.only(left: 10, right: 6),
      constraints: const BoxConstraints(minHeight: 32),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(Radii.field),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              current == null ? '选择材料' : '${star ? '★ ' : ''}${current.name}',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: Zm5Text.body,
                color: current == null ? context.zc.muted : scheme.onSurface,
              ),
            ),
          ),
          const SizedBox(width: Gaps.xs),
          Icon(Icons.expand_more, size: 18, color: context.zc.muted),
        ],
      ),
    );
  }
}

/// 材料下拉里的一行：一张大地图 + 该图各类型的材料。
class _MapMaterials {
  _MapMaterials(this.dungeonId, this.mapName);

  final int dungeonId;
  final String mapName;
  final Map<int, PetCollectMaterial> byType = <int, PetCollectMaterial>{};
}

/// 材料格子（地图行 × 类型列里的一格）：材料名，点击即选中。
class _MaterialCell extends StatelessWidget {
  const _MaterialCell({
    required this.material,
    required this.selected,
  });

  final PetCollectMaterial material;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: '${material.mapName} · ${material.name}',
      waitDuration: const Duration(milliseconds: 400),
      child: InkWell(
        key: ValueKey<String>('pet-collect-material-${material.key}'),
        onTap: () => Navigator.of(context).pop<int>(material.key),
        borderRadius: BorderRadius.circular(Radii.chip),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: selected
                ? context.zc.info.withValues(alpha: 0.14)
                : scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(Radii.chip),
            border: Border.all(
              color: selected ? context.zc.info : Colors.transparent,
            ),
          ),
          child: Text(
            material.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: Zm5Text.captionSm,
              color: selected ? context.zc.info : scheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}
