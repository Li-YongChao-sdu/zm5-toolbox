"""上古丹方限时活动：配置配比炼制、已完成任务领奖；不接付费路由。"""
import argparse,json,time
from pathlib import Path
from game_version import config_table_path
from teacher_trial import checked,enter

KEY='RUN_ANCIENT_FORMULA'
def table(name):
    return json.loads(config_table_path(name).read_text(encoding='utf-8-sig'))

def wallet(flow):
    user=checked(flow.request('connector.roleHandler.getUserInfo',{}),'核对钱包')['user']
    return {k:int(user[k]) for k in ('ticket','yuanbao')}

def guarded(flow,route,params):
    before=wallet(flow)
    # 不自动重发任何写请求；超时或异常交给调用方停止。
    reply=flow.request(route,params)
    after=wallet(flow)
    if after!=before or (isinstance(reply,dict) and any(x.get('subType') in ('ticket','yuanbao') for x in reply.get('consume') or [])):
        raise RuntimeError('点券元宝发生非预期变化，停止且不重发')
    return checked(reply,route)

def state(flow):
    from activity_availability import require_open
    require_open(KEY)
    value=checked(flow.request('scene.activityHandler.getStove',{}),'查询上古丹方').get('stove')
    if not isinstance(value,dict) or not all(k in value for k in ('id','level','fire','openTime','openStove')):
        raise RuntimeError('上古丹方状态不完整')
    if int(value['id'])!=int(table('StoveHelper')['1']['activityId']):
        raise RuntimeError('服务器活动ID与当前配置不符')
    return value

def recipe_items(stove,recipe,helper):
    level=int(stove['level']);fire=int(stove['fire'])
    if int(recipe['stoveLevel'])!=level:raise ValueError('配方与当前炉阶不符')
    fires=[int(x) for x in str(recipe['fireLevel']).split(';')]
    if fire not in fires:raise ValueError('当前火候没有对应配方')
    items=[int(x) for x in str(recipe['propNum']).split(';')[fires.index(fire)].split(',')]
    props=[int(x) for x in str(helper['propId']).split(',')]
    maximum=int(str(helper['inputPropMaxNum']).split(';')[level-1])
    if len(items)!=4 or len(props)!=4 or min(items)<0 or not 0<sum(items)<=maximum:
        raise ValueError('材料配比或炉阶上限无效')
    return props,items

def count(info,item):
    return sum(int(v.get('count') or 0) for k,v in ((info.get('bag') or {}).get('item') or {}).items()
               if isinstance(v,dict) and str(v.get('id',k))==str(item))

def claim_ready(flow):
    from activity_availability import require_open
    require_open(KEY)
    active=int(table('StoveHelper')['1']['activityId'])
    ids={str(v['id']) for v in table('StoveTask').values() if int(v['activityId'])==active}
    quests=checked(flow.request('scene.questHandler.getQuestList',{}),'查询丹方任务').get('quest')
    if not isinstance(quests,list):raise RuntimeError('未读到有效丹方任务列表')
    n=0
    for quest in quests:
        if str(quest.get('id')) in ids and int(quest.get('state',quest.get('status',0)))==2:
            require_open(KEY)
            reply=guarded(flow,'scene.questHandler.commitQuest',{'qId':int(quest['id'])})
            if int((reply.get('quest') or {}).get('state',(reply.get('quest') or {}).get('status',0)))!=3:
                raise RuntimeError('领奖状态未确认，停止且不重发')
            n+=1
    print('[上古丹方] 已领取%s项已完成任务'%n,flush=True)
    return n

