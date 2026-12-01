"""Synthetic relic state/route checks; never connects to a game account."""
import copy
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'app'))
import relic_explore as relic

def config():
    rows={}
    for mid,event,cost in ((101,5,8),(102,5,8),(112,4,24),(222,1,16),(242,2,16),(272,3,16)):
        rows[str(mid)]=dict(id=mid,name=str(mid),prevId=0 if mid==101 else 101,
            nextId='102;112;222;242;272' if mid==101 else '-1',eventId=str(event),count=cost,receiveNum=-1 if mid<110 else 1)
    return {'RelicTreasure':rows,'RelicEvent':{str(n):dict(name=str(n),successDropId='1') for n in range(1,6)},
            'Drop':{'1':{'itemId':'9'}},'Prop':{'9':{'name':'synthetic reward'}}}

class RelicTests(unittest.TestCase):
    def test_nodes_respect_routes_rewards_and_limit(self):
        t=config();fresh={r['id']:r for r in relic.nodes(t,{})}
        self.assertTrue(fresh[101]['unlocked']);self.assertFalse(fresh[102]['unlocked'])
        done={r['id']:r for r in relic.nodes(t,{'101':{'win':1},'112':{'win':1,'rewardCnt':1}})}
        self.assertTrue(done[102]['unlocked']);self.assertTrue(done[112]['limited'])
        self.assertEqual(done[101]['rewards'],['synthetic reward'])

    def exercise(self,mid,*,timeout=False,insufficient=False,locked=False):
        data=config();node=next(r for r in relic.nodes(data,{'101':{'win':1}}) if r['id']==mid)
        if locked:node['unlocked']=False
        before=dict(actId=1,curId=101,pages=1 if insufficient else 100,nodes=[node])
        after=dict(before,curId=mid,pages=100-node['cost'])
        calls=[];sleeps=[]
        class Flow:
            def request(self,route,params):
                calls.append((route,params))
                if timeout:raise TimeoutError('synthetic unknown result')
                if route.endswith('beginRelicTreasure'):
                    return dict(code=200,eventId=data['RelicTreasure'][str(mid)]['eventId'])
                return dict(code=200,give=[])
        with tempfile.TemporaryDirectory() as folder, \
             patch.object(relic,'require_open'),patch.object(relic,'tables',return_value=data), \
             patch.object(relic,'wallet',return_value=dict(ticket=0,yuanbao=10)), \
             patch.object(relic,'query',side_effect=[copy.deepcopy(before),copy.deepcopy(after)]), \
             patch.object(relic,'enter',return_value={'relicTreasure':{'progress':{str(mid):{'win':1}}}}):
            if insufficient or locked:
                with self.assertRaises(ValueError):relic.explore(Flow(),0,'synthetic',mid,1,folder,sleep=sleeps.append)
                self.assertFalse(calls);return
            if timeout:
                with self.assertRaises(TimeoutError):relic.explore(Flow(),0,'synthetic',mid,1,folder,sleep=sleeps.append)
                with self.assertRaises(RuntimeError):relic.explore(Flow(),0,'synthetic',mid,1,folder,sleep=sleeps.append)
                self.assertEqual(len(calls),1);return
            relic.explore(Flow(),0,'synthetic',mid,1,folder,sleep=sleeps.append)
        self.assertEqual(calls,[('scene.activityHandler.beginRelicTreasure',{'id':mid}),('scene.activityHandler.endRelicTreasure',{'win':1})])
        self.assertEqual(sleeps,[] if node['ordinary'] else [10])

    def test_ordinary_flow(self):self.exercise(101)
    def test_four_special_flows_wait_ten_seconds(self):
        for mid in (112,222,242,272):
            with self.subTest(mid=mid):self.exercise(mid)
    def test_insufficient_pages_never_opens(self):self.exercise(112,insufficient=True)
    def test_locked_never_opens(self):self.exercise(102,locked=True)
    def test_unknown_result_blocks_retry(self):self.exercise(112,timeout=True)

if __name__=='__main__':unittest.main()
