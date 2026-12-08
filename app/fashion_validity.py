"""永久时装玉珠活动的存档有效期；不上传或修改活动开始时间。"""
import json
from datetime import datetime, timedelta, timezone
from game_version import config_table_path

BEIJING = timezone(timedelta(hours=8))

def load(name):
    return json.loads(config_table_path(name).read_text(encoding='utf-8-sig'))

def validity(info, now=None):
    now = now or datetime.now(BEIJING)
    now = now.replace(tzinfo=BEIJING) if now.tzinfo is None else now.astimezone(BEIJING)
    start = (info.get('dailyTaskSpecial') or {}).get('startTime')
    if not start:
        return {'status':'unavailable','reason':'当前存档没有永久时装玉珠活动','end':''}
    try:
        common = load('Common')['1']
        helper = load('DailyTaskHelper')[str(common['dailyTaskSpecial'])]
        days = int(helper['continueTime'])
        if days <= 0:raise ValueError('有效天数异常')
        begin = datetime.fromtimestamp(int(start)/1000, BEIJING)
        # 对齐旧AS DailyTaskManager.overTime -> DateModelManager.getNighttime。
        end = (begin + timedelta(days=days)).replace(hour=23,minute=59,second=59,microsecond=0)
        close = int(common.get('dailyTaskCloseTime') or 0)
        if close > 0:end = min(end, datetime.fromtimestamp(close/1000, BEIJING))
    except (OSError, ValueError, KeyError, TypeError, OverflowError):
        return {'status':'unknown','reason':'玉珠活动有效期配置缺失或无效，请更新配置后再试','end':''}
    status = 'expired' if now > end else 'future' if now < begin else 'open'
    reason = ('玉珠活动已结束（有效期至%s）'%end.strftime('%Y-%m-%d %H:%M:%S') if status=='expired'
              else '玉珠活动尚未开始' if status=='future' else '')
    return {'status':status,'reason':reason,'start':begin.isoformat(),'end':end.isoformat(),'days':days}
