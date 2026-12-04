import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/data/repos.dart';
import 'package:zm5/data/store.dart';
import 'package:zm5/data/template_store.dart';
import 'package:zm5/domain/plan.dart';
import 'package:zm5/domain/template.dart';
import 'package:zm5/services/template_catalog.dart';
import 'package:zm5/services/template_service.dart';
import 'package:zm5/tasks/defaults_catalog.dart';
import 'package:zm5/tasks/dungeon_run_plan.dart';
import 'package:zm5/tasks/task.dart';

void main() {
  late Directory tmp;
  late JsonStore store;
  late SettingsRepo settings;
  late TemplateStore templates;
  late TemplateService svc;
  late DefaultsTemplate assetBuiltin;

  setUpAll(() {
    // 内置模板就是随包发布的只读资产（离线构建），应用运行时不再计算。
    final raw =
        File('assets/templates/defaults/稳如老狗.json').readAsStringSync();
    final doc = TemplateDocument.fromJson(
      Map<String, Object?>.from(jsonDecode(raw) as Map),
    );
    assetBuiltin = (doc as DefaultsTemplateDoc).defaults.markBuiltin();
  });

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('zm5_templates');
    store = JsonStore('${tmp.path}${Platform.pathSeparator}store.json');
    await store.load();
    settings = SettingsRepo(store);
    templates = TemplateStore(
      '${tmp.path}${Platform.pathSeparator}templates',
      tmpDir: tmp.path,
    );
    svc = TemplateService(
      settings: settings,
      builtins: [assetBuiltin],
      store: templates,
    );
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 偶发占用 */
    }
  });

  Plan planA() => Plan(
    id: 'p1',
    name: '原来的方案',
    steps: <PlanStep>[
      PlanStep(
        taskType: 'dungeon_run',
        params: <String, Object?>{'mid': 100, 'clearSec': 30},
      ),
      PlanStep(taskType: 'arena', params: <String, Object?>{'clearSec': 10}),
    ],
  );

  group('模板 JSON 往返', () {
    test('方案模板：信封 schema / kind / id / name / plan.steps', () {
      final t = PlanTemplate(
        id: 'plan_1',
        name: '日常全流程',
        steps: <PlanStep>[
          PlanStep(
            taskType: 'dungeon_run',
            params: <String, Object?>{'mid': 100, 'clearSec': 30},
          ),
          PlanStep(taskType: 'arena', params: <String, Object?>{'clearSec': 10}),
        ],
      );
      final json = t.toJson();
      expect(json['schema'], kTemplateSchema);
      expect(json['kind'], 'plan');
      expect(json['id'], 'plan_1');
      expect(json['name'], '日常全流程');
      expect(json['plan'], isA<Map<String, Object?>>());

      // 经 JSON 文本再解析回来（导入路径）。
      final text = const JsonEncoder().convert(json);
      final doc = svc.parseImport(text);
      expect(doc.kind, TemplateKind.plan);
      final back = (doc as PlanTemplateDoc).plan;
      expect(back.steps.length, 2);
      expect(back.steps.first.taskType, 'dungeon_run');
      expect(back.steps.first.params['mid'], 100);
      expect(back.steps.last.taskType, 'arena');
    });

    test('默认值模板：信封 kind / defaults.categories（分类→关卡→字段）', () {
      final t = DefaultsTemplate(
        id: 'defaults_1',
        name: '稳一点',
        categories: <String, Map<String, Map<String, Object?>>>{
          'dungeon_normal': <String, Map<String, Object?>>{
            '1001': <String, Object?>{'clearSec': 45, 'bossPct': 60},
            '1002': <String, Object?>{'clearSec': 30},
          },
          'arena': <String, Map<String, Object?>>{
            kSingleLevelKey: <String, Object?>{'clearSec': 8},
          },
        },
      );
      final json = t.toJson();
      expect(json['kind'], 'defaults');
      expect(json['id'], 'defaults_1');
      final text = const JsonEncoder().convert(json);
      final doc = svc.parseImport(text);
      expect(doc.kind, TemplateKind.defaults);
      final back = (doc as DefaultsTemplateDoc).defaults;
      expect(back.level('dungeon_normal', '1001')['clearSec'], 45);
      expect(back.level('dungeon_normal', '1001')['bossPct'], 60);
      expect(back.level('dungeon_normal', '1002')['clearSec'], 30);
      expect(back.level('dungeon_normal', '1001')['bossPct'], 60,
          reason: '同分类下每张图各存一份，互不影响');
      expect(back.level('arena', kSingleLevelKey)['clearSec'], 8);
      expect(back.category('dungeon_elite'), isEmpty);
    });

    test('老格式（分类→字段标量）不再兼容：直接忽略那一层', () {
      // 旧版本导出的文件（`defaults.categories` 只有两层）—— 按新口径不再迁移。
      const legacy = '{"schema":1,"kind":"defaults","id":"old","name":"老模板",'
          '"defaults":{"categories":{'
          '"dungeon_normal":{"clearSec":45,"hpPct":80},'
          '"arena":{"clearSec":8}}}}';
      final doc = svc.parseImport(legacy) as DefaultsTemplateDoc;
      expect(doc.defaults.categories, isEmpty);
    });

    test('不认识的 kind / 缺 id → FormatException', () {
      expect(
        () => svc.parseImport('{"kind":"unknown","id":"x"}'),
        throwsFormatException,
      );
      expect(
        () => svc.parseImport('{"kind":"plan","name":"没 id"}'),
        throwsFormatException,
      );
      expect(() => svc.parseImport('不是 JSON'), throwsFormatException);
    });
  });

  group('多文件导入 / 导出', () {
    test('parseImports 逐个解析，坏文件抛错（调用方可跳过）', () {
      final good = const JsonEncoder().convert(
        PlanTemplate(id: 'p', name: '好').toJson(),
      );
      const bad = '{"kind":"nope"}';
      expect(
        () => svc.parseImports(<String>[good, bad]),
        throwsFormatException,
      );
      // UI 的跳过逻辑 = 逐个 try；这里验证好文件确实能解析。
      final docs = <TemplateDocument>[];
      for (final text in <String>[good, bad]) {
        try {
          docs.add(svc.parseImport(text));
        } on FormatException {
          continue;
        }
      }
      expect(docs.length, 1);
      expect(docs.single.id, 'p');
    });

    test('导入：同 id 覆盖更新、新 id 追加，不产生重复项', () async {
      await svc.importDocuments(<TemplateDocument>[
        TemplateDocument.ofPlan(PlanTemplate(id: 't1', name: '第一版')),
        TemplateDocument.ofPlan(PlanTemplate(id: 't2', name: '另一个')),
      ]);
      // 列表按文件名（= 名称）排序：「另一个」排在「第一版」前。
      expect(svc.planTemplates().map((t) => t.id).toSet(), <String>{'t1', 't2'});

      await svc.importDocuments(<TemplateDocument>[
        TemplateDocument.ofPlan(PlanTemplate(id: 't1', name: '改过的名字')),
      ]);
      final after = svc.planTemplates();
      expect(after.length, 2, reason: '同 id 覆盖而不是新增');
      expect(after.firstWhere((t) => t.id == 't1').name, '改过的名字');
      // 改名后旧文件名不残留。
      expect(templates.all(TemplateKind.plan).length, 2);
    });

    test('导出文件名：非法字符替换成下划线', () {
      expect(svc.exportFileName('日常/全流程'), '日常_全流程.json');
      expect(svc.exportFileName('a:b*c?"d'), 'a_b_c__d.json');
      expect(svc.exportFileName('   '), 'template.json');
    });
  });

  group('方案模板：追加语义', () {
    test('appendPlanTemplate 追加到末尾、保留原步骤和方案元数据', () async {
      final source = planA();
      final template = await svc.savePlanTemplate('模板', source);
      final target = Plan(
        id: 'p2',
        name: '目标方案',
        confirmDanger: false,
        steps: <PlanStep>[
          PlanStep(taskType: 'fu_lu_shou_fu'),
          PlanStep(taskType: 'arena'),
        ],
      );

      final out = svc.appendPlanTemplate(template.id, target);
      expect(out.id, 'p2');
      expect(out.name, '目标方案');
      expect(out.confirmDanger, isFalse);
      expect(
        out.steps.map((s) => s.taskType),
        <String>['fu_lu_shou_fu', 'arena', 'dungeon_run', 'arena'],
        reason: '模板任务追加到末尾，原步骤顺序不变',
      );
      expect(out.steps.last.params['clearSec'], 10, reason: '模板参数原样拷贝');
      // 方案本身的步骤列表不被就地修改。
      expect(target.steps.length, 2);
    });

    test('模板与来源方案脱钩（深拷贝）', () async {
      final source = planA();
      final template = await svc.savePlanTemplate('模板', source);
      source.steps.first.params['clearSec'] = 999;
      source.steps.first.taskType = 'mutated';

      final stored = svc.planTemplate(template.id)!;
      expect(stored.steps.first.params['clearSec'], 30);
      expect(stored.steps.first.taskType, 'dungeon_run');
    });

    test('模板不存在 → StateError', () {
      expect(
        () => svc.appendPlanTemplate('missing', planA()),
        throwsStateError,
      );
    });
  });

  group('默认值模板：内置「稳如老狗」', () {
    test('内置模板永远排第一；它就是 assets 里那份全量 JSON（不现算）', () async {
      expect(svc.defaultsTemplates().first.isBuiltin, isTrue);
      expect(svc.defaultsTemplates().first.name, '稳如老狗');
      expect(svc.defaultsTemplates().first, same(assetBuiltin),
          reason: '运行时直接读资产，不重新计算');
      expect(svc.activeDefaultsTemplate.id, kBuiltinSteadyId);
      final normal = assetBuiltin.category('dungeon_normal');
      final level = normal.keys.first;
      expect(svc.defaultsFor('dungeon_normal', level),
          normal[level], reason: '启用内置 = 资产里的值');
      expect(svc.defaultsFor('dungeon_normal', '*'), isEmpty,
          reason: '不再有「所有关卡共用」的兜底档');
      // 自定义模板插在内置之后。
      await svc.putDefaultsTemplate(DefaultsTemplate(id: 'd9', name: '自建'));
      final list = svc.defaultsTemplates();
      expect(list.length, 2);
      expect(list.last.id, 'd9');
    });

    test('内置模板只读：写入忽略、删除无效、导入带内置 id 也跳过', () async {
      final normal = assetBuiltin.category('dungeon_normal');
      final level = normal.keys.first;
      final original = <String, Object?>{...normal[level]!};
      await svc.putDefaultsTemplate(
        DefaultsTemplate(
          id: kBuiltinSteadyId,
          name: '被改坏的名字',
          categories: <String, Map<String, Map<String, Object?>>>{
            'dungeon_normal': <String, Map<String, Object?>>{
              level: <String, Object?>{'hpPct': 1},
            },
          },
        ),
      );
      expect(
        svc.defaultsTemplate(kBuiltinSteadyId)!.name,
        '稳如老狗',
      );
      expect(svc.defaultsFor('dungeon_normal', level), original,
          reason: '写内置模板是空转');
      // 只读模板的「按图写值」也是空转。
      await svc.putDefaultsLevel(
        DefaultsTemplate(id: kBuiltinSteadyId, name: '查看'),
        'dungeon_normal',
        level,
        <String, Object?>{'hpPct': 1},
      );
      expect(svc.defaultsFor('dungeon_normal', level), original);

      await svc.removeTemplate(TemplateKind.defaults, kBuiltinSteadyId);
      expect(
        svc.defaultsTemplates().first.isBuiltin,
        isTrue,
        reason: '删不掉内置模板',
      );

      await svc.importDocuments(<TemplateDocument>[
        TemplateDocument.ofDefaults(
          DefaultsTemplate(
            id: kBuiltinSteadyId,
            name: '外来覆盖',
            categories: <String, Map<String, Map<String, Object?>>>{},
          ),
        ),
      ]);
      expect(
        svc.defaultsTemplate(kBuiltinSteadyId)!.name,
        '稳如老狗',
      );
    });

    test('同时只有一个启用；改模板后不重新启用也读到新值', () async {
      final t = DefaultsTemplate(
        id: 'd1',
        name: '默认',
        categories: <String, Map<String, Map<String, Object?>>>{
          'arena': <String, Map<String, Object?>>{
            kSingleLevelKey: <String, Object?>{'clearSec': 50},
          },
        },
      );
      final t2 = DefaultsTemplate(
        id: 'd2',
        name: '另一个',
        categories: <String, Map<String, Map<String, Object?>>>{
          'arena': <String, Map<String, Object?>>{
            kSingleLevelKey: <String, Object?>{'clearSec': 20},
          },
        },
      );
      await svc.putDefaultsTemplate(t);
      await svc.putDefaultsTemplate(t2);

      expect(svc.activeDefaultsTemplate.id, kBuiltinSteadyId);
      expect(svc.defaultsFor('arena', kSingleLevelKey)['clearSec'],
          assetBuiltin.level('arena', kSingleLevelKey)['clearSec'],
          reason: '没启用自定义模板 → 用内置资产的值');

      await svc.activateDefaultsTemplate('d1');
      expect(svc.activeDefaultsTemplate.id, 'd1');
      expect(svc.defaultsFor('arena', kSingleLevelKey)['clearSec'], 50);

      // 改已启用模板的值 → 立即生效（不需要重新启用）。
      await svc.putDefaultsLevel(
        t,
        'arena',
        kSingleLevelKey,
        <String, Object?>{'clearSec': 70},
      );
      expect(svc.defaultsFor('arena', kSingleLevelKey)['clearSec'], 70);

      // 启用另一个 → 仍然是唯一一个。
      await svc.activateDefaultsTemplate('d2');
      expect(svc.activeDefaultsTemplate.id, 'd2');
      expect(svc.defaultsFor('arena', kSingleLevelKey)['clearSec'], 20);

      await svc.deactivateDefaultsTemplate();
      expect(svc.activeDefaultsTemplate.id, kBuiltinSteadyId);
    });

    test('只认「这一张图」那一档：别的关卡没写就是空（不再有共用兜底档）', () async {
      final t = DefaultsTemplate(
        id: 'd5',
        name: '逐图',
        categories: <String, Map<String, Map<String, Object?>>>{
          'dungeon_normal': <String, Map<String, Object?>>{
            '1001': <String, Object?>{'clearSec': 30, 'hpPct': 80},
          },
        },
      );
      await svc.putDefaultsTemplate(t);
      await svc.activateDefaultsTemplate('d5');
      expect(svc.defaultsFor('dungeon_normal', '1001'), <String, Object?>{
        'clearSec': 30,
        'hpPct': 80,
      });
      expect(svc.defaultsFor('dungeon_normal', '1002'), isEmpty);
      expect(svc.defaultsFor('dungeon_elite', '1001'), isEmpty);
    });

    test('导入文件里写了排除键也不生效（次数/扫荡/隐藏/关卡/道具）', () async {
      final t = DefaultsTemplate(
        id: 'd6',
        name: '乱写',
        categories: <String, Map<String, Map<String, Object?>>>{
          'dungeon_normal': <String, Map<String, Object?>>{
            '1001': <String, Object?>{
              'clearSec': 45,
              'mid': 1001,
              'times': 5,
              'sweep': true,
              'hidden': true,
              'consumptions': <Object?>[],
            },
          },
        },
      );
      await svc.putDefaultsTemplate(t);
      await svc.activateDefaultsTemplate('d6');
      final out = svc.defaultsFor('dungeon_normal', '1001');
      expect(out.keys.toList(), <String>['clearSec'],
          reason: '只留允许的字段：这些量由任务 / 存档现算，不做默认值');
    });

    test('putDefaultsLevel：整体替换该关卡那一档，不残留旧键；空值回内置', () async {
      final t = await svc.createDefaultsTemplate('逐图');
      await svc.activateDefaultsTemplate(t.id);
      final fullKeys = assetBuiltin.category('dungeon_normal').keys.toSet();

      await svc.putDefaultsLevel(t, 'dungeon_normal', '1001', <String, Object?>{
        'clearSec': 30,
        'bossPct': 70,
      });
      expect(svc.defaultsFor('dungeon_normal', '1001'), <String, Object?>{
        'clearSec': 30,
        'bossPct': 70,
      });

      // 第二次只给一个键（还混进一个排除键）→ 旧的 bossPct 不残留、times 被丢。
      await svc.putDefaultsLevel(t, 'dungeon_normal', '1001', <String, Object?>{
        'clearSec': 45,
        'times': 3,
      });
      expect(svc.defaultsFor('dungeon_normal', '1001'), <String, Object?>{
        'clearSec': 45,
      });

      // 写空 = 这一张图回到内置模板里的那一档（该资产没有 1001 → 这一档删掉）。
      await svc.putDefaultsLevel(
        t,
        'dungeon_normal',
        '1001',
        const <String, Object?>{},
      );
      expect(svc.defaultsFor('dungeon_normal', '1001'), isEmpty);
      expect(
        svc.defaultsTemplate(t.id)!.category('dungeon_normal').keys.toSet(),
        fullKeys,
        reason: '其它关卡仍在（全量模板不因一档改动丢数据）',
      );
    });

    test('新建默认值模板 = 复制内置全量资产', () async {
      final t = await svc.createDefaultsTemplate('新模板');
      expect(t.categories.length, assetBuiltin.categories.length);
      expect(t.category('dungeon_normal').length,
          assetBuiltin.category('dungeon_normal').length);
      expect(svc.defaultsTemplate(t.id)!.categories.length,
          assetBuiltin.categories.length, reason: '落盘的也是全量');
    });

    test('删除启用中的模板 → 回到内置模板', () async {
      await svc.putDefaultsTemplate(
        DefaultsTemplate(id: 'd3', name: '待删'),
      );
      await svc.activateDefaultsTemplate('d3');
      expect(svc.activeDefaultsTemplate.id, 'd3');
      await svc.removeTemplate(TemplateKind.defaults, 'd3');
      expect(svc.activeDefaultsTemplate.id, kBuiltinSteadyId);
      expect(settings.activeDefaultsTemplateId, kBuiltinSteadyId);
    });
  });

  group('落盘布局：一类一目录、一个模板一个文件', () {
    String path(TemplateKind kind, String name) =>
        '${templates.dirOf(kind).path}${Platform.pathSeparator}$name.json';

    test('方案模板 → templates/plans/<名称>.json', () async {
      final t = await svc.savePlanTemplate('日常全流程', planA());
      final f = File(path(TemplateKind.plan, '日常全流程'));
      expect(f.existsSync(), isTrue);
      expect(jsonDecode(f.readAsStringSync())['id'], t.id);
      // 方案目录里只有这一个模板文件（不再塞进一个汇总文件）。
      expect(templates.dirOf(TemplateKind.plan).listSync().length, 1);
    });

    test('默认值模板 → templates/defaults/<名称>.json（与方案彻底分开）', () async {
      final p = await svc.savePlanTemplate('同名', planA());
      final d = await svc.createDefaultsTemplate('同名');
      expect(File(path(TemplateKind.plan, '同名')).existsSync(), isTrue);
      expect(File(path(TemplateKind.defaults, '同名')).existsSync(), isTrue);
      expect(d.id, isNot(p.id));
      // 打开目录就是一份可直接导出的完整 JSON。
      final onDisk = File(path(TemplateKind.defaults, '同名')).readAsStringSync();
      final doc = svc.parseImport(onDisk);
      expect(doc.kind, TemplateKind.defaults);
      expect((doc as DefaultsTemplateDoc).defaults.categories.length,
          assetBuiltin.categories.length);
    });

    test('改名 → 文件跟着改名；重名自动补 -1', () async {
      await svc.savePlanTemplate('A', planA());
      final b = await svc.savePlanTemplate('A', planA());
      expect(b.name, 'A-1', reason: '同名不覆盖别人');
      expect(File(path(TemplateKind.plan, 'A')).existsSync(), isTrue);
      expect(File(path(TemplateKind.plan, 'A-1')).existsSync(), isTrue);

      final renamed = b.clone()..name = 'B';
      await svc.putPlanTemplate(renamed);
      expect(File(path(TemplateKind.plan, 'A-1')).existsSync(), isFalse);
      expect(File(path(TemplateKind.plan, 'B')).existsSync(), isTrue);
    });

    test('导出 = 拷落盘文件（文件名与原文一致）；内置模板退回信封序列化', () async {
      final d = await svc.createDefaultsTemplate('拷出去');
      final f = svc.exportFile(TemplateDocument.ofDefaults(d));
      expect(f.fileName, '拷出去.json');
      expect(
        f.content,
        File(path(TemplateKind.defaults, '拷出去')).readAsStringSync(),
        reason: '导出的就是磁盘上那份原文，不做转换',
      );

      final builtin = svc.exportFile(
        TemplateDocument.ofDefaults(
          svc.defaultsTemplate(kBuiltinSteadyId)!,
        ),
      );
      expect(builtin.fileName, '稳如老狗.json');
      expect(svc.parseImport(builtin.content).kind, TemplateKind.defaults);
    });

    test('删除 → 文件消失；导入按类型落各自目录', () async {
      final t = await svc.savePlanTemplate('待删', planA());
      await svc.removeTemplate(TemplateKind.plan, t.id);
      expect(File(path(TemplateKind.plan, '待删')).existsSync(), isFalse);

      await svc.importDocuments(<TemplateDocument>[
        TemplateDocument.ofPlan(
          PlanTemplate(id: 'imp_plan', name: '导入方案', steps: planA().steps),
        ),
        TemplateDocument.ofDefaults(
          DefaultsTemplate(
            id: 'imp_defaults',
            name: '导入默认值',
            categories: <String, Map<String, Map<String, Object?>>>{},
          ),
        ),
      ]);
      expect(File(path(TemplateKind.plan, '导入方案')).existsSync(), isTrue);
      expect(File(path(TemplateKind.defaults, '导入默认值')).existsSync(), isTrue);
    });
  });

  group('分类目录', () {
    test('20 个分类：刷图 13 + 其它 7，无兜底分类，只有 key/名称/分组', () {
      expect(kDefaultCategories.length, 20);
      expect(
        kDefaultCategories.where((c) => c.group == '刷图').length,
        13,
      );
      expect(
        kDefaultCategories.where((c) => c.group == '其它').length,
        7,
      );
      final keys = kDefaultCategories.map((c) => c.key).toSet();
      expect(keys.length, 20, reason: '分类 key 不能重复');
      expect(keys, isNot(contains('other')));
      // 走刷图编辑器的只有 11 类：活动BOSS 是任务、噩梦天树王由图由服务端每周抽定。
      expect(
        kDungeonRunCategoryKeys,
        kDefaultCategories
            .where(
              (c) =>
                  c.group == '刷图' &&
                  c.key != 'activity_boss' &&
                  c.key != 'dungeon_tree_king_nightmare',
            )
            .map((c) => c.key)
            .toSet(),
        reason: '刷图编辑器分类名单与目录一致',
      );
      expect(kDefaultCategories.map((c) => c.key), contains('activity_boss'));
      expect(
        kDefaultCategories.map((c) => c.key),
        contains('dungeon_tree_king_nightmare'),
      );
      for (final c in kDefaultCategories) {
        expect(c.title.trim(), isNotEmpty, reason: c.key);
      }
    });

    test('tab 分组：噩梦天树王并进天树王，其它玩法全部并进「其他」', () {
      final tabs = templateCategoryTabs;
      // 11 个刷图 tab + 1 个「其他」。
      expect(tabs.length, 12);
      expect(tabs.last.key, kOtherTemplateTabKey);
      expect(tabs.last.title, '其他');
      expect(tabs.last.categories.length, 8);
      final treeKing = tabs.where((t) => t.key == 'dungeon_tree_king').single;
      expect(
        treeKing.categories.map((c) => c.key),
        <String>['dungeon_tree_king', 'dungeon_tree_king_nightmare'],
      );
      // 每个分类都恰好落在一个 tab 里。
      final flat = <String>[
        for (final t in tabs)
          for (final c in t.categories) c.key,
      ];
      expect(flat.toSet(), kDefaultCategories.map((c) => c.key).toSet());
      expect(flat.length, kDefaultCategories.length, reason: '不能重复归组');
    });

    test('排除清单集中一处：关卡/次数/扫荡/隐藏/道具/难度 + 玩法选择', () {
      expect(kDefaultExcludedKeys, <String>{
        'mid',
        'times',
        'sweep',
        'hidden',
        'consumptions',
        // 活动 boss「挑战噩梦」不进模板：难度由任务自己的默认（开）决定（用户 2026-10-30）。
        'nightmare',
        // 玩法选择只在任务弹窗配，刷图设置不重复（用户 2026-11-05）。
        'sweepFirst',
        'autoNext',
        'layer',
      });
    });
  });

  group('分类判别', () {
    Object? Function(String) tablesOf(Map<String, Object?> t) => (name) => t[name];

    test('普通 / 精英 / 噩梦按 Dungeon.difficult 判别', () {
      final tables = tablesOf(<String, Object?>{
        'Dungeon': <String, Object?>{
          '100': <String, Object?>{'id': 100, 'difficult': 0},
          '200': <String, Object?>{'id': 200, 'difficult': 1},
          '300': <String, Object?>{'id': 300, 'difficult': 2},
        },
      });
      expect(categoryKeyOfLevel(tables, 100), 'dungeon_normal');
      expect(categoryKeyOfLevel(tables, 200), 'dungeon_elite');
      expect(categoryKeyOfLevel(tables, 300), 'dungeon_nightmare');
      expect(categoryKeyOfLevel(tables, 999), isNull, reason: '查不到不能瞎猜');
      expect(categoryKeyOfLevel(tables, 0), isNull);
    });

    test('玩法档按 DungeonHelper.type 判别', () {
      final tables = tablesOf(<String, Object?>{
        'DungeonHelper': <String, Object?>{
          '400101': <String, Object?>{'id': 400101, 'type': 3},
          '300101': <String, Object?>{'id': 300101, 'type': 25},
          '100011': <String, Object?>{'id': 100011, 'type': 1},
          '100101': <String, Object?>{'id': 100101, 'type': 8},
          '110011': <String, Object?>{'id': 110011, 'type': 13},
          '120011': <String, Object?>{'id': 120011, 'type': 21},
          '700101': <String, Object?>{'id': 700101, 'type': 4},
        },
      });
      expect(categoryKeyOfLevel(tables, 400101), 'dungeon_ten_yama');
      expect(categoryKeyOfLevel(tables, 300101), 'dungeon_pet_forest');
      expect(categoryKeyOfLevel(tables, 100011), 'dungeon_nine_tower');
      expect(categoryKeyOfLevel(tables, 100101), 'dungeon_nine_tower_elite');
      expect(categoryKeyOfLevel(tables, 110011), 'dungeon_four_symbols');
      expect(categoryKeyOfLevel(tables, 120011), 'dungeon_seven_treasure');
      expect(categoryKeyOfLevel(tables, 700101), 'dungeon_tree_king');
    });

    test('噩梦天树王翼链按关卡 id 段判别', () {
      final tables = tablesOf(<String, Object?>{});
      expect(categoryKeyOfLevel(tables, 700601), 'dungeon_tree_king_nightmare');
      expect(categoryKeyOfLevel(tables, 700603), 'dungeon_tree_king_nightmare');
      expect(categoryKeyOfLevel(tables, 700604), isNull);
    });

    test('其它任务类型 → 分类', () {
      expect(categoryKeyOfTask('arena'), 'arena');
      expect(categoryKeyOfTask('pet_arena'), 'arena');
      expect(categoryKeyOfTask('fu_lu_shou_fu'), 'fu_lu_shou');
      expect(categoryKeyOfTask('demon_tower'), 'demon_tower');
      expect(categoryKeyOfTask('card_house'), 'card_house');
      expect(categoryKeyOfTask('pet_trial'), 'pet_trial');
      expect(categoryKeyOfTask('star_maze'), 'star_maze');
      expect(categoryKeyOfTask('climb_high'), 'climb_high');
      expect(categoryKeyOfTask('challenge_mo_long'), 'activity_boss');
      expect(categoryKeyOfTask('gm_spar'), 'activity_boss');
      expect(categoryKeyOfTask('challenge_xing_tian'), 'activity_boss');
      expect(categoryKeyOfTask('challenge_bull_king'), 'activity_boss');
      expect(categoryKeyOfTask('speed_grow_boss'), 'activity_boss');
      expect(categoryKeyOfTask('dungeon_run'), isNull);
      expect(categoryKeyOfTask('forum_sign_in'), isNull, reason: '没有兜底分类');
    });

    test('categoryDefaultsOf：刷图看 mid，其它看任务类型', () {
      final tables = tablesOf(<String, Object?>{
        'Dungeon': <String, Object?>{
          '100': <String, Object?>{'id': 100, 'difficult': 0},
        },
      });
      expect(
        categoryDefaultsOf(
          'dungeon_run',
          <String, Object?>{'mid': 100},
          tables,
        ),
        'dungeon_normal',
      );
      expect(
        categoryDefaultsOf(
          'dungeon_run',
          <String, Object?>{'mid': 0},
          tables,
        ),
        isNull,
      );
      expect(
        categoryDefaultsOf('arena', const <String, Object?>{}, tables),
        'arena',
      );
    });
  });

  group('applyDefaultOverrides', () {
    const params = <TaskParam>[
      TaskParam(key: 'clearSec', label: '刷图时间', def: 60),
      TaskParam(key: 'bossPct', label: 'boss时间占比', def: 70),
      TaskParam(key: 'flag', label: '开关', kind: TaskParamKind.bool, def: true),
    ];

    test('只覆盖 schema 里已有的键，多余的覆盖值被忽略', () {
      final out = applyDefaultOverrides(params, <String, Object?>{
        'clearSec': 45,
        'notDeclared': 123,
      });
      expect(out.length, 3);
      expect(out[0].def, 45);
      expect(out[1].def, 70, reason: '没覆盖的保持任务原默认值');
      expect(out.every((p) => p.key != 'notDeclared'), isTrue);
      // 原列表不被就地修改。
      expect(params[0].def, 60);
    });

    test('按参数类型规整：字符串数字 → int，数字 → bool', () {
      final out = applyDefaultOverrides(params, <String, Object?>{
        'clearSec': '30',
        'flag': 0,
      });
      expect(out[0].def, 30);
      expect(out[2].def, isFalse);
    });

    test('缺省 / 空覆盖 → 原样返回', () {
      final out = applyDefaultOverrides(params, const <String, Object?>{});
      expect(out[0], same(params[0]), reason: '没覆盖的参数对象直接复用');
      expect(out.length, params.length);
    });
  });

  group('默认值模板：内置 JSON 资产就是全量数据', () {
    test('资产是「稳如老狗」，覆盖 20 个分类、每张图全字段', () {
      expect(assetBuiltin.id, kBuiltinSteadyId);
      expect(assetBuiltin.name, '稳如老狗');
      expect(
        assetBuiltin.categories.keys.toSet(),
        kDefaultCategories.map((c) => c.key).toSet(),
        reason: '20 个分类一个不缺',
      );
      for (final key in kDungeonRunCategoryKeys) {
        final levels = assetBuiltin.category(key);
        expect(levels, isNotEmpty, reason: '$key 至少要有一张图');
        for (final values in levels.values) {
          expect(values['clearSec'], isA<int>());
          expect(values['jitterSec'], isA<int>());
          expect(values.containsKey('intervalSec'), isTrue);
          expect(values.containsKey('hpPct'), isTrue);
          expect(values.containsKey('useMagicWeaponCnt'), isTrue);
          expect(values.containsKey('useBossCardCnt'), isTrue);
          expect(values.keys.any(kDefaultExcludedKeys.contains), isFalse);
        }
      }
    });

    test('启用模板 = 资产；新建模板 = 复制资产（不现算）', () async {
      expect(svc.defaultsTemplates().first, same(assetBuiltin));
      final cat = assetBuiltin.category('dungeon_normal');
      expect(cat, isNotEmpty);
      final first = cat.keys.first;
      expect(svc.defaultsFor('dungeon_normal', first)['clearSec'],
          cat[first]!['clearSec']);

      final t = await svc.createDefaultsTemplate('快刷');
      expect(t.category('dungeon_normal').length, cat.length,
          reason: '新建模板复制整份全量快照');
      expect(svc.defaultsTemplate(t.id)!.category('dungeon_normal').length,
          cat.length);
    });

    test('改一张图只改这一档，其余关卡仍是资产里的值', () async {
      final t = await svc.createDefaultsTemplate('快刷');
      final levels = assetBuiltin.category('dungeon_normal');
      final first = levels.keys.first;
      final second = levels.keys.elementAt(1);

      // 用户把第一张图改成 5 秒 —— 最初报的那个 bug 场景。
      await svc.putDefaultsLevel(t, 'dungeon_normal', first, <String, Object?>{
        'clearSec': 5,
        'jitterSec': 2,
      });
      final back = svc.defaultsTemplate(t.id)!;
      expect(back.level('dungeon_normal', first)['clearSec'], 5);
      expect(back.level('dungeon_normal', second)['clearSec'],
          levels[second]!['clearSec'], reason: '别的图不受影响');
      expect(back.categories.keys, contains('arena'), reason: '全量模板不缺分类');

      await svc.activateDefaultsTemplate(t.id);
      expect(svc.defaultsFor('dungeon_normal', first)['clearSec'], 5);
      expect(svc.defaultsFor('dungeon_normal', second)['clearSec'],
          levels[second]!['clearSec']);
    });

    test('导入按原样保存（不再自动补齐；全量只由「新建 = 复制内置」保证）', () async {
      final first = assetBuiltin.category('dungeon_normal').keys.first;
      await svc.importDocuments(<TemplateDocument>[
        TemplateDocument.ofDefaults(
          DefaultsTemplate(
            id: 'legacy',
            name: '手写模板',
            categories: <String, Map<String, Map<String, Object?>>>{
              'dungeon_normal': <String, Map<String, Object?>>{
                first: <String, Object?>{'clearSec': 5},
              },
            },
          ),
        ),
      ]);
      final back = svc.defaultsTemplate('legacy')!;
      expect(back.level('dungeon_normal', first)['clearSec'], 5);
      expect(back.category('dungeon_normal').length, 1,
          reason: '导入就是文件里那份，不替用户补别的关卡');
    });
  });

  group('连击分档 comboForClearSec', () {
    test('按总刷图时长分档', () {
      expect(comboForClearSec(200), (base: 500, jitter: 150));
      expect(comboForClearSec(150), (base: 500, jitter: 150));
      expect(comboForClearSec(149), (base: 300, jitter: 100));
      expect(comboForClearSec(100), (base: 300, jitter: 100));
      expect(comboForClearSec(99), (base: 200, jitter: 50));
      expect(comboForClearSec(60), (base: 200, jitter: 50));
      expect(comboForClearSec(59), (base: 100, jitter: 30));
      expect(comboForClearSec(30), (base: 100, jitter: 30));
      expect(comboForClearSec(29), (base: 50, jitter: 10));
      expect(comboForClearSec(1), (base: 50, jitter: 10));
    });
  });

  group('默认值模板：多内置 + 扫描语义', () {
    late TemplateService multi;
    setUp(() {
      multi = TemplateService(
        settings: settings,
        builtins: <DefaultsTemplate>[
          DefaultsTemplate(id: kBuiltinOnId, name: '开了', categories: const {})
              .markBuiltin(),
          DefaultsTemplate(
            id: kBuiltinFastId,
            name: '快的一批',
            categories: <String, Map<String, Map<String, Object?>>>{
              'arena': <String, Map<String, Object?>>{
                kSingleLevelKey: <String, Object?>{'clearSec': 20},
              },
            },
          ).markBuiltin(),
          DefaultsTemplate(
            id: kBuiltinSteadyId,
            name: '稳如老狗',
            categories: assetBuiltin.categories,
          ).markBuiltin(),
        ],
        store: templates,
      );
    });

    test('三个内置都在；按固定顺序 稳如老狗→快的一批→开了', () {
      final list = multi.defaultsTemplates();
      expect(list.where((t) => t.isBuiltin).length, 3);
      expect(
        list.where((t) => t.isBuiltin).map((t) => t.id).toList(),
        <String>[kBuiltinSteadyId, kBuiltinFastId, kBuiltinOnId],
      );
      expect(
        multi.builtinIds,
        <String>{kBuiltinSteadyId, kBuiltinFastId, kBuiltinOnId},
      );
    });

    test('内置不可删、写入忽略、导入带内置 id 跳过', () async {
      await multi.putDefaultsTemplate(
        DefaultsTemplate(id: kBuiltinSteadyId, name: '改坏'),
      );
      expect(multi.defaultsTemplate(kBuiltinSteadyId)!.name, '稳如老狗');
      await multi.removeTemplate(TemplateKind.defaults, kBuiltinSteadyId);
      expect(multi.defaultsTemplate(kBuiltinSteadyId), isNotNull);
      await multi.importDocuments(<TemplateDocument>[
        TemplateDocument.ofDefaults(
          DefaultsTemplate(id: kBuiltinFastId, name: '外来', categories: const {}),
        ),
      ]);
      expect(multi.defaultsTemplate(kBuiltinFastId)!.name, '快的一批');
    });

    test('停用 → 回到稳如老狗（按 id，不靠 null）', () async {
      await multi.activateDefaultsTemplate('d1');
      await multi.deactivateDefaultsTemplate();
      expect(multi.activeDefaultsTemplate.id, kBuiltinSteadyId);
    });

    test('新建模板基于当前选中派生', () async {
      await multi.activateDefaultsTemplate(kBuiltinFastId);
      final t = await multi.createDefaultsTemplate('我的');
      expect(t.category('arena').length, 1,
          reason: '从当前选中（快的一批）复制，不是从稳如老狗');
      expect(t.category('dungeon_normal'), isEmpty,
          reason: '快的一批这份只有 arena');
    });
  });

  group('默认值模板：重名自动补 -1/-2', () {
    test('新建同名默认值模板 → 第二个补 -1', () async {
      final a = await svc.createDefaultsTemplate('重名');
      final b = await svc.createDefaultsTemplate('重名');
      expect(a.name, '重名');
      expect(b.name, '重名-1');
      expect(a.id, isNot(b.id));
    });

    test('导入同名（异 id）默认值模板 → 第二个补 -1', () async {
      await svc.importDocuments(<TemplateDocument>[
        TemplateDocument.ofDefaults(
          DefaultsTemplate(
            id: 'imp_a',
            name: '导入重名',
            categories: <String, Map<String, Map<String, Object?>>>{},
          ),
        ),
      ]);
      await svc.importDocuments(<TemplateDocument>[
        TemplateDocument.ofDefaults(
          DefaultsTemplate(
            id: 'imp_b',
            name: '导入重名',
            categories: <String, Map<String, Map<String, Object?>>>{},
          ),
        ),
      ]);
      expect(svc.defaultsTemplate('imp_a')!.name, '导入重名');
      expect(svc.defaultsTemplate('imp_b')!.name, '导入重名-1');
    });
  });
}
