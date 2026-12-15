import sys,unittest
from pathlib import Path
from unittest.mock import patch
from datetime import datetime
APP=Path(__file__).resolve().parents[1]/'app'
if not APP.is_dir():APP=Path(r'C:\Users\huawei\Documents\Trae-CN\temp_20261030_02\zm5-toolbox\app')
sys.path.insert(0,str(APP))
import ancient_formula as af
import activity_availability as av
from game_version import BEIJING

class SeasonalTests(unittest.TestCase):
    def test_real_activity_links(self):
        s=av.availability_snapshot(datetime(2026,12,15,12,tzinfo=BEIJING))
        self.assertEqual((s[af.KEY]['id'],s['RUN_BEAST_INVASION']['id']),(2092,2093))
        self.assertEqual(s[af.KEY]['status'],'open')
        self.assertEqual(s['RUN_BEAST_INVASION']['status'],'open')
    def test_expiry(self):
        for key in (af.KEY,'RUN_BEAST_INVASION'):
            self.assertEqual(av.availability_snapshot(datetime(2027,1,5,tzinfo=BEIJING))[key]['status'],'expired')
    def test_recipe_real_config(self):
        recipe=af.table('Stove')['9001001'];helper=af.table('StoveHelper')['1']
        ids,items=af.recipe_items({'level':1,'fire':0},recipe,helper)
        self.assertEqual(items,[2,1,4,2]);self.assertEqual(len(ids),4)
    def test_rank_mismatch(self):
        with self.assertRaises(ValueError):af.recipe_items({'level':2,'fire':0},af.table('Stove')['9001001'],af.table('StoveHelper')['1'])
    def test_unknown_fire(self):
        with self.assertRaises(ValueError):af.recipe_items({'level':1,'fire':6},af.table('Stove')['9001001'],af.table('StoveHelper')['1'])
    def test_paid_delta_stops(self):
        class Flow:
            def request(self,r,p):return {'code':200}
        with patch.object(af,'wallet',side_effect=[{'ticket':10,'yuanbao':0},{'ticket':9,'yuanbao':0}]):
            with self.assertRaises(RuntimeError):af.guarded(Flow(),'scene.activityHandler.stoveRefine',{'items':[1,1,1,1]})
    def test_timeout_never_retries(self):
        class Flow:
            calls=0
            def request(self,r,p):self.calls+=1;raise TimeoutError()
        flow=Flow()
        with patch.object(af,'wallet',return_value={'ticket':0,'yuanbao':0}):
            with self.assertRaises(TimeoutError):af.guarded(flow,'scene.activityHandler.stoveRefine',{'items':[1,1,1,1]})
        self.assertEqual(flow.calls,1)
    def test_claim_only_ready_current_tasks(self):
        class Flow:
            def request(self,r,p):return {'code':200,'quest':[{'id':1,'state':2},{'id':2,'state':1},{'id':3,'state':2}]}
        tables={'StoveHelper':{'1':{'activityId':2092}},'StoveTask':{'1':{'id':1,'activityId':2092},'2':{'id':2,'activityId':2092},'3':{'id':3,'activityId':1}}}
        with patch.object(af,'table',side_effect=tables.__getitem__),patch.object(av,'require_open'),patch.object(af,'guarded',return_value={'code':200,'quest':{'id':1,'state':3}}) as call:
            self.assertEqual(af.claim_ready(Flow()),1);self.assertEqual(call.call_count,1)
            self.assertEqual(call.call_args.args[2],{'qId':1})
    def test_cooldown_no_refine(self):
        with patch.object(af,'state',return_value={'level':1,'fire':0,'openTime':9999999999999}),patch.object(af,'table',return_value={'1':{}}),patch.object(af,'claim_ready',return_value=0),patch.object(af,'guarded') as write:
            self.assertEqual(af.run(object(),{},0)['skipped'],'cooldown');write.assert_not_called()

if __name__=='__main__':unittest.main()
