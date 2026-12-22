"""上古丹方：补齐本重火当前炉阶→升一阶→出售旧炉阶成品。"""
import hashlib,json,time,os
from pathlib import Path
import ancient_formula as af
from teacher_trial import enter

REPORTS=Path(__file__).parent/'ancient_formula_reports'

def completed(stove,recipe):
    progress=(stove.get('openStove') or {}).get(str(recipe['id']),{})
    fire=int(stove['fire'])
    value=progress.get(str(fire),0) if isinstance(progress,dict) else progress[fire] if isinstance(progress,list) and fire<len(progress) else 0
    return int(value or 0)==1

def run(flow,info,slot,report_dir=None):
    from activity_availability import require_open
    require_open(af.KEY)
    info=enter(flow,slot);stove=af.state(flow)
    identity=info.get('_id')
    if not identity:raise RuntimeError('无法核实当前存档')
    folder=Path(report_dir or REPORTS);folder.mkdir(exist_ok=True,parents=True)
    path=folder/(hashlib.sha256(str(identity).encode()).hexdigest()[:20]+'.json')
    if path.exists():
        previous=json.loads(path.read_text(encoding='utf-8'))
        if previous.get('pending'):
            if previous['pending'].get('action')=='sell':
                # 出售失败不阻塞后续炼丹：清理旧出售待核对记录，按当前背包重新判断。
                previous['pending']=None
                path.write_text(json.dumps(previous,ensure_ascii=False,indent=2),encoding='utf-8')
            else:
                raise RuntimeError('上次写请求结果待核对，未自动重发；记录：'+str(path))
    level=int(stove['level']);fire=int(stove['fire'])
    recipes=sorted((r for r in af.table('Stove').values() if int(r['stoveLevel'])==level),key=lambda r:int(r['id']))
    helper=af.table('StoveHelper')['1'];tiers=[int(x) for x in helper['stoveLevel'].split(';')]
    if not recipes or level not in tiers:raise RuntimeError('当前炉阶配方不完整')
    expected=int(helper['danFangNum'].split(';')[tiers.index(level)])
    if len(recipes)!=expected:raise RuntimeError('当前炉阶丹方数量与配置不符')
    report={'activity':stove['id'],'level':level,'fire':fire,'steps':[],'pending':None}
    def save():
        tmp=path.with_suffix('.tmp');tmp.write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf-8');tmp.replace(path)
    def pending(action,**details):report['pending']={'action':action,**details};save()
    def done(action,**details):report['steps'].append({'action':action,**details});report['pending']=None;save()
    save()
    if float(stove['openTime'])>time.time()*1000:
        print('[上古丹方] 升炉冷却中，跳过，不付费清除',flush=True)
        return {'skipped':'cooldown'}
    for recipe in recipes:
        stove=af.state(flow)
        if int(stove['level'])!=level or int(stove['fire'])!=fire:
            print('[上古丹方] 炉阶或火候已变化，停止；下次按实时状态继续',flush=True)
            return {'skipped':'state_changed'}
        if completed(stove,recipe):continue
        pending('refine',recipe=int(recipe['id']))
        result=af.run(flow,info,slot,recipe_id=int(recipe['id']),claim_rewards=False)
        if result.get('skipped'):
            done('skipped',recipe=recipe['name'],reason=result['skipped'])
            return result
        if not completed(af.state(flow),recipe):raise RuntimeError('该配方尚未成功，未继续升级或出售')
        done('refine',recipe=recipe['name'])
    stove=af.state(flow)
    if int(stove['level'])!=level or int(stove['fire'])!=fire or not all(completed(stove,r) for r in recipes):
        raise RuntimeError('本重火丹方未齐或状态变化，未升级出售')
    if level<max(tiers):
        require_open(af.KEY);pending('upgrade',level=level)
        af.guarded(flow,'scene.activityHandler.stoveUpgrade',{})
        upgraded=af.state(flow)
        if int(upgraded['level'])!=level+1:raise RuntimeError('升炉后等级不符，未出售')
        done('upgrade',before=level,after=int(upgraded['level']),openTime=upgraded['openTime'])
    else:
        done('max_level',level=level)
        print('[上古丹方] 已是最高炉阶，无下一阶可升；出售本阶成品',flush=True)
    # 仅销售本次完成的旧炉阶配方成品；出售失败只记录并跳过，不阻塞后续炼丹。
    from bag_warehouse import sell
    sold=[];failed=[]
    for recipe in recipes:
        info=enter(flow,slot);pid=int(recipe['successProp']);amount=af.count(info,pid)
        if amount<=0:continue
        require_open(af.KEY)
        before=af.wallet(flow)
        user=flow.request('connector.roleHandler.getUserInfo',{}).get('user') or {}
        try:
            result,after_info,_=sell(flow,info,user,pid,amount,password=os.environ.get('ZM5_FORMULA_PASSWORD',''),refresh=lambda:enter(flow,slot))
        except Exception as exc:
            failed.append({'name':recipe['name'],'count':amount,'reason':str(exc)})
            print('[上古丹方] %s 出售失败，已跳过继续：%s' % (recipe['name'],exc),flush=True)
            break
        if not result.get('verified') or af.wallet(flow)!=before:
            reason='服务器要求二级密码' if result.get('needs_password') else '出售核对未通过'
            failed.append({'name':recipe['name'],'count':amount,'reason':reason})
            print('[上古丹方] %s 出售失败（%s），已跳过继续' % (recipe['name'],reason),flush=True)
            if result.get('needs_password'):
                break
            continue
        sold.append({'name':recipe['name'],'count':amount})
        done('sell',name=recipe['name'],count=amount)
    if failed:
        report['sell_failed']=failed
        done('sell_failed',items=failed)
    report['finished']=True;save()
    print('[上古丹方] 本重火当前阶全部完成，升炉与出售结束：'+json.dumps(sold,ensure_ascii=False),flush=True)
    if failed:
        print('[上古丹方] 有 %d 项成品未售出：%s' % (len(failed),json.dumps(failed,ensure_ascii=False)),flush=True)
    return {'level_before':level,'state':af.state(flow),'sold':sold,'sell_failed':failed}
