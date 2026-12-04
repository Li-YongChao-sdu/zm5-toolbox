import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../bootstrap.dart';
import '../../domain/account.dart';
import '../../domain/river_rob.dart';
import '../../services/boss_model_run.dart';
import '../../services/competition_run.dart';
import '../../services/elite_stone_run.dart';
import '../../services/halo_solo_run.dart';
import '../../services/rebirth_trial_run.dart';
import '../../services/relic_treasure_run.dart';
import '../../services/tongtian_river.dart';
import '../../services/toolbox_extra_ops.dart';
import '../../services/toolbox_session.dart';
import '../tokens.dart';
import '../widgets/dialogs.dart';
import '../widgets/empty_state.dart';
import '../widgets/section_header.dart';
import '../widgets/toast.dart';
import '../widgets/zm5_button.dart';
import '../widgets/zm5_dropdown.dart';

enum _ExtraTool {
  god('斗神大会'),
  pet('灵宠乱斗'),
  world('世界 BOSS'),
  unionBoss('联盟 BOSS'),
  cup('灵宠世界杯竞猜'),
  warehouse('联盟仓库'),
  river('通天河'),
  stone('万能强化石每日4个'),
  rebirth('限时活动 · 轮回试炼'),
  halo('十绝阵'),
  relic('限时活动 · 遗迹寻宝');

  const _ExtraTool(this.label);
  final String label;
}

Map _map(Object? raw) => raw is Map ? raw : const {};
int _int(Object? raw) => int.tryParse('$raw') ?? 0;
List<Map> _rows(Object? raw) => raw is Map
    ? raw.values.whereType<Map>().toList()
    : raw is List
    ? raw.whereType<Map>().toList()
    : [];
int _quantity(Map info, Object? id) =>
    _int(_map(_map(_map(info['bag'])['item'])['$id'])['count']);

/// 独立工具只负责选择与确认；所有请求和运行互斥由 ToolboxSessionService 持有。
class ToolboxExtrasPage extends ConsumerStatefulWidget {
  const ToolboxExtrasPage({super.key});
  @override
  ConsumerState<ToolboxExtrasPage> createState() => _ToolboxExtrasPageState();
}

class _ToolboxExtrasPageState extends ConsumerState<ToolboxExtrasPage> {
  String? _account;
  int? _slot;
  _ExtraTool _tool = _ExtraTool.god;
  final _count = TextEditingController(text: '1');
  final _duration = TextEditingController(text: '300');
  final _area = TextEditingController(text: '1');
  String _message = '';
  Object? _binding;
  Map _info = const {};
  Map _warehouse = const {};
  Map? _selectedItem;
  bool _donate = false;
  bool _contribution = false;
  bool _finalRound = false;
  Map? _cupConfig;
  Map? _cupMatches;
  String? _guessRid;
  int? _bossId;
  List<Map> _rooms = [];
  String? _roomId;
  RiverStatus? _river;
  final _riverWait = TextEditingController(text: '25');
  final _riverMaxWait = TextEditingController(text: '600');
  final _riverMaxBattles = TextEditingController(text: '4');
  bool _riverSeaOnly = false;
  bool _riverFullReward = true;
  bool _riverChain = true;
  RiverCargo _riverCargo = RiverCargo.any;
  final _stoneWait = TextEditingController(text: '25');
  final _stoneRounds = TextEditingController(text: '160');
  EliteStoneStatus? _stoneStatus;
  RebirthTrialStatus? _rebirthStatus;
  HaloStatus? _haloStatus;
  int _haloScore = 3000;
  RelicSnapshot? _relicStatus;
  int? _relicId;
  num? _rebirthPower;
  final _rebirthWait = TextEditingController(text: '10');

  @override
  void dispose() {
    _rebirthWait.dispose();
    _stoneWait.dispose();
    _stoneRounds.dispose();
    _riverWait.dispose();
    _riverMaxWait.dispose();
    _riverMaxBattles.dispose();
    _count.dispose();
    _duration.dispose();
    _area.dispose();
    super.dispose();
  }

  void _invalidate() {
    _relicStatus = null;
    _relicId = null;
    _haloStatus = null;
    _rebirthStatus = null;
    _rebirthPower = null;
    _stoneStatus = null;
    _binding = null;
    _river = null;
    _info = const {};
    _warehouse = const {};
    _cupConfig = null;
    _cupMatches = null;
    _guessRid = null;
    _rooms = [];
    _roomId = null;
    _message = '';
  }

  ToolboxExtraOps _ops(ToolboxSessionContext active) => ToolboxExtraOps(
    send: active.task.onRequest,
    snapshot: () => _map(active.save.info),
    checkActor: active.checkActor,
    // RequestGate 是回包唯一消费点，不能在页面重复应用消耗。
    applyResponse: (_, _, _) {},
  );

  void _checkBinding(ToolboxSessionContext active, int slot) {
    active.checkActor();
    if (_binding != (active.session, slot)) {
      throw StateError('账号连接或存档已变化，请重新查询');
    }
  }

  Future<void> _operate(
    Account account,
    int slot,
    Future<String> Function(ToolboxSessionContext) operation,
  ) async {
    final runtime = ref.read(runtimeProvider);
    try {
      final result = await runtime.toolbox.execute(account.id, slot, operation);
      runtime.log.info('toolbox', result);
      if (mounted) setState(() => _message = result);
    } on Object catch (e) {
      final message = '操作停止：$e';
      runtime.log.warn('toolbox', message);
      if (mounted) {
        setState(() => _message = message);
        showTopToast(context, message, danger: true);
      }
    }
  }

