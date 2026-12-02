"""scripts/make-sample-reading-aozora-books.py の、注記の読み替えとページ分けを確かめる。

実行: python3 -m unittest discover -s scripts -p 'test_*.py'
"""

import importlib.util
import unittest
from pathlib import Path

# ファイル名にハイフンがあり import 文で読めないため、パスから読み込む
_spec = importlib.util.spec_from_file_location("make_books", Path(__file__).parent / "make-sample-reading-aozora-books.py")
make_books = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(make_books)


class MarkupTests(unittest.TestCase):
    """青空文庫の注記を、見本の本のルビの記法に読み替えることを確かめる。"""

    def test_縦棒の無いルビは前に続く漢字だけを親文字にする(self):
        self.assertEqual(make_books.markup("その日、天竺《てんじく》から"), "その日、｜天竺《てんじく》から")

    def test_縦棒のあるルビは書かれた親文字のまま(self):
        self.assertEqual(make_books.markup("｜御釈迦様《おしゃかさま》は"), "｜御釈迦様《おしゃかさま》は")

    def test_ルビでない注記は除く(self):
        self.assertEqual(make_books.markup("［＃３字下げ］一［＃「一」は中見出し］"), "一")

    def test_GAIJIにある外字は文字にしGAIJIに無い外字は止める(self):
        self.assertEqual(make_books.markup("※［＃「特のへん＋廴＋聿」、第3水準1-87-71］"), "犍")
        with self.assertRaises(SystemExit):
            make_books.markup("※［＃「口＋世」、第3水準1-14-87］")

    def test_ルビを除いた文は親文字だけ(self):
        self.assertEqual(make_books.visible("｜天竺《てんじく》から"), "天竺から")


class PaginateTests(unittest.TestCase):
    """段落をページの文字数の上限に収まるページに分けることを確かめる。"""

    def test_どのページも上限に収まり文字が欠けない(self):
        paragraphs = ["　" + "あいうえおかきくけこ。" * 30, "　" + "さしすせそ。" * 10]
        pages = make_books.paginate(paragraphs)
        self.assertGreater(len(pages), 1)
        for page in pages:
            self.assertLessEqual(make_books.page_cost(page), make_books.PAGE_CHARACTER_LIMIT)
        self.assertEqual("".join(pages).replace("\n", ""), "".join(paragraphs))

    def test_上限ちょうどの文は1ページに収まり1文字超えると2ページになる(self):
        at_limit = "あ" * (make_books.PAGE_CHARACTER_LIMIT - 1) + "。"
        self.assertEqual(make_books.paginate([at_limit]), [at_limit])
        self.assertEqual(len(make_books.paginate(["あ" * (make_books.PAGE_CHARACTER_LIMIT - 1) + "、い。"])), 2)

    def test_段落の区切りは文字数に数える(self):
        self.assertEqual(make_books.page_cost("あい\nう"), 3 + make_books.PARAGRAPH_BREAK_COST)


if __name__ == "__main__":
    unittest.main()
