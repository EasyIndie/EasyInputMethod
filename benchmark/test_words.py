import unittest
from batch import adapted, word_tasks
from words import split_words


class WordTests(unittest.TestCase):
    def test_automatic_and_manual(self):
        data=dict(text="地铁 天气", keys_seen=10, marked_at_end=False,
                  commit_ends=[[4,2],[5,3],[10,5]],
                  callbacks=[dict(index=i,kind="commit") for i in (4,5,10)])
        keys="fbqr gdrn "
        self.assertEqual(adapted(keys,data),"fbqrgdrn ")
        self.assertEqual(split_words(keys,data),["地铁 ","天气"])
        for change in (dict(marked_at_end=True),dict(text="地铁 天气。"),dict(callbacks=[])):
            with self.assertRaises(ValueError):
                split_words(keys,{**data,**change})

    def test_words(self):
        self.assertEqual(len(word_tasks()),9)
        self.assertTrue(all(len(k)==45 for _,k,_ in word_tasks()[1:]))

    def test_two_pass_preserves_empty_slot(self):
        data=dict(text="合并", keys_seen=10, marked_at_end=False,
                  commit_ends=[[10,2]],callbacks=[dict(index=10,kind="commit")])
        self.assertEqual(split_words("abcd efgh ",data),["","合并"])
        self.assertEqual(adapted("abcd efgh ",data),"abcd efgh ")

    def test_segmentation(self):
        from lexicon import minimum
        costs={"甲":1,"乙":1,"甲乙":4}
        self.assertEqual(minimum("甲乙",costs),(4,2))
        self.assertIsNone(minimum("甲丙",costs))

    def test_no_table_filter(self):
        from collections import Counter
        from batch import word_samples
        self.assertEqual(Counter(d for d,_,_ in word_samples()),
                         {"聊天":18,"工作":18,"开发":18,"长词":18})
