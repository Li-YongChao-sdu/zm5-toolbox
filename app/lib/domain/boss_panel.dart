/// world_boss_model.py::build_panel 的属性合成。缺配置时拒绝创建模型。
const bossPanelAttributes = ['atk','hpMax','mpMax','phyDef','critical','hit','dodge',
  'toughness','lucky','guardian','reHP','reMP'];
Map _m(Object? v)=>v is Map?v:const {};
double _n(Object? v)=>double.tryParse('$v')??0;
List<String> _split(Object? v)=>v is List?v.map((e)=>'$e').toList():v==null||v==''?[]:'$v'.split(';');
List<double> _numbers(Object? v)=>_split(v).map(_n).toList();

Map<String,Object?> buildBossPanel(Map info,Map Function(String) table) {
  final names=['PowerAttribute','Equipment','Fashion','FashionSuit','FashionExtract',
    'Prop','EquExtract','Role','Wing','Heart','HeartLev','Medical'];
  final tables=<String,Map>{};
  for(final name in names){final data=table(name);if(data.isEmpty)throw StateError('$name 配置未就绪');tables[name]=data;}
  Map<String,Object?>? best;double bestPower=-1;
  for(final pk in ['p1','p2']) {
    final player=_m(info[pk]);if(_n(player['atk'])<=0)continue;
    final level=_n(player['level']).toInt();if(level<=0)throw StateError('角色等级未就绪');
    final total={for(final attr in bossPanelAttributes)attr:_n(player[attr])};
    void add(String attr,num value){if(total.containsKey(attr))total[attr]=total[attr]!+value;}
    final equipments=_m(player['equipments']).values.whereType<Map>().toList();
    final fashionIds=<String>[];var jewelLevel=0;
    final extract=_m(tables['FashionExtract']!['1']);
    final basicAtt=_numbers(extract['basicAtt']);final suitAtt=_numbers(extract['suitAtt']);
    for(final item in equipments) {
      if(item['part']=='pet'||item['type']==1||item['type']=='1')continue;
      final fashion=item['type']=='fashion';final id='${item['id']}';
      final il=_n(item['level']).toInt();final growthLevel=fashion?il%6:il;
      if(fashion){fashionIds.add(id);jewelLevel=_n(item['baoZhuLv']).toInt();}
      final cfg=_m(tables['Equipment']![id]??tables['Fashion']![id]);
      for(final attr in bossPanelAttributes){
        final base=_n(item[attr]);if(base==0)continue;
        add(attr,base);final growth=_n(cfg['${attr}Add'])*growthLevel;
        if(growth!=0){add(attr,growth);
          if(fashion&&jewelLevel>=0&&jewelLevel<basicAtt.length)add(attr,((base+growth)*basicAtt[jewelLevel]).round());}
      }
      for(final gem in _m(item['inlay']).values){
        if(gem is Map){for(final attr in bossPanelAttributes){add(attr,_n(gem[attr]));}continue;}
        final prop=_m(tables['Prop']!['$gem']);final attr='${prop['attributeV1']}';
        final value=_n(prop['attributeV2']);add(attr,value);
        final equExtract=_m(item['extract']);final lev=_n(equExtract['level']).toInt();
        if(lev>0){final values=_numbers(_m(tables['EquExtract']!['${cfg['equExtractId']??1}'])[attr]);
          if(values.isNotEmpty)add(attr,value*values[lev.clamp(0,values.length-1)]);}
      }
      for(final attr in bossPanelAttributes){add(attr,_n(_m(_m(item['recast'])[attr])['add']));add(attr,_n(_m(item['train'])[attr]));}
    }
    final role=_m(tables['Role']!['${player['charId']}']);
    for(final attr in bossPanelAttributes){add(attr,_n(role['${attr}Add'])*(level-1));}
    for(final raw in tables['FashionSuit']!.values){final suit=_m(raw);
      final have=_split(suit['relateFashionId']).where(fashionIds.contains).length;
      final needs=_split(suit['fashionNum']),attrs=_split(suit['attr']),values=_split(suit['value']);
      for(var i=0;i<needs.length;i++){
        if(have<_n(needs[i]))continue;
        final aa=i<attrs.length?attrs[i].split(','):<String>[];
        final vv=i<values.length?values[i].split(','):<String>[];
        for(var j=0;j<aa.length;j++){final v=j<vv.length?_n(vv[j]):0.0;add(aa[j],v);
          if(jewelLevel>=0&&jewelLevel<suitAtt.length)add(aa[j],(v*suitAtt[jewelLevel]).round());}
      }
    }
    for(final item in equipments){if(item['part']=='wing'){
      final cfg=_m(tables['Wing']!['${item['id']}_${item['level']}']);add('${cfg['attributeT']}',_n(cfg['attributeV']));break;}}
    for(final group in _m(player['secretSkill']).values){for(final raw in _m(group).values){final skill=_m(raw);
      if(skill['equip']==1){for(final attr in bossPanelAttributes){add(attr,_n(skill[attr]));}}}}
    for(final entry in _m(player['heart']).entries){
      final base=_m(tables['Heart']!['${entry.key}']);final growth=_m(tables['HeartLev']!['${entry.key}_${entry.value}']);
      add('${base['attributeT']}',_n(growth['attributeV']));
    }
    for(final entry in _m(player['medical']).entries){final cfg=_m(tables['Medical']!['${entry.key}']);
      add('${cfg['attributeT1']}',_n(cfg['attributeV1'])*_n(entry.value));}
    for(final raw in _m(info['formation']).values){final flag=_m(raw);for(final attr in bossPanelAttributes){add(attr,_n(flag[attr]));}}
    final powerCfg=_m(tables['PowerAttribute']!['1']);
    final rounded={for(final attr in bossPanelAttributes)attr:total[attr]!.round()};
    final power=bossPanelAttributes.fold<double>(0,(sum,attr)=>sum+rounded[attr]!*_n(powerCfg[attr]));
    if(power>bestPower){bestPower=power;best={...rounded,'level':level,'charId':player['charId'],'_pk':pk,'_power':power};}
  }
  if(best==null)throw StateError('角色攻击属性未就绪');
  return best;
}