  Future<void> _query(Account account, int slot) => _operate(account, slot, (
    active,
  ) async {
    final runtime = ref.read(runtimeProvider);
    final ops = _ops(active);
    if (_tool == _ExtraTool.relic) {
      if (mounted) setState(_invalidate);
      final result = await _relic(active, account.id, slot).query();
      if (mounted) {
        setState(() {
          _relicStatus = result;
          _binding = (active.session, slot);
        });
      }
      return result.pending
          ? '存在未确认寻宝结果，请先核对'
          : result.blockReason.isNotEmpty
          ? result.blockReason
          : '地图已更新 · 藏宝图残页${result.pages}';
    }
    if (_tool == _ExtraTool.halo) {
      if (mounted) setState(_invalidate);
      final result = await _halo(active, account.id, slot).status();
      if (mounted) {
        setState(() {
          _haloStatus = result;
          _binding = (active.session, slot);
        });
      }
      return result.pending
          ? '有未确认的十绝阵结果，请在游戏内核对后重新查询'
          : '十绝阵剩余${result.remaining}次奖励，查询后确认执行';
    }
    if (_tool == _ExtraTool.rebirth) {
      if (mounted) setState(_invalidate);
      final run = _rebirth(active, slot);
      final result = await run.status();
      num? power;
      if (result.current < 13 &&
          run.availability(result, reward: false).isEmpty) {
        try {
          power = await run.power(result);
        } on Object {
          runtime.log.warn('toolbox', '轮回出战战力查询未确认，仍可单独领取已达成奖励');
        }
      }
      if (mounted) {
        setState(() {
          _rebirthStatus = result;
          _rebirthPower = power;
          _binding = (active.session, slot);
        });
      }
      return '轮回试炼已通关${result.current}层，可领取${result.claimable.length}档奖励';
    }
    if (_tool == _ExtraTool.stone) {
      final result = await _stones(active, slot).status();
      if (mounted) {
        setState(() {
          _stoneStatus = result;
          _binding = (active.session, slot);
        });
      }
      return '今日已获 ${result.today}/4 · 背包库存 ${result.count} 个万能强化石';
    }
    if (_tool == _ExtraTool.river) {
      final result = await _riverService(
        active,
        account.id,
        slot,
      ).status(refresh: true);
      if (mounted) {
        setState(() {
          _river = result;
          _binding = (active.session, slot);
        });
      }
      return '已更新通天河状态';
    }
    if (_tool == _ExtraTool.warehouse) {
      final result = await ops.warehouse();
      active.checkActor();
      if (mounted) {
        setState(() {
          _warehouse = result;
          _info = Map.of(_map(active.save.info));
          _binding = (active.session, slot);
        });
      }
      return '联盟仓库已更新，请核对库存、价格及今日额度';
    }
    if (_tool == _ExtraTool.cup) {
      final area = int.tryParse(_area.text);
      if (!_finalRound && (area == null || area < 1 || area > 16)) {
        throw StateError('分区须为1至16');
      }
      final cfg = await ops.worldCupConfig();
      final matches = await ops.worldCupMatches(
        finalRound: _finalRound,
        area: area ?? 0,
      );
      if (mounted) {
        setState(() {
          _cupConfig = cfg;
          _cupMatches = matches;
          _guessRid = null;
          _binding = (active.session, slot);
        });
      }
      return '竞猜对阵已更新，请选择本轮选手';
    }
    if (_tool == _ExtraTool.world) {
      final id = _bossId;
      if (id == null) throw StateError('请选择世界 BOSS');
      final result = await BossModelRun(active).worldRooms(id);
      final rooms = _rows(result['rooms'])
          .where(
            (r) =>
                double.tryParse('${_map(r['boss'])['hp']}') != null &&
                double.parse('${_map(r['boss'])['hp']}') > 0 &&
                r['roomId'] != null,
          )
          .toList();
      if (mounted) {
        setState(() {
          _rooms = rooms;
          _roomId = rooms.isEmpty ? null : '${rooms.first['roomId']}';
          _binding = (active.session, slot);
          _info = Map.of(_map(active.save.info));
        });
      }
      return rooms.isEmpty ? '当前没有存活的 BOSS 房间' : '已查询到 ${rooms.length} 个存活房间';
    }
    if (_tool == _ExtraTool.unionBoss) {
      final result = await BossModelRun(active).unionStatus();
      if (mounted) {
        setState(() {
          _binding = (active.session, slot);
          _info = result;
        });
      }
      return '联盟 BOSS 状态已更新，请核对后开始';
    }
    final pet = _tool == _ExtraTool.pet;
    final data = pet
        ? await active.task.onRequest(
            'scene.petPvpHandler.getPetPVPInfo',
            const {},
          )
        : active.save.info;
    if (data is! Map || (pet && _int(data['code']) != 200)) {
      throw StateError('比赛状态无法读取');
    }
    if (mounted) {
      setState(() {
        _info = Map.of(data);
        _binding = (active.session, slot);
      });
    }
    runtime.log.debug('toolbox', '已读取比赛状态');
    return '比赛状态已查询，确认策略后开始';
  });

  RelicTreasureRun _relic(
    ToolboxSessionContext active,
    String accountId,
    int slot,
  ) {
    final runtime = ref.read(runtimeProvider);
    final journal = RelicJournal(
      p.join(
        runtime.dataDir,
        'relic',
        '${Uri.encodeComponent(accountId)}-$slot.json',
      ),
    );
    return RelicTreasureRun(
      uid: active.session.uid,
      send: active.task.requestEssential,
      readInfo: () async => _map(await active.task.refreshSaveInfo!()),
      table: runtime.gameInfo.table,
      now: () => active.save.serverTime,
      checkActor: active.checkActor,
      shouldStop: () => active.task.stopRequested,
      readPending: journal.read,
      writePending: journal.write,
      itemName: active.task.itemName,
    );
  }

  Future<void> _runRelic(Account account, int slot) async {
    final state = _relicStatus;
    final node = state?.nodes.where((n) => n.id == _relicId).firstOrNull;
    if (state == null || node == null) return;
    final selection = (_account, _slot, _tool);
    if (!await confirm(
      context,
      title: '确认探索${node.name}',
      message:
          '${account.label} · 档$slot\n消耗藏宝图残页${node.cost}，当前${state.pages}。'
          '${node.ordinary ? '' : '\n本格需要战斗，等待10秒后结算。'}\n本次仅探索这一格。',
    )) {
      return;
    }
    if (!mounted || selection != (_account, _slot, _tool)) return;
    await _operate(account, slot, (active) async {
      _checkBinding(active, slot);
      final service = _relic(active, account.id, slot);
      final result = await service.explore(
        nodeId: node.id,
        expectedActivity: state.activityId,
      );
      final after = await service.query();
      if (mounted) setState(() => _relicStatus = after);
      return result;
    });
  }