def run(flow,info,slot,recipe_id=0,claim_only=False,claim_rewards=True):
    stove=state(flow);helper=table('StoveHelper')['1'];recipes=table('Stove')
    print('[上古丹方] 炉阶%s；火候%s；冷却时间戳%s'%(stove['level'],stove['fire'],stove['openTime']),flush=True)
    claimed=claim_ready(flow) if claim_rewards else 0
    if claim_only:return {'claimed':claimed}
    if float(stove['openTime'])>time.time()*1000:
        print('[上古丹方] 仍在冷却，跳过；不花点券清除',flush=True);return {'skipped':'cooldown'}
    # 领奖后重新读取状态和背包；仅炼一次，避免自动耗尽活动材料。
    stove=state(flow);info=enter(flow,slot)
    opened=stove['openStove']
    if not isinstance(opened,dict):raise RuntimeError('配方完成状态异常')
    available=[]
    for r in sorted(recipes.values(),key=lambda r:int(r['id'])):
        if int(r['stoveLevel'])!=int(stove['level']):continue
        if recipe_id and int(r['id'])!=int(recipe_id):continue
        progress=opened.get(str(r['id']),{})
        done=progress.get(str(stove['fire']),0) if isinstance(progress,dict) else progress[int(stove['fire'])] if isinstance(progress,list) and len(progress)>int(stove['fire']) else 0
        if not recipe_id and int(done or 0)==1:continue
        props,items=recipe_items(stove,r,helper)
        if all(count(info,p)>=n for p,n in zip(props,items)):available.append((r,props,items))
    if not available:
        print('[上古丹方] 当前没有材料足够的匹配配方，跳过；不购买材料、不自动升炉',flush=True)
        return {'skipped':'no_recipe'}
    recipe,props,items=available[0]
    bag=info.get('bag') or {};prop_table=table('Prop')
    for target in (recipe['successProp'],helper['failProp']):
        target=str(target)
        if count(info,target)>0:continue
        consume=bool(int(prop_table[target].get('isConsume') or 0))
        capacity=bag.get('consumablesBagMax' if consume else 'itemBagMax')
        used=sum(1 for v in (bag.get('item') or {}).values() if isinstance(v,dict) and int(v.get('count') or 0)>0 and bool(int(v.get('isConsume') or 0))==consume)
        if capacity is None or used>=int(capacity):
            raise RuntimeError('奖励背包空间不足或容量不明，未炼制')
    before={p:count(info,p) for p in props}
    product_before=count(info,recipe['successProp'])
    print('[上古丹方] %s：items=%s，仅炼一次'%(recipe['name'],items),flush=True)
    from activity_availability import require_open
    require_open(KEY)
    reply=guarded(flow,'scene.activityHandler.stoveRefine',{'items':items})
    fresh=enter(flow,slot)
    if any(before[p]-count(fresh,p)!=n for p,n in zip(props,items)):
        raise RuntimeError('炼制材料变化与配比不符，停止且不重发')
    updated=state(flow)
    from formula_batch import completed
    if not completed(updated,recipe) or count(fresh,recipe['successProp'])!=product_before+1:
        raise RuntimeError('炼制成品或成功记录未确认，停止且不重发')
    print('[上古丹方] 服务器返回奖励：'+json.dumps(reply.get('give') or [],ensure_ascii=False),flush=True)
    if claim_rewards:claimed+=claim_ready(flow)
    return {'recipe':recipe['name'],'state':updated,'claimed':claimed}

def main():
    p=argparse.ArgumentParser();p.add_argument('--action',choices=['query','batch','refine','claim'],default='query');p.add_argument('--recipe',type=int,default=0);args=p.parse_args()
    account=json.loads((Path(__file__).parent/'account.local.json').read_text(encoding='utf-8-sig'));slot=int(account.get('record_index',0));flow=None
    try:
        from teacher_trial import connect
        flow,info=connect(account,slot)
        if args.action=='query':
            stove=state(flow);props=table('Prop');helper=table('StoveHelper')['1']
            print('[上古丹方] '+json.dumps(stove,ensure_ascii=False),flush=True)
            for r in table('Stove').values():
                if int(r['stoveLevel'])!=int(stove['level']):continue
                ids,nums=recipe_items(stove,r,helper)
                print('%s %s：%s'%(r['id'],r['name'],'；'.join('%s %s/%s'%(props[str(i)]['name'],count(info,i),n) for i,n in zip(ids,nums))),flush=True)
        elif args.action=='batch':
            from formula_batch import run as batch
            batch(flow,info,slot)
        else:run(flow,info,slot,args.recipe,args.action=='claim')
    finally:
        if flow:flow.disconnect()

if __name__=='__main__':main()
