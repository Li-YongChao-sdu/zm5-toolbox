"""遗迹寻宝显示与执行固定收尾，不连接游戏。"""
import sys,unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'app'))
from my_daily_execution import ordered_tasks,FINISH
from my_daily_ui import ordered_favorites,PINNED_TASKS

class RelicOrderTests(unittest.TestCase):
    def test_display_matches_execution_regardless_of_input_order(self):
        for keys in [
            ['RUN_RELIC_TREASURE','ordinary','RUN_LIVENESS','RUN_FLUSHOU'],
            ['RUN_LIVENESS','RUN_FLUSHOU','RUN_RELIC_TREASURE','ordinary'],
            ['ordinary','RUN_FLUSHOU','RUN_LIVENESS','RUN_RELIC_TREASURE']]:
            expected=['RUN_FLUSHOU','ordinary','RUN_RELIC_TREASURE','RUN_LIVENESS']
            self.assertEqual(ordered_tasks(keys),expected)
            self.assertEqual(ordered_favorites(keys),expected)

    def test_online_tasks_before_relic_liveness_after_relic(self):
        keys=['RUN_RELIC_TREASURE','RUN_LIVENESS','RUN_FASHION_ONLINE','ordinary']
        expected=['ordinary','RUN_FASHION_ONLINE','RUN_RELIC_TREASURE','RUN_LIVENESS']
        self.assertEqual(ordered_tasks(keys),expected)
        self.assertEqual(ordered_favorites(keys),expected)

    def test_relic_is_optional_deduplicated_and_in_queue_finish(self):
        self.assertIn('RUN_RELIC_TREASURE',FINISH)
        self.assertIn('RUN_RELIC_TREASURE',PINNED_TASKS)
        for order in (ordered_tasks,ordered_favorites):
            self.assertEqual(order(['ordinary']),['ordinary'])
            self.assertEqual(order(['RUN_RELIC_TREASURE','ordinary','RUN_RELIC_TREASURE']),['ordinary','RUN_RELIC_TREASURE'])