  HaloSoloRun _halo(ToolboxSessionContext active, String accountId, int slot) {
    final runtime = ref.read(runtimeProvider);
    final journal = HaloJournal(
      p.join(
        runtime.dataDir,
        'halo',
        '${Uri.encodeComponent(accountId)}-$slot.json',
      ),
    );
    return HaloSoloRun(
      uid: active.session.uid,
      pushes: active.session.pushes,
      send: active.task.requestEssential,
      notify: active.session.conn.notify,
      readInfo: () async {
        active.checkActor();
        final body = await active.session.entry(index: slot);
        active.checkActor();
        active.save.enter(slot, body, authBody: active.session.authBody);
        return _map(active.save.info);
      },
      table: runtime.gameInfo.table,
      checkActor: active.checkActor,
      shouldStop: () => active.task.stopRequested,
      connectBattle: (info) => HaloBattleSocket.connect(info, runtime.log),
      readPending: journal.read,
      writePending: journal.write,
      itemName: active.task.itemName,
      log: (text) => runtime.log.info('toolbox', text),
    );
  }

  Future<void> _runHalo(Account account, int slot) async {
    final state = _haloStatus;
    if (state == null) return;
    final score = _haloScore;
    final binding = _binding;
    final selection = (_account, _slot, _tool);
    if (!await confirm(
          context,
          title: '单人十绝阵',
          message:
              '${account.label} 档$slot\n${state.name} · 单人$score分\n本次只执行一局，达到所选分数后领取一次奖励，剩余${state.remaining}次。',
          danger: false,
        ) ||
        !mounted) {
      return;
    }
    if (binding != _binding ||
        selection != (_account, _slot, _tool) ||
        score != _haloScore) {
      showTopToast(context, '账号、存档或档位已变化，请重新查询确认', danger: true);
      return;
    }
    await _operate(account, slot, (active) async {
      _checkBinding(active, slot);
      setState(_invalidate);
      return _halo(
        active,
        account.id,
        slot,
      ).run(score: score, expectedDungeon: state.dungeon);
    });
  }

  RebirthTrialRun _rebirth(ToolboxSessionContext active, int slot) =>
      RebirthTrialRun(
        send: active.task.requestEssential,
        itemName: active.task.itemName,
        readInfo: () async {
          active.checkActor();
          final body = await active.session.entry(index: slot);
          active.checkActor();
          active.save.enter(slot, body, authBody: active.session.authBody);
          return _map(active.save.info);
        },
        table: ref.read(runtimeProvider).gameInfo.table,
        now: () => active.save.serverTime,
        checkActor: active.checkActor,
        shouldStop: () => active.task.stopRequested,
        log: (text) => ref.read(runtimeProvider).log.info('toolbox', text),
      );

  Future<void> _runRebirth(
    Account account,
    int slot, {
    required bool claim,
  }) async {
    final state = _rebirthStatus;
    if (state == null) return;
    final seconds = int.tryParse(_rebirthWait.text);
    if (!claim && (seconds == null || seconds < 10 || seconds > 3600)) {
      showTopToast(context, '每关等待须为10至3600秒', danger: true);
      return;
    }
    final selection = (_account, _slot, _tool);
    final binding = _binding;
    if (!await confirm(
          context,
          title: claim ? '领取轮回奖励' : '挑战轮回试炼',
          message:
              '${account.label} 档$slot\n${claim ? '领取已达成的3、6、9、11、13层奖励。' : '从已通关${state.current}层最多推进至13层，每关等待$seconds秒。'}',
          danger: false,
        ) ||
        !mounted) {
      return;
    }
    if (selection != (_account, _slot, _tool) || binding != _binding) {
      showTopToast(context, '账号或存档已变化，请重新查询', danger: true);
      return;
    }
    await _operate(account, slot, (active) async {
      _checkBinding(active, slot);
      setState(_invalidate);
      final run = _rebirth(active, slot);
      return claim
          ? run.claim(activityId: state.activityId)
          : run.run(activityId: state.activityId, waitSeconds: seconds!);
    });
  }

  TongtianRiver _riverService(
    ToolboxSessionContext active,
    String accountId,
    int slot,
  ) {
    final runtime = ref.read(runtimeProvider);
    final journal = RiverRobJournal(
      p.join(
        runtime.dataDir,
        'river-rob',
        '${Uri.encodeComponent(accountId)}-$slot.json',
      ),
    );
    return TongtianRiver(
      active,
      refreshInfo: () async {
        active.checkActor();
        final body = await active.session.entry(index: slot);
        active.checkActor();
        active.save.enter(slot, body, authBody: active.session.authBody);
      },
      readPending: journal.read,
      writePending: journal.write,
    );
  }

  Future<void> _autoRobRiver(Account account, int slot) async {
    final seconds = int.tryParse(_riverWait.text);
    final maximum = int.tryParse(_riverMaxWait.text);
    final battles = int.tryParse(_riverMaxBattles.text);
    if (seconds == null || maximum == null || battles == null) {
      showTopToast(context, '请填写整数等待时间和次数', danger: true);
      return;
    }
    final options = RiverRobOptions(
      seaOnly: _riverSeaOnly,
      fullRewardOnly: _riverFullReward,
      cargo: _riverCargo,
      chainTwice: _riverChain,
      maxWaitSeconds: maximum,
      battleWaitSeconds: seconds,
      maxBattles: battles,
    );
    try {
      options.validate();
    } on ArgumentError catch (error) {
      showTopToast(context, '${error.message}', danger: true);
      return;
    }
    final binding = _binding;
    final selection = (_account, _slot, _tool);
    if (!await confirm(
          context,
          title: '启动自动抢船',
          message:
              '${account.label} 档$slot\n${options.seaOnly ? '只抢海舰' : '海舰优先，其他船型补充'} · ${options.fullRewardOnly ? '仅满额奖励' : '允许等级折扣奖励'}\n最多$battles次，最长等待$maximum秒，每局等待$seconds秒。\n按所选货物和连抢设置自动选择目标，只使用当天剩余机会。',
          danger: false,
        ) ||
        !mounted) {
      return;
    }
    if (binding != _binding || selection != (_account, _slot, _tool)) {
      showTopToast(context, '账号或存档已变化，请重新查询', danger: true);
      return;
    }
    await _operate(account, slot, (active) async {
      _checkBinding(active, slot);
      setState(_invalidate);
      return _riverService(active, account.id, slot).autoRob(options);
    });
  }

