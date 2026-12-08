"""五日登录：从最新配置读取奖励，手动领取一次，不自动重发。"""
import argparse,json
from datetime import datetime,timezone,timedelta
from pathlib import Path
from game_version import config_table_path
ROUTE='scene.activityHandler.getRechargeLandingReward'
ZONE=timezone(timedelta(hours=8))
COINS={'baoquan':'宝券','spirit':'灵魂','ticket':'点券','yuanbao':'元宝'}

def load_rewards():
    data=json.loads(config_table_path('RechargeLandingRewardUser').read_text(encoding='utf-8-sig'))
    if not isinstance(data,dict) or not data:raise ValueError('五日登录奖励配置为空')
    rows=[]
    for key,row in sorted(data.items(),key=lambda p:int(p[0])):
        day=int(key);count=int(row['count']);currency=str(row['subType'])
        if day!=len(rows)+1 or int(row['id'])!=day or count<=0:raise ValueError('奖励档位或数量无效')
        if row.get('type')!='coin' or currency not in COINS:raise ValueError('奖励类型尚未适配，未允许领取')
        rows.append({'day':day,'currency':currency,'count':count,'name':COINS[currency]})
    return rows

def reward_summary():
    try:return '最新配置：'+'；'.join('第%s天%s×%s'%(r['day'],r['name'],r['count']) for r in load_rewards())+'。最终以服务器返回为准。'
    except (OSError,ValueError,KeyError,TypeError):return '奖励配置未就绪，请更新后查询；不沿用写死的宝券奖励。'

def balance(info,currency,user=None):
    value=(user or {}).get(currency) if currency in ('ticket','yuanbao') else (info.get('baoquan') or {}).get('cnt') if currency=='baoquan' else info.get(currency)
    if value is None:raise RuntimeError('未下发%s余额，不能核对奖励'%COINS[currency])
    return int(value)

def status(info,now=None,rewards=None):
    rewards=load_rewards() if rewards is None else rewards
    state=info.get('rechargeLandingReward') or {};day=int(state.get('day') or 0)
    if not 0<=day<=len(rewards):raise RuntimeError('服务器返回的领取天数异常')
    stamp=state.get('lastGetTime');last=datetime.fromtimestamp(float(stamp)/1000,ZONE) if stamp else None
    today=(now or datetime.now(ZONE)).astimezone(ZONE).date()
    return {'day':day,'total':len(rewards),'last_date':last.date().isoformat() if last else None,
            'next_reward':rewards[day] if day<len(rewards) else None,
            'can_claim':day<len(rewards) and (last is None or last.date()<today)}

def wallet(flow):
    q=flow.request('connector.roleHandler.getUserInfo',{});user=q.get('user') or {}
    if q.get('code')!=200 or q.get('error') or any(user.get(k) is None for k in ('ticket','yuanbao')):raise RuntimeError('无法核对点券元宝，未继续领取')
    return user

def execute(flow,info,claim=False,refresh=None,now=None):
    rewards=load_rewards();before=status(info,now,rewards);reward=before['next_reward']
    print('[五日登录] 已领取%s/%s天；上次领取%s'%(before['day'],before['total'],before['last_date'] or '无'),flush=True)
    if reward:print('[五日登录] 配置奖励：%s×%s'%(reward['name'],reward['count']),flush=True)
    if not claim:
        print('[五日登录] '+('今日记录允许尝试，活动是否有效仍以服务器为准' if before['can_claim'] else '今日已领取或所有天数已领完'),flush=True)
        return {'before':before}
    if not before['can_claim']:return {'before':before,'skipped':True}
    if refresh is None:raise ValueError('领取必须提供状态刷新函数')
    current=refresh()
    if status(current,now,rewards)!=before:raise RuntimeError('领取记录已变化，请重新查询，未提交')
    user=wallet(flow);amount=balance(current,reward['currency'],user)
    if load_rewards()!=rewards:raise RuntimeError('奖励配置已变化，请重新查询，未提交')
    reply=flow.request(ROUTE,{})
    if not isinstance(reply,dict) or reply.get('code')!=200 or reply.get('error'):
        raise RuntimeError('领取失败：'+str((reply.get('error') or reply.get('code')) if isinstance(reply,dict) else '无有效回包'))
    if reply.get('consume'):raise RuntimeError('领奖出现非预期消耗，未重发，请核查')
    after_info=refresh();after=status(after_info,now,rewards);latest=wallet(flow)
    actual=balance(after_info,reward['currency'],latest)-amount
    expected={k:user[k]+(reward['count'] if k==reward['currency'] else 0) for k in ('ticket','yuanbao')}
    if after['day']!=before['day']+1 or actual!=reward['count'] or any(latest[k]!=v for k,v in expected.items()):
        raise RuntimeError('领奖核对异常：天数%s→%s，%s变化%s，预期%s；未重发，请查询状态'%(before['day'],after['day'],reward['name'],actual,reward['count']))
    print('[五日登录] 第%s天领取成功：%s +%s；点券元宝核对通过'%(after['day'],reward['name'],actual),flush=True)
    return {'before':before,'after':after,'reply':reply,'reward':reward,'actual':actual}

def main():
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--claim',action='store_true');args=parser.parse_args()
    from teacher_trial import connect,enter
    root=Path(__file__).resolve().parent
    account=json.loads((root/'account.local.json').read_text(encoding='utf-8-sig'));slot=int(account.get('record_index',0));flow=None
    try:
        print('[五日登录] 使用工具箱当前账号，存档槽%s'%slot,flush=True)
        flow,info=connect(account,slot)
        execute(flow,info,claim=args.claim,refresh=lambda:enter(flow,slot))
    finally:
        if flow:flow.disconnect()

if __name__=='__main__':main()
