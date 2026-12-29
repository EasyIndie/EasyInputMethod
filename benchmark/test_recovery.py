import unittest
from recover import play, plans
from batch import word_samples
from recovery_report import validate_steps


class RecoveryTests(unittest.TestCase):
    def test_decisions(self):
        for initial,expected in [
                ([("月报",False)],["word"]),
                ([("eerb",True),("月报",False)],["word","confirm"]),
                ([("eerb",True),("鄂erb",True),("",False),("月",False),("月rb",True),("月报",False)],
                 ["word","confirm","cancel","letter","letter","choose"]),
                ([("错字",False),("",False),("月",False),("月报",False)],
                 ["word","erase","letter","letter"])]:
            steps=[]
            def send(keys,stage):
                text,marked=initial[len(steps)]
                steps.append(stage)
                if stage=="erase":
                    self.assertEqual(keys,"delete;delete")
                return dict(text=text,marked=marked)
            play(send,"eerb:eee,rb","月报",False)
            self.assertEqual(steps,expected)

    def test_feedback_must_match(self):
        row=dict(steps=[dict(keys="gfwr",stage="word",text="环境保护",marked=False,seen=4)],
                 keys="gfwr:ggi,fuj,wk,rynt",expected="环境保护",round=0,stable=True,
                 record=dict(text="环境保护",marked_at_end=False,keys_seen=4))
        self.assertTrue(validate_steps(row)["ok"])
        for bad in [dict(stable=False),dict(steps=[]),dict(round=1)]:
            with self.assertRaises(ValueError):
                validate_steps({**row,**bad})

    def test_pairing(self):
        cases=plans(word_samples())
        self.assertEqual(cases[-1],("second","ytfy2","义务教育"))
        self.assertEqual(len(cases),14)
        for _,keys,target in cases[1:-1]:
            word,letters=keys.split(":")
            self.assertEqual(len(word),4)
            self.assertEqual(len(letters.split(",")),len(target))
