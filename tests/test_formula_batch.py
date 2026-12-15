import json,sys,tempfile,unittest
from pathlib import Path
from unittest.mock import patch
from contextlib import ExitStack
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'app'))
import formula_batch as batch

class Flow:
    def request(self,*args,**kwargs):return {'code':200,'user':{'ticket':0,'yuanbao':20}}

class BatchTests(unittest.TestCase):
    def execute(self,initial=None,refine_skip=False,upgrade_fail=False,fire_change=False):
        self.stove={'id':1,'level':1,'fire':0,'openTime':0,'openStove':initial or {}}
        self.info={'_id':'test-record','bag':{'item':{'101':{'id':101,'count':2},'102':{'id':102,'count':0},'999':{'id':999,'count':7}}}}
        self.events=[];recipes={'1':{'id':1,'name':'A','stoveLevel':1,'successProp':101},'2':{'id':2,'name':'B','stoveLevel':1,'successProp':102}}
        tables={'Stove':recipes,'StoveHelper':{'1':{'stoveLevel':'1;2','danFangNum':'2;1'}}}
        def refine(flow,info,slot,recipe_id,**kwargs):
            self.events.append(('refine',recipe_id));self.assertFalse(kwargs['claim_rewards'])
            if refine_skip:return {'skipped':'no_recipe'}
            self.stove['openStove'][str(recipe_id)]={'0':1}
            pid=str(recipes[str(recipe_id)]['successProp']);self.info['bag']['item'][pid]['count']+=1
            if fire_change:self.stove['fire']=1
            return {'recipe':recipe_id}
        def upgrade(flow,route,params):
            self.events.append(('upgrade',));self.assertEqual(route,'scene.activityHandler.stoveUpgrade')
            if not upgrade_fail:self.stove['level']=2
            return {'code':200}
        def sell(flow,info,user,pid,amount,**kwargs):
            self.events.append(('sell',pid,amount));self.info['bag']['item'][str(pid)]['count']-=amount
            return {'verified':True},self.info,user
        with tempfile.TemporaryDirectory() as tmp,ExitStack() as stack:
            self.tmp=Path(tmp)
            stack.enter_context(patch('activity_availability.require_open'))
            stack.enter_context(patch.object(batch,'enter',return_value=self.info))
            stack.enter_context(patch.object(batch.af,'state',side_effect=lambda f:self.stove))
            stack.enter_context(patch.object(batch.af,'table',side_effect=tables.__getitem__))
            stack.enter_context(patch.object(batch.af,'wallet',return_value={'ticket':0,'yuanbao':20}))
            stack.enter_context(patch.object(batch.af,'run',side_effect=refine))
            stack.enter_context(patch.object(batch.af,'guarded',side_effect=upgrade))
            stack.enter_context(patch('bag_warehouse.sell',side_effect=sell))
            return batch.run(Flow(),self.info,0,report_dir=tmp)
    def test_order_and_sell_all_only_old_tier(self):
        result=self.execute()
        self.assertEqual(self.events,[('refine',1),('refine',2),('upgrade',),('sell',101,3),('sell',102,1)])
        self.assertEqual(self.info['bag']['item']['999']['count'],7)
        self.assertEqual(result['state']['level'],2)
    def test_existing_success_not_refined_again(self):
        self.execute({'1':{'0':1}})
        self.assertNotIn(('refine',1),self.events)
    def test_materials_short_never_upgrade_or_sell(self):
        result=self.execute(refine_skip=True)
        self.assertEqual(result,{'skipped':'no_recipe'});self.assertEqual(self.events,[('refine',1)])
    def test_upgrade_not_confirmed_never_sells(self):
        with self.assertRaises(RuntimeError):self.execute(upgrade_fail=True)
        self.assertFalse(any(x[0]=='sell' for x in self.events))
    def test_fire_changes_stops_before_upgrade(self):
        with self.assertRaises(RuntimeError):self.execute(fire_change=True)
        self.assertFalse(any(x[0] in ('upgrade','sell') for x in self.events))
    def test_wrong_fire_success_does_not_count(self):
        self.assertFalse(batch.completed({'fire':1,'openStove':{'1':{'0':1}}},{'id':1}))

if __name__=='__main__':unittest.main()