  Future<void> _runRiver(
    Account account,
    int slot, {
    required bool claim,
  }) async {
    final action = claim ? '领取通天河奖励' : '通天河发船';
    if (!await confirm(
          context,
          title: action,
          message: '${account.label} 档$slot',
          danger: false,
        ) ||
        !mounted) {
      return;
    }
    await _operate(account, slot, (active) async {
      _checkBinding(active, slot);
      // 发出变更请求前清掉预览，超时后也要重新核对。
      if (mounted) setState(_invalidate);
      final river = _riverService(active, account.id, slot);
      return claim ? river.claim() : river.sendShip();
    });
  }

  EliteStoneRun _stones(ToolboxSessionContext active, int slot) =>
      EliteStoneRun(
        task: active.task,
        checkActor: active.checkActor,
        readInfo: () async {
          active.checkActor();
          final body = await active.session.entry(index: slot);
          active.checkActor();
          active.save.enter(slot, body, authBody: active.session.authBody);
          return _map(active.save.info);
        },
      );

  Future<void> _runStones(Account account, int slot) async {
    final seconds = int.tryParse(_stoneWait.text);
    final rounds = int.tryParse(_stoneRounds.text);
    if (seconds == null ||
        seconds < 0 ||
        seconds > 3600 ||
        rounds == null ||
        rounds < 1 ||
        rounds > 160) {
      showTopToast(context, '等待须为0至3600秒，最大轮数须为1至160', danger: true);
      return;
    }
    final selection = (_account, _slot, _tool);
    final binding = _binding;
    if (!await confirm(
          context,
          title: '刷取万能强化石',
          message:
              '${account.label} 档$slot\n每日目标4个，最多 $rounds 轮，每局等待 $seconds 秒。\n只翻免费首张牌，自动出售本轮新增的可售非强化石道具。',
          danger: false,
        ) ||
        !mounted) {
      return;
    }
    if (selection != (_account, _slot, _tool) || binding != _binding) {
      showTopToast(context, '账号或存档已变化，请重新查询', danger: true);
      return;
    }
    await _operate(account, slot, (active) async {
      _checkBinding(active, slot);
      if (mounted) setState(_invalidate);
      return _stones(active, slot).run(waitSeconds: seconds, maxRounds: rounds);
    });
  }

  Future<void> _robRiver(Account account, int slot, RiverTarget target) async {
    final seconds = int.tryParse(_riverWait.text);
    if (seconds == null || seconds < 1 || seconds > 300) {
      showTopToast(context, '战斗等待须为 1 至 300 秒', danger: true);
      return;
    }
    final binding = _binding;
    final selection = (_account, _slot, _tool);
    if (!await confirm(
          context,
          title: '确认抢船',
          message:
              '${account.label} 档$slot\n${target.name} · ${riverShipName(target.tier)} · ${target.level}级\n战斗等待 $seconds 秒后提交胜利结算，消耗1次抢船机会。',
          danger: false,
        ) ||
        !mounted) {
      return;
    }
    if ((_account, _slot, _tool) != selection || _binding != binding) {
      showTopToast(context, '账号或存档已变化，请重新查询', danger: true);
      return;
    }
    await _operate(account, slot, (active) async {
      _checkBinding(active, slot);
      setState(_invalidate);
      return _riverService(
        active,
        account.id,
        slot,
      ).rob(target, waitSeconds: seconds);
    });
  }

  Future<void> _runCompetition(Account account, int slot) async {
    final pet = _tool == _ExtraTool.pet;
    final strategy = pet
        ? CompetitionStrategy.idleFour
        : CompetitionStrategy.surrenderSeven;
    final label = strategy == CompetitionStrategy.surrenderSeven
        ? '投降7次，遇机器人判胜'
        : '挂机4次';
    if (!await confirm(
      context,
      title: '开始${_tool.label}',
      message: '${account.label} 档$slot\n策略：$label',
      danger: false,
    )) {
      return;
    }
    if (!mounted) return;
    await _operate(account, slot, (active) async {
      _checkBinding(active, slot);
      final run = CompetitionRun(
        session: active.session,
        send: active.task.onRequest,
        checkActor: active.checkActor,
        readInfo: () async {
          active.checkActor();
          final body = await active.session.entry(index: slot);
          active.save.enter(slot, body, authBody: active.session.authBody);
          active.checkActor();
          return _map(active.save.info);
        },
        shouldStop: () => ref.read(runtimeProvider).runs.stopRequested,
        log: ref.read(runtimeProvider).log,
      );
      final completed = await run.run(pet: pet, strategy: strategy);
      if (mounted) setState(() => _binding = null);
      return '${pet ? '灵宠乱斗' : '斗神大会'}已确认完成 $completed 场';
    });
  }

  Future<void> _runBoss(Account account, int slot) async {
    final seconds = int.tryParse(_duration.text);
    if (seconds == null || seconds < 1 || seconds > 7200) {
      showTopToast(context, '最长时长须为1至7200秒', danger: true);
      return;
    }
    if (!await confirm(
      context,
      title: '开始${_tool.label}',
      message: '${account.label} 档$slot\n使用面板与技能伤害模型，最长运行 $seconds 秒。',
      danger: false,
    )) {
      return;
    }
    if (!mounted) return;
    final world = _tool == _ExtraTool.world;
    final bossId = _bossId;
    final roomId = _roomId;
    await _operate(account, slot, (active) async {
      _checkBinding(active, slot);
      final run = BossModelRun(active);
      final result = world
          ? await run.runWorld(
              bossId: bossId!,
              roomId: roomId!,
              maxSeconds: seconds,
            )
          : await run.runUnion(maxSeconds: seconds);
      if (mounted) setState(() => _binding = null);
      final hit = result['serverHit'] ?? result['hit'];
      return '${world ? '世界 BOSS' : '联盟 BOSS'}运行结束，服务端计伤：${hit ?? '未确认'}；结算：${result['finished'] == null ? '未确认' : '已收到'}';
    });
  }

