"""手动遗迹选格：特殊事件等待10秒提交成功，与日常任务领奖分离。"""
import argparse,json,contextlib,io,time
from datetime import datetime
from pathlib import Path
from game_version import config_table_path
from activity_availability import require_open,availability_snapshot
from teacher_trial import connect,enter,checked
from bag_warehouse import quantity
ROOT=Path(__file__).resolve().parent

def tables():
    return {name:json.loads(config_table_path(name).read_text(encoding='utf-8-sig'))
            for name in ('RelicTreasure','RelicEvent','Drop','Prop')}

def nodes(data,progress):
    unlocked={str(r['id']) for r in data['RelicTreasure'].values() if r['prevId']==0}
    for key in progress:
        row=data['RelicTreasure'].get(str(key))
        if row:
            unlocked.add(str(key));unlocked.update(x for x in str(row['nextId']).split(';') if x!='-1')
    result=[]
    for key,row in sorted(data['RelicTreasure'].items(),key=lambda kv:int(kv[0])):
        rewards=[];events=[]
        for eid in str(row['eventId']).split(';'):
            event=data['RelicEvent'][eid];events.append(event['name'])
            for dropid in str(event['successDropId']).split(';'):
                drop=data['Drop'].get(dropid,{})
                for pid in str(drop.get('itemId','-1')).split(';'):
                    if pid!='-1':
                        name=data['Prop'].get(pid,{}).get('name','道具'+pid)
                        if name not in rewards:rewards.append(name)
        record=progress.get(key) or {}
        maximum=int(row['receiveNum']);won=int(record.get('rewardCnt',0))
        limited=maximum>=0 and won>=maximum
        ordinary=all(int(x)>=5 for x in str(row['eventId']).split(';'))
        result.append(dict(id=int(key),name=row['name'],cost=int(row['count']),next=str(row['nextId']),
            prev=int(row['prevId']),rewards=rewards,events=events,ordinary=ordinary,
            unlocked=key in unlocked,limited=limited,
            status='次数已用完' if limited else '已探索' if record else '已解锁' if key in unlocked else '未解锁'))
    return result

def query(flow,slot,account):
    info=enter(flow,slot);relic=info.get('relicTreasure')
    if not isinstance(relic,dict):raise RuntimeError('缺少遗迹状态')
    activity=availability_snapshot()['RUN_RELIC_TREASURE']
    if str(relic.get('id'))!=str(activity['id']):raise RuntimeError('存档与配置期次不一致')
    return dict(account=account,slot=slot,actId=activity['id'],curId=relic.get('curId',0),
                pages=quantity(info,'bag','101048055'),nodes=nodes(tables(),relic.get('progress') or {}))

def wallet(flow):
    u=checked(flow.request('connector.roleHandler.getUserInfo',{}),'余额')['user']
    w={k:u.get(k) for k in ('ticket','yuanbao')}
    if any(v is None for v in w.values()):raise RuntimeError('余额缺失')
    return w

def explore(flow,slot,account,mid,act_id,folder=None,sleep=time.sleep):
    require_open('RUN_RELIC_TREASURE')
    folder=Path(folder or ROOT/'relic_explore_reports');folder.mkdir(exist_ok=True,parents=True)
    for old in folder.glob('*.private.json'):
        d=json.loads(old.read_text(encoding='utf-8'))
        if d.get('account')==account and d.get('slot')==slot and (d.get('review') or any(r['phase'] in ('pending','uncertain') for r in d['requests'])):
            raise RuntimeError('存在未确认寻宝记录，请先核对：'+str(old))
    state=query(flow,slot,account)
    if state['actId']!=act_id:raise ValueError('活动期次变化，请重新查询')
    node=next((r for r in state['nodes'] if r['id']==mid),None)
    if not node or not node['unlocked'] or node['limited']:raise ValueError('格子未解锁或次数用完')
    if state['pages']<node['cost']:raise ValueError('藏宝图残页不足')
    before=wallet(flow);report=dict(account=account,slot=slot,before=state,requests=[],review=False)
    path=folder/(datetime.now().strftime('%Y%m%d_%H%M%S_%f')+'.private.json')
    def save():path.write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf-8')
    def request(route,params):
        row=dict(route=route,params=params,phase='pending');report['requests'].append(row);save()
        try:reply=flow.request(route,params)
        except Exception:row['phase']='uncertain';save();raise
        row.update(phase='returned',reply=reply);save();return checked(reply,'遗迹寻宝')
    try:
        reply=request('scene.activityHandler.beginRelicTreasure',{'id':mid})
        report['review']=True;save()
        allowed={int(x) for x in str(tables()['RelicTreasure'][str(mid)]['eventId']).split(';')}
        if wallet(flow)!=before or int(reply.get('eventId',0)) not in allowed:raise RuntimeError('余额或事件异常，未结算')
        if any(str(x.get('subType')) in ('ticket','yuanbao','gem') for x in reply.get('consume',[]) if isinstance(x,dict)):raise RuntimeError('出现付费消耗，停止')
        if not node['ordinary']:
            print('[遗迹寻宝] 特殊格开局成功，等待10秒后提交成功结算。',flush=True)
            sleep(10)
            require_open('RUN_RELIC_TREASURE')
            if wallet(flow)!=before:raise RuntimeError('等待后余额变化，停止')
        result=request('scene.activityHandler.endRelicTreasure',{'win':1})
        after=query(flow,slot,account);info=enter(flow,slot)
        record=(info.get('relicTreasure',{}).get('progress') or {}).get(str(mid),{})
        if wallet(flow)!=before or state['pages']-after['pages']!=node['cost'] or not record.get('win') or int(after['curId'])!=mid:
            raise RuntimeError('余额、残页或进度未通过核对，不重发')
        report.update(review=False,after=after,result=result);save()
        print('[遗迹寻宝] 已完成%s；残页%s→%s；奖励%s'%(node['name'],state['pages'],after['pages'],result.get('give',[])),flush=True)
        return after
    finally:save()

def main():
    p=argparse.ArgumentParser();p.add_argument('--action',choices=['query','explore'],default='query')
    p.add_argument('--account');p.add_argument('--slot',type=int);p.add_argument('--act-id',type=int);p.add_argument('--id',type=int)
    args=p.parse_args();a=json.loads((ROOT/'account.local.json').read_text(encoding='utf-8-sig'));slot=int(a['record_index']);name=str(a['username']);flow=None
    if args.action=='explore' and (args.account!=name or args.slot!=slot):raise ValueError('账号或槽位变化，请重新查询')
    require_open('RUN_RELIC_TREASURE')
    try:
        with contextlib.redirect_stdout(io.StringIO()):flow,_=connect(a,slot)
        state=explore(flow,slot,name,args.id,args.act_id) if args.action=='explore' else query(flow,slot,name)
        print('__RELIC_EXPLORE_STATE__'+json.dumps(state,ensure_ascii=False),flush=True)
    finally:
        if flow:flow.disconnect()

if __name__=='__main__':main()
