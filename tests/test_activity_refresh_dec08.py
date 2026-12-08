import ast
import json
from datetime import datetime, timedelta
from pathlib import Path
import unittest
from unittest.mock import patch
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'app'))
import fashion_validity as validity
import fashion_online as online
import game_version as version
import game_config_sync as sync
import activity_availability as calendar
import tempfile

NOW=datetime(2026,12,8,10,tzinfo=validity.BEIJING)
TABLES={'Common':{'1':{'dailyTaskSpecial':20230310,'dailyTaskCloseTime':'4834051199000'}},'DailyTaskHelper':{'20230310':{'continueTime':150}}}

class ValidityTests(unittest.TestCase):
    def check(self,begin,now=NOW):
        with patch.object(validity,'load',side_effect=lambda k:TABLES[k]):
            return validity.validity({'dailyTaskSpecial':{'startTime':int(begin.timestamp()*1000)}},now)
    def test_account_deadline_instead_of_permanent_or_global_date(self):
        self.assertEqual(self.check(datetime(2024,1,17,tzinfo=validity.BEIJING))['status'],'expired')
        self.assertEqual(self.check(datetime(2026,12,1,tzinfo=validity.BEIJING))['status'],'open')
    def test_deadline_is_end_of_local_day(self):
        begin=NOW-timedelta(days=150)
        row=self.check(begin)
        self.assertEqual(row['end'],'2026-12-08T23:59:59+08:00')
        self.assertEqual(self.check(begin,NOW.replace(hour=23,minute=59,second=59))['status'],'open')
        self.assertEqual(self.check(begin,NOW+timedelta(days=1))['status'],'expired')
    def test_missing_start_or_config_blocks_claim(self):
        self.assertEqual(validity.validity({})['status'],'unavailable')
        with patch.object(validity,'load',side_effect=KeyError()):
            self.assertEqual(validity.validity({'dailyTaskSpecial':{'startTime':1}})['status'],'unknown')
    def test_expired_online_task_even_status2_does_not_commit(self):
        from test_fashion_online import FakeFlow
        f=FakeFlow(stored=1200,status=2)
        with patch.object(online,'validity',return_value={'status':'expired','reason':'已结束','end':'past'}),patch.object(online,'target_seconds',return_value=1200):
            r=online.claim_online(f,f.info,0,wait=True,output=lambda *_:None,log=lambda *_:None)
        self.assertEqual(r['status'],'expired');self.assertFalse(f.commits())
    def test_expired_signin_no_network_request(self):
        app=Path(online.__file__).parent
        tree=ast.parse((app/'daily_auto.py').read_text(encoding='utf-8-sig'))
        node=next(n for n in tree.body if isinstance(n,ast.FunctionDef) and n.name=='claim_fashion_signin')
        ns={'print':lambda *_:None};exec(compile(ast.Module(body=[node],type_ignores=[]),'sign','exec'),ns)
        class NoFlow:
            def request(self,*a):raise AssertionError('expired signin must not send')
        with patch.object(validity,'validity',return_value={'status':'expired','reason':'已结束'}):ns['claim_fashion_signin'](NoFlow(),{})
    def test_weekly_config_due_without_waiting_eight_days(self):
        folder=Path('cg_config_out_cg1_20261130_1')
        self.assertTrue(version.config_is_stale(folder,NOW))
        self.assertFalse(version.config_is_stale(Path('cg_config_out_cg1_20261207_1'),NOW))
    def test_negative_cache_does_not_hide_whole_week_hotfixes(self):
        with patch.object(sync,'beijing_now',return_value=NOW):
            until=sync._next_check({'name':'cg1_20261207_1.swf'},Path('cg_config_out_cg1_20261207_1'))
        self.assertLessEqual(until,NOW+timedelta(hours=12))
    def test_gm_and_current_xie_rotation_from_updated_dates(self):
        with tempfile.TemporaryDirectory() as root:
            folder=Path(root)/'cg_config_out_cg1_20261207_1';folder.mkdir()
            rows={}
            for aid,mid,name,end in ((2090,'500120;500127','GM切磋','2026/12/28-23:59:59'),(1952,'500114;500115','挑战镜像_邪悟空','2026/12/14-23:59:59'),(1953,'500137;500138','挑战镜像_邪瑶瑶','2026/12/14-23:59:59')):
                rows[str(aid)]={'id':aid,'name':name,'dungeonId':mid,'shelfTime':'2026/12/1-23:59:59','underTime':end,'weekDay':'0;1;2;3;4;5;6'}
            for name in ('Activity','Pet','Shop','Dungeon','Prop'):
                (folder/(name+'.json')).write_text(json.dumps(rows if name=='Activity' else {'1':{}}),encoding='utf-8')
            states=calendar.availability_snapshot(NOW,root)
            for key in ('RUN_ACT_GM','RUN_ACT_XWUKONG','RUN_ACT_XYAOYAO'):self.assertEqual(states[key]['status'],'open')
            self.assertEqual(set(version.active_xie_switches(NOW,root)),{'RUN_ACT_XWUKONG','RUN_ACT_XYAOYAO'})
            self.assertEqual(calendar.availability_snapshot(NOW+timedelta(days=7),root)['RUN_ACT_XWUKONG']['status'],'expired')

if __name__=='__main__':unittest.main()
