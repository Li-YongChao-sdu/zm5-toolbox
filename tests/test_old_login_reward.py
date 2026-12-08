import copy,json,sys,tempfile,unittest
from pathlib import Path
from unittest.mock import patch
from datetime import datetime
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'app'))
import old_login_reward as module

def rewards(currency='spirit'):
    return [{'day':i,'currency':currency,'name':module.COINS[currency],'count':n} for i,n in enumerate((10,15,15,15,20),1)]

class Flow:
    def __init__(self,currency='spirit',mode='ok'):
        self.currency=currency;self.mode=mode;self.calls=[]
        self.info={'spirit':100,'baoquan':{'cnt':50},'rechargeLandingReward':{'day':0}}
        self.user={'ticket':0,'yuanbao':20}
    def refresh(self):return copy.deepcopy(self.info)
    def request(self,route,p):
        self.calls.append(route)
        if route=='connector.roleHandler.getUserInfo':return {'code':200,'user':dict(self.user)}
        self.assert_route(route)
        if self.mode=='timeout':raise TimeoutError()
        if self.mode=='reject':return {'code':500,'error':'已结束'}
        self.info['rechargeLandingReward']['day']+=1
        currency='baoquan' if self.mode=='mismatch' else self.currency
        if currency=='baoquan':self.info['baoquan']['cnt']+=10
        elif currency=='spirit':self.info['spirit']+=10
        else:self.user[currency]+=10
        return {'code':200,'give':[{'type':'coin','subType':currency,'count':10}]}
    def assert_route(self,r):
        if r!=module.ROUTE:raise AssertionError(r)

class RewardTests(unittest.TestCase):
    def execute(self,f,**kw):
        with patch.object(module,'load_rewards',return_value=rewards(f.currency)):
            return module.execute(f,f.refresh(),refresh=f.refresh,**kw)
    def test_new_spirit_reward_checks_spirit_balance(self):
        f=Flow();r=self.execute(f,claim=True)
        self.assertEqual(r['actual'],10);self.assertEqual(f.info['baoquan']['cnt'],50)
    def test_old_baoquan_config_still_works(self):
        f=Flow('baoquan');self.assertEqual(self.execute(f,claim=True)['actual'],10)
    def test_ticket_and_yuanbao_rewards_are_gains_not_spending(self):
        for c in ('ticket','yuanbao'):
            f=Flow(c);self.assertEqual(self.execute(f,claim=True)['actual'],10)
    def test_no_baoquan_field_is_required_for_spirit(self):
        f=Flow();del f.info['baoquan'];self.assertEqual(self.execute(f,claim=True)['actual'],10)
    def test_query_does_not_send_any_request(self):
        f=Flow();self.execute(f);self.assertEqual(f.calls,[])
    def test_claimed_all_days_skips(self):
        f=Flow();f.info['rechargeLandingReward']['day']=5
        self.assertTrue(self.execute(f,claim=True)['skipped']);self.assertEqual(f.calls,[])
    def test_already_claimed_today_skips(self):
        f=Flow();f.info['rechargeLandingReward']['lastGetTime']=int(datetime.now(module.ZONE).timestamp()*1000)
        self.assertTrue(self.execute(f,claim=True)['skipped']);self.assertEqual(f.calls,[])
    def test_rejection_timeout_mismatch_each_only_one_write(self):
        for mode in ('reject','timeout','mismatch'):
            f=Flow(mode=mode)
            with self.assertRaises((RuntimeError,TimeoutError)):self.execute(f,claim=True)
            self.assertEqual(f.calls.count(module.ROUTE),1)
    def test_missing_reward_balance_blocks_write(self):
        f=Flow();del f.info['spirit']
        with self.assertRaises(RuntimeError):self.execute(f,claim=True)
        self.assertNotIn(module.ROUTE,f.calls)
    def test_config_changes_before_commit_block_write(self):
        f=Flow()
        with patch.object(module,'load_rewards',side_effect=[rewards(),rewards('baoquan')]):
            with self.assertRaises(RuntimeError):module.execute(f,f.refresh(),claim=True,refresh=f.refresh)
        self.assertNotIn(module.ROUTE,f.calls)
    def test_reads_reward_currency_and_amount_from_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            p=Path(tmp)/'reward.json';p.write_text(json.dumps({'1':{'id':1,'count':7,'type':'coin','subType':'spirit'}}))
            with patch.object(module,'config_table_path',return_value=p):
                self.assertEqual(module.load_rewards()[0]['count'],7)
                self.assertIn('灵魂×7',module.reward_summary())

if __name__=='__main__':unittest.main()