  Future<void> _submitGuess(Account account, int slot) async {
    final rid = _guessRid;
    final config = _cupConfig;
    final matches = _cupMatches;
    if (rid == null || config == null || matches == null) return;
    final users = _cupUsers(matches);
    final chosen = users.where((u) => '${u['rid']}' == rid).toList();
    if (chosen.length != 1) throw StateError('所选选手资料已变化');
    final data = _map(config['data']);
    if (!await confirm(
      context,
      title: '确认竞猜',
      message:
          '期数：${data['id']} · 第${_int(matches['group']) + 1}轮\n选择：${chosen.single['name'] ?? '选手'}\n提交后本轮按服务端规则记录竞猜。',
      danger: false,
    )) {
      return;
    }
    if (!mounted) return;
    final area = int.tryParse(_area.text) ?? 0;
    final finalRound = _finalRound;
    await _operate(account, slot, (active) async {
      _checkBinding(active, slot);
      await _ops(active).guess(
        period: data['id']!,
        group: _int(matches['group']),
        area: area,
        finalRound: finalRound,
        rid: rid,
      );
      if (mounted) {
        setState(() {
          _binding = null;
          _guessRid = null;
        });
      }
      return '已核实本轮竞猜选择：${chosen.single['name'] ?? '所选选手'}';
    });
  }

  Future<void> _transact(Account account, int slot) async {
    final row = _selectedItem;
    final count = int.tryParse(_count.text);
    if (row == null || count == null || count < 1) {
      showTopToast(context, '请选择材料并填写正整数数量', danger: true);
      return;
    }
    final donate = _donate;
    final contribution = _contribution;
    final details = _warehouseQuote(row, count);
    if (!await confirm(
      context,
      title: donate ? '确认捐献' : '确认购买',
      message: '${row['name']} × $count\n$details\n执行前会重新核对当前库存、资源和今日额度。',
    )) {
      return;
    }
    if (!mounted) return;
    await _operate(account, slot, (active) async {
      _checkBinding(active, slot);
      await _ops(active).warehouseTransact(
        row: row,
        count: count,
        donate: donate,
        contribution: contribution,
        password: account.secondPassword,
      );
      final status = await _ops(active).warehouse();
      if (mounted) {
        setState(() {
          _warehouse = status;
          _info = Map.of(_map(active.save.info));
        });
      }
      return '${donate ? '捐献' : '购买'} ${row['name']} × $count 已提交并收到成功回包';
    });
  }

  List<Map> _cupUsers(Map matches) {
    final rounds = matches['data'];
    final group = _int(matches['group']);
    if (rounds is! List || group < 0 || group >= rounds.length) return [];
    final users = _map(rounds[group])['users'];
    if (users is! List) return [];
    return users.whereType<Map>().where((u) => u['rid'] != null).toList();
  }

  String _warehouseQuote(Map row, int count) {
    final currency = _int(row['itemId']) == 101026007 ? '蛮荒魂石' : '蛮荒魂玉';
    if (_donate) return '预计获得$currency ${_int(row['sell_count']) * count}';
    if (_contribution) return '预计消耗联盟贡献 ${_int(row['unionMoney']) * count}';
    final daily = _map(_info['everyDaySetting']);
    final parts = '${row['dayBuy']}'.split(';');
    if (parts.length != 2) return '价格数据未就绪，请重新查询';
    final factor = double.tryParse(parts[1]);
    if (factor == null) return '价格数据未就绪，请重新查询';
    final discounted = (_int(parts[0]) - _int(daily['leagueBuyItemCnt'])).clamp(
      0,
      count,
    );
    final cost =
        _int(row['buy_count']) * (discounted * factor + count - discounted);
    return '预计消耗$currency ${cost.ceil()}';
  }

