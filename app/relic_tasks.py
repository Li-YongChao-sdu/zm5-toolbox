"""遗迹四项日常任务领奖；不进入寻宝、不消耗藏宝图残页。"""
import json
from activity_availability import require_open,availability_snapshot
from game_version import config_table_path
from teacher_trial import enter,checked

def claim(flow,slot):
    require_open('RUN_RELIC_TREASURE')
    act=availability_snapshot()['RUN_RELIC_TREASURE']['id']
    tasks=json.loads(config_table_path('RelicTask').read_text(encoding='utf-8-sig'))
    tasks=sorted((r for r in tasks.values() if str(r.get('activityId'))==str(act)),key=lambda r:r['order'])
    if len(tasks)!=4:raise RuntimeError('遗迹本期四项任务配置不完整，停止')
    def wallet():
        user=checked(flow.request('connector.roleHandler.getUserInfo',{}),'余额')['user']
        result={k:user.get(k) for k in ('ticket','yuanbao')}
        if any(v is None for v in result.values()):raise RuntimeError('余额不完整')
        return result
    def query():
        rows=checked(flow.request('scene.questHandler.getQuestList',{}),'遗迹任务').get('quest')
        if not isinstance(rows,list):raise RuntimeError('任务列表缺失')
        return {str(r['id']):r for r in rows if isinstance(r,dict) and 'id' in r}
    before=wallet();claimed=[];pending=[]
    for task in tasks:
        row=query().get(str(task['id']))
        status=(row or {}).get('status')
        if status==3:
            print('[遗迹任务] 已领取，跳过：'+task['describe'],flush=True);continue
        if status!=2:
            pending.append(task['describe'])
            print('[遗迹任务] 前置未完成，未领奖：'+task['describe'],flush=True);continue
        require_open('RUN_RELIC_TREASURE')
        if wallet()!=before:raise RuntimeError('余额变化，停止')
        reply=checked(flow.request('scene.questHandler.commitQuest',{'qId':task['id']}),'遗迹任务领奖')
        if reply.get('consume') or wallet()!=before:raise RuntimeError('遗迹领奖出现消耗或余额变化，停止')
        after=query().get(str(task['id']))
        if not after or after.get('status')!=3:raise RuntimeError('遗迹领奖标志未确认，不重发')
        claimed.append(task['id'])
        print('[遗迹任务] 已领取：%s；奖励%s'%(task['describe'],reply.get('give',[])),flush=True)
    return {'claimed':claimed,'pending':pending}