  @override
  Widget build(BuildContext context) {
    final runtime = ref.read(runtimeProvider);
    final accounts = ref.watch(accountsProvider);
    ref.watch(mirrorRevisionProvider);
    if (accounts.isEmpty) {
      return const EmptyState(
        message: '请先添加账号',
        icon: Icons.person_add_outlined,
      );
    }
    final account = accounts.firstWhere(
      (a) => a.id == _account,
      orElse: () => accounts.first,
    );
    final slots = account.slots.where((s) => s.status == 1).toList();
    final slot = slots.any((s) => s.index == _slot)
        ? _slot!
        : slots.isEmpty
        ? 0
        : slots.first.index;
    final bindingCurrent =
        _binding != null &&
        _binding == (runtime.registry.online(account.id), slot) &&
        runtime.registry.enteredSlot(account.id) == slot;
    final river = bindingCurrent ? _river : null;
    final stone = bindingCurrent ? _stoneStatus : null;
    final rebirth = bindingCurrent ? _rebirthStatus : null;
    final halo = bindingCurrent ? _haloStatus : null;
    final relic = bindingCurrent ? _relicStatus : null;
    final relicNode = relic?.nodes.where((n) => n.id == _relicId).firstOrNull;
    final rebirthTime = runtime.registry.saveState(account.id).serverTime;
    final rebirthChallenge = rebirth == null
        ? ''
        : rebirthAvailability(
            rebirth,
            reward: false,
            table: runtime.gameInfo.table,
            time: rebirthTime,
          );
    final rebirthReward = rebirth == null
        ? ''
        : rebirthAvailability(
            rebirth,
            reward: true,
            table: runtime.gameInfo.table,
            time: rebirthTime,
          );
    final warehouseRows = _rows(runtime.gameInfo.table('UnionWarehouse'));
    final bosses = _rows(runtime.gameInfo.table('WorldBoss'))
      ..sort((a, b) => _int(a['id']).compareTo(_int(b['id'])));
    final selectedBoss = bosses.where((r) => _int(r['id']) == _bossId).toList();
    final bossValid = selectedBoss.length == 1;
    final warehouseItem = _selectedItem;
    final cupUsers = _cupMatches == null ? <Map>[] : _cupUsers(_cupMatches!);
    return ListenableBuilder(
      listenable: runtime.toolbox,
      builder: (context, _) {
        final busy = runtime.toolbox.running;
        final controls = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: Gaps.sm,
              runSpacing: Gaps.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Zm5Select<String>(
                  value: account.id,
                  items: [for (final a in accounts) Zm5Option(a.id, a.label)],
                  onChanged: (id) => setState(() {
                    _account = id;
                    _slot = null;
                    _invalidate();
                  }),
                ),
                Zm5Select<int>(
                  value: slots.isEmpty ? null : slot,
                  emptyHint: '请先探测已有存档',
                  items: [
                    for (final s in slots)
                      Zm5Option(s.index, '档${s.index} · ${s.roleName}'),
                  ],
                  onChanged: (index) => setState(() {
                    _slot = index;
                    _invalidate();
                  }),
                ),
                Zm5Select<_ExtraTool>(
                  value: _tool,
                  items: [
                    for (final tool in _ExtraTool.values)
                      Zm5Option(tool, tool.label),
                  ],
                  onChanged: (value) => setState(() {
                    _tool = value;
                    _invalidate();
                  }),
                ),
              ],
            ),
            const SizedBox(height: Gaps.md),
            SectionHeader(_tool.label),
            const SizedBox(height: Gaps.sm),
            if (_tool == _ExtraTool.relic) ...[
              const Text('每日任务奖励在日常页领取；这里单独选择一格寻宝。可能奖励以实际获得为准。'),
              if (relic != null) ...[
                Text('藏宝图残页${relic.pages} · 当前进度${relic.current}'),
                if (relic.blockReason.isNotEmpty) Text(relic.blockReason),
                if (relic.pending) const Text('存在未确认结果，暂不能再次寻宝，请核对后重新查询。'),
                const SizedBox(height: Gaps.sm),
                Zm5Select<int>(
                  value: _relicId,
                  emptyHint: '请选择寻宝格子',
                  items: [
                    for (final n in relic.nodes)
                      Zm5Option(n.id, '${n.name} · ${n.status} · ${n.cost}残页'),
                  ],
                  onChanged: (id) => setState(() => _relicId = id),
                ),
                const SizedBox(height: Gaps.sm),
                ExpansionTile(
                  title: Text('路线与可能奖励（${relic.nodes.length}格）'),
                  children: [
                    Wrap(
                      spacing: Gaps.sm,
                      runSpacing: Gaps.sm,
                      children: [
                        for (final n in relic.nodes)
                          SizedBox(
                            width: 170,
                            child: Card(
                              child: Padding(
                                padding: const EdgeInsets.all(Gaps.sm),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('${n.name} · ${n.status}'),
                                    Text('消耗${n.cost}残页'),
                                    if (n.next.isNotEmpty)
                                      Text('通往 ${n.next.join('、')}'),
                                    Text(
                                      '可能获得：${n.rewards.isEmpty ? '以结算为准' : n.rewards.join('、')}',
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ],
            ],
            if (_tool == _ExtraTool.halo) ...[
              Zm5Select<int>(
                value: _haloScore,
                items: const [
                  Zm5Option(3000, '单人3000分'),
                  Zm5Option(1000, '单人1000分'),
                ],
                onChanged: (value) => setState(() => _haloScore = value),
              ),
              const SizedBox(height: Gaps.sm),
              const Text('每次只运行一局，服务端确认所选分数后领取一次奖励。停止将在本局结算后生效。'),
              if (halo != null) ...[
                Text('${halo.name} · 奖励剩余${halo.remaining}次'),
                Text('当前战力${halo.power} · 要求${halo.requiredPower}'),
                if (halo.pending) const Text('存在未确认结果，暂不能再次挑战，请先在游戏内核对。'),
              ],
            ],
            if (_tool == _ExtraTool.rebirth) ...[
              const Text('限时活动，最高挑战至第13层。领奖单独确认，不购买次数或重置进度。'),
              TextField(
                controller: _rebirthWait,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '每关等待秒数（10–3600）'),
              ),
              if (rebirth != null) ...[
                Text('已通关${rebirth.current}层 · 总分${rebirth.totalScore}'),
                Text(
                  '可领取层数：${rebirth.claimable.isEmpty ? '无' : rebirth.claimable.join('、')}',
                ),
                Text(
                  '挑战：${rebirthChallenge.isEmpty ? '开放中' : rebirthChallenge} · 领奖：${rebirthReward.isEmpty ? '开放中' : rebirthReward}',
                ),
                if (_rebirthPower != null)
                  Text('出战${(rebirth.actor ?? 0) + 1}P战力：$_rebirthPower'),
              ],
              const Text('1～10层需战力14万，11～13层需56万；实际按本期配置检测出战角色。遇到录像要求或异常即停止。'),
            ],
            if (_tool == _ExtraTool.stone) ...[
              const Text('按服务端当天获取数量达到4个时停止。只翻免费首张牌，并出售本轮新增的可售非强化石奖励。'),
              TextField(
                controller: _stoneWait,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '单局等待秒数（0–3600）'),
              ),
              TextField(
                controller: _stoneRounds,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '最大轮数（1–160）'),
              ),
              if (stone != null) ...[
                Text('今日已获 ${stone.today}/4 · 背包库存 ${stone.count} 个'),
                Text(
                  stone.stage == null
                      ? '没有可用的免费精英关卡'
                      : '下一关 ${stone.stage!.name} · 剩余 ${stone.stage!.remaining} 次',
                ),
              ],
              const Text('停止后，已进入的一局会完成结算和免费翻牌。'),
            ],
            if (_tool == _ExtraTool.river && river != null) ...[
              Text(
                '当前船档 ${riverShipName(river.tier)} · 今日剩余 ${river.remaining} 次发船',
              ),
              Text(switch (river.arrivalSeconds) {
                null => '当前没有在途或待领奖的船',
                0 => '船已到达，可以领奖',
                final seconds => '查询时预计还有 $seconds 秒到达',
              }),
              const SizedBox(height: Gaps.sm),
              SectionHeader('抢船候选 · 今日剩余 ${river.robRemaining} 次'),
              TextField(
                controller: _riverWait,
                keyboardType: TextInputType.number,
                enabled: !busy,
                decoration: const InputDecoration(labelText: '战斗等待秒数（1–300）'),
              ),
              const SizedBox(height: Gaps.md),
              const SectionHeader('自动抢船策略'),
              Zm5Select<bool>(
                value: _riverSeaOnly,
                items: const [
                  Zm5Option(false, '海舰优先，其余船型补充'),
                  Zm5Option(true, '只抢海舰'),
                ],
                onChanged: (value) => setState(() => _riverSeaOnly = value),
              ),
              Zm5Select<RiverCargo>(
                value: _riverCargo,
                items: const [
                  Zm5Option(RiverCargo.any, '不限货物'),
                  Zm5Option(RiverCargo.heaven, '仅天清气海舰'),
                  Zm5Option(RiverCargo.earth, '仅地浊气海舰'),
                  Zm5Option(RiverCargo.either, '天清气或地浊气海舰'),
                ],
                onChanged: (value) => setState(() => _riverCargo = value),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('仅满额奖励目标'),
                value: _riverFullReward,
                onChanged: (value) =>
                    setState(() => _riverFullReward = value ?? true),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('海舰成功后优先连抢第二次'),
                value: _riverChain,
                onChanged: (value) =>
                    setState(() => _riverChain = value ?? true),
              ),
              TextField(
                controller: _riverMaxWait,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '最长等待秒数（1–3600）'),
              ),
              TextField(
                controller: _riverMaxBattles,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '本次最多抢夺次数（1–4）'),
              ),
              const Text(
                '每10秒补充船单，保留旧航次候选，等待首分钟保护结束。仅选择等级差不超过10级、战力比不低于0.6的目标。停止后完成已入场的一局。',
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Zm5Button(
                  label: '启动自动抢船',
                  kind: Zm5ButtonKind.primary,
                  onPressed: busy || river.robRemaining <= 0
                      ? null
                      : () => _autoRobRiver(account, slot),
                ),
              ),
              const SizedBox(height: Gaps.md),
              const SectionHeader('手动选择目标'),
              if (river.targets.isEmpty) const Text('当前没有符合筛选条件的船'),
              for (final target in river.targets.take(20))
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${riverShipName(target.tier)} · ${target.name} · ${target.level} 级',
                      ),
                    ),
                    Zm5Button(
                      label: '抢船',
                      onPressed: busy || river.robRemaining <= 0
                          ? null
                          : () => _robRiver(account, slot, target),
                    ),
                  ],
                ),
            ],
            if (_tool == _ExtraTool.god || _tool == _ExtraTool.pet) ...[
              Text(_tool == _ExtraTool.god ? '投降7次（遇机器人判胜）' : '挂机4次'),
              const SizedBox(height: Gaps.sm),
              const Text('按所选策略逐场执行，收到结算并核对场数后继续。停止将在当前局结束后生效。'),
            ],
            if (_tool == _ExtraTool.world || _tool == _ExtraTool.unionBoss) ...[
              const Text('按实际角色面板、技能冷却和战斗时间线计算伤害，结果以服务端计伤和结算为准。'),
              const SizedBox(height: Gaps.sm),
              SizedBox(
                width: 180,
                child: TextField(
                  controller: _duration,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: '最长运行时长（秒）'),
                ),
              ),
              if (_tool == _ExtraTool.world) ...[
                const SizedBox(height: Gaps.sm),
                Zm5Select<int>(
                  value: bossValid ? _bossId : null,
                  emptyHint: 'BOSS 配置未就绪',
                  items: [
                    for (final row in bosses)
                      Zm5Option(
                        _int(row['id']),
                        '${row['bossName'] ?? row['name'] ?? '世界 BOSS'}',
                      ),
                  ],
                  onChanged: (id) => setState(() {
                    _bossId = id;
                    _invalidate();
                  }),
                ),
                if (_rooms.isNotEmpty) ...[
                  const SizedBox(height: Gaps.sm),
                  Zm5Select<String>(
                    value: _roomId,
                    expand: true,
                    items: [
                      for (var index = 0; index < _rooms.length; index++)
                        Zm5Option(
                          '${_rooms[index]['roomId']}',
                          '房间${index + 1} · 血量 ${_map(_rooms[index]['boss'])['hp']}/${_map(_rooms[index]['boss'])['hpMax']} · ${_rooms[index]['userCnt'] ?? '?'}人',
                        ),
                    ],
                    onChanged: (id) => setState(() => _roomId = id),
                  ),
                ],
              ],
            ],
            if (_tool == _ExtraTool.cup) ...[
              Wrap(
                spacing: Gaps.sm,
                runSpacing: Gaps.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Zm5Select<bool>(
                    value: _finalRound,
                    items: const [
                      Zm5Option(false, '分擂台'),
                      Zm5Option(true, '总擂台'),
                    ],
                    onChanged: (value) => setState(() {
                      _finalRound = value;
                      _invalidate();
                    }),
                  ),
                  if (!_finalRound)
                    SizedBox(
                      width: 130,
                      child: TextField(
                        controller: _area,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: '分区（1至16）',
                        ),
                        onChanged: (_) => setState(_invalidate),
                      ),
                    ),
                ],
              ),
              if (_cupConfig != null && _cupMatches != null) ...[
                const SizedBox(height: Gaps.sm),
                Text(
                  '期数：${_map(_cupConfig!['data'])['id']} · 第${_int(_cupMatches!['group']) + 1}轮',
                ),
                const SizedBox(height: Gaps.sm),
                if (cupUsers.isEmpty) const Text('当前轮次没有可竞猜选手'),
                if (cupUsers.isNotEmpty)
                  Zm5Select<String>(
                    value: _guessRid,
                    items: [
                      for (final user in cupUsers)
                        Zm5Option('${user['rid']}', '${user['name'] ?? '选手'}'),
                    ],
                    onChanged: (rid) => setState(() => _guessRid = rid),
                  ),
              ],
            ],
            if (_tool == _ExtraTool.warehouse) ...[
              Wrap(
                spacing: Gaps.sm,
                runSpacing: Gaps.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Zm5Select<bool>(
                    value: _donate,
                    items: const [
                      Zm5Option(false, '购买'),
                      Zm5Option(true, '捐献'),
                    ],
                    onChanged: (value) => setState(() => _donate = value),
                  ),
                  if (!_donate)
                    Zm5Select<bool>(
                      value: _contribution,
                      items: const [
                        Zm5Option(false, '魂石／魂玉'),
                        Zm5Option(true, '联盟贡献'),
                      ],
                      onChanged: (value) =>
                          setState(() => _contribution = value),
                    ),
                  Zm5Select<int>(
                    value: warehouseItem == null
                        ? null
                        : _int(warehouseItem['id']),
                    emptyHint: '联盟仓库材料配置未就绪',
                    items: [
                      for (final row in warehouseRows)
                        Zm5Option(_int(row['id']), '${row['name']}'),
                    ],
                    onChanged: (id) => setState(() {
                      _selectedItem = warehouseRows.firstWhere(
                        (row) => _int(row['id']) == id,
                      );
                    }),
                  ),
                  SizedBox(
                    width: 130,
                    child: TextField(
                      controller: _count,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: '数量'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
              if (bindingCurrent) ...[
                const SizedBox(height: Gaps.sm),
                Text(
                  '魂石 ${_quantity(_info, 101026007)} · 魂玉 ${_quantity(_info, 101026013)} · 联盟贡献 ${_map(_info['league'])['unionMoney'] ?? _info['unionMoney'] ?? '未就绪'}',
                ),
                Text(
                  '今日购买 ${_map(_info['everyDaySetting'])['leagueBuyItemCnt'] ?? 0} 次 · 捐献 ${_map(_info['everyDaySetting'])['leagueSellItemCnt'] ?? 0} 次',
                ),
                if (warehouseItem != null) ...[
                  Text(
                    '仓库库存 ${_map(_warehouse['warehouse'])['${warehouseItem['id']}'] ?? 0} · 背包 ${_quantity(_info, warehouseItem['id'])}',
                  ),
                  Text(
                    _warehouseQuote(
                      warehouseItem,
                      int.tryParse(_count.text) ?? 0,
                    ),
                  ),
                  Text(
                    _donate
                        ? '今日捐献上限 ${warehouseItem['sellMaxDayNum']}'
                        : '今日购买上限 ${_contribution ? warehouseItem['unionMoneyBuyMaxDayNum'] : warehouseItem['buyMaxDayNum']}',
                  ),
                ],
              ],
            ],
          ],
        );
        final ready = bindingCurrent && slots.isNotEmpty && !busy;
        return SingleChildScrollView(
          padding: const EdgeInsets.all(Gaps.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AbsorbPointer(
                absorbing: busy,
                child: Opacity(opacity: busy ? 0.62 : 1, child: controls),
              ),
              const SizedBox(height: Gaps.md),
              if (_binding != null && !bindingCurrent)
                const Text('账号连接或存档已变化，请重新查询。'),
              if (_message.isNotEmpty) Text(_message),
              const SizedBox(height: Gaps.sm),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (busy)
                    Zm5Button(label: '停止', onPressed: runtime.toolbox.stop)
                  else ...[
                    Zm5Button(
                      label: '查询状态',
                      onPressed:
                          slots.isEmpty ||
                              (_tool == _ExtraTool.world && !bossValid)
                          ? null
                          : () => _query(account, slot),
                    ),
                    const SizedBox(width: Gaps.sm),
                    if (_tool == _ExtraTool.rebirth) ...[
                      Zm5Button(
                        label: '挑战至13层',
                        kind: Zm5ButtonKind.primary,
                        onPressed:
                            ready &&
                                rebirth != null &&
                                rebirth.current < 13 &&
                                rebirthChallenge.isEmpty
                            ? () => _runRebirth(account, slot, claim: false)
                            : null,
                      ),
                      const SizedBox(width: Gaps.sm),
                      Zm5Button(
                        label: '领取奖励',
                        onPressed:
                            ready &&
                                rebirth != null &&
                                rebirth.claimable.isNotEmpty &&
                                rebirthReward.isEmpty
                            ? () => _runRebirth(account, slot, claim: true)
                            : null,
                      ),
                    ] else if (_tool == _ExtraTool.river) ...[
                      Zm5Button(
                        label: '发船',
                        kind: Zm5ButtonKind.primary,
                        onPressed:
                            river != null &&
                                river.remaining > 0 &&
                                river.arrivalSeconds == null
                            ? () => _runRiver(account, slot, claim: false)
                            : null,
                      ),
                      const SizedBox(width: Gaps.sm),
                      Zm5Button(
                        label: '领奖',
                        onPressed: river?.arrivalSeconds == 0
                            ? () => _runRiver(account, slot, claim: true)
                            : null,
                      ),
                    ] else
                      Zm5Button(
                        label: _tool == _ExtraTool.cup
                            ? '确认竞猜'
                            : _tool == _ExtraTool.warehouse
                            ? (_donate ? '确认捐献' : '确认购买')
                            : '确认并开始',
                        kind: Zm5ButtonKind.primary,
                        onPressed: !ready
                            ? null
                            : switch (_tool) {
                                _ExtraTool.relic =>
                                  relic == null ||
                                          relic.pending ||
                                          relic.blockReason.isNotEmpty ||
                                          relicNode == null ||
                                          !relicNode.unlocked ||
                                          relicNode.limited ||
                                          relic.pages < relicNode.cost
                                      ? null
                                      : () => _runRelic(account, slot),
                                _ExtraTool.halo =>
                                  halo == null ||
                                          halo.pending ||
                                          halo.remaining <= 0 ||
                                          halo.power < halo.requiredPower
                                      ? null
                                      : () => _runHalo(account, slot),
                                _ExtraTool.stone =>
                                  stone == null ||
                                          stone.today >= 4 ||
                                          stone.stage == null
                                      ? null
                                      : () => _runStones(account, slot),
                                _ExtraTool.god || _ExtraTool.pet =>
                                  () => _runCompetition(account, slot),
                                _ExtraTool.world =>
                                  _roomId == null
                                      ? null
                                      : () => _runBoss(account, slot),
                                _ExtraTool.unionBoss => () => _runBoss(
                                  account,
                                  slot,
                                ),
                                _ExtraTool.cup =>
                                  _guessRid == null
                                      ? null
                                      : () => _submitGuess(account, slot),
                                _ExtraTool.warehouse =>
                                  warehouseItem == null
                                      ? null
                                      : () => _transact(account, slot),
                                _ExtraTool.river || _ExtraTool.rebirth => null,
                              },
                      ),
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
