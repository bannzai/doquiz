"""scripts/collect-quality-check-corpus.py の、作品の選び方と本文の取り出し方を確かめる。

実行: python3 -m unittest discover -s scripts -p 'test_*.py'
"""

import importlib.util
import unittest
from pathlib import Path

# ファイル名にハイフンがあり import 文で読めないため、パスから読み込む
_spec = importlib.util.spec_from_file_location("collect_corpus", Path(__file__).parent / "collect-quality-check-corpus.py")
collect_corpus = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(collect_corpus)


def index_row(**overrides):
    """青空文庫の作品の一覧の 1 行 (選んでよい作品の値) に `overrides` を重ねて返す。"""
    row = {
        "作品ID": "000001",
        "作品名": "作品",
        "副題": "",
        "役割フラグ": "著者",
        "文字遣い種別": "新字新仮名",
        "作品著作権フラグ": "なし",
        "人物著作権フラグ": "なし",
        "公開日": "2020-01-01",
        "テキストファイルURL": "https://www.aozora.gr.jp/cards/000001/files/1_ruby.zip",
        "分類番号": "NDC 914",
        "姓": "著者",
        "名": "一",
        "没年月日": "1930-01-01",
        "図書カードURL": "https://www.aozora.gr.jp/cards/000001/card1.html",
    }
    return {**row, **overrides}


class AozoraLineTests(unittest.TestCase):
    """青空文庫の本文の 1 行から、ルビと注記を除いた文を取り出すことを確かめる。"""

    def test_ルビと注記を除く(self):
        self.assertEqual(collect_corpus.plain_aozora_line("｜御釈迦様《おしゃかさま》は天竺《てんじく》から［＃「から」に傍点］"), "御釈迦様は天竺から")

    def test_面区点の外字は文字にする(self):
        self.assertEqual(collect_corpus.plain_aozora_line("※［＃「特のへん＋廴＋聿」、第3水準1-87-71］陀多"), "犍陀多")

    def test_Unicodeの外字は文字にする(self):
        self.assertEqual(collect_corpus.plain_aozora_line("※［＃「口＋世」、U+546D、12-3］く"), "呭く")

    def test_文字にできない外字がある行は使わない(self):
        self.assertIsNone(collect_corpus.plain_aozora_line("※［＃「てへん＋劣」、111-12］る"))

    def test_空になる行は使わない(self):
        self.assertIsNone(collect_corpus.plain_aozora_line("［＃改ページ］"))
        self.assertIsNone(collect_corpus.plain_aozora_line("　"))


class AozoraSelectionTests(unittest.TestCase):
    """青空文庫の作品の一覧から、選んでよい作品だけを選ぶことを確かめる。"""

    def test_分類番号から本文の種類を決める(self):
        self.assertEqual(collect_corpus.aozora_category("NDC 913"), "小説")
        self.assertEqual(collect_corpus.aozora_category("NDC 914"), "随筆・記録")
        self.assertEqual(collect_corpus.aozora_category("NDC 289"), "評論・実用・講演")
        self.assertEqual(collect_corpus.aozora_category("NDC 702 721"), "評論・実用・講演")

    def test_児童書と詩歌と戯曲と分類の無い作品は選ばない(self):
        self.assertIsNone(collect_corpus.aozora_category("NDC K913"))
        self.assertIsNone(collect_corpus.aozora_category("NDC 911"))
        self.assertIsNone(collect_corpus.aozora_category("NDC 912"))
        self.assertIsNone(collect_corpus.aozora_category(""))

    def test_著作権が残る作品と旧字旧仮名と翻訳と期日より後の公開は選ばない(self):
        rows = [
            index_row(作品ID="000001"),
            index_row(作品ID="000002", 作品著作権フラグ="あり"),
            index_row(作品ID="000003", 人物著作権フラグ="あり"),
            index_row(作品ID="000004", 文字遣い種別="旧字旧仮名"),
            index_row(作品ID="000005", 公開日="2099-01-01"),
            index_row(作品ID="000006"),
            index_row(作品ID="000006", 役割フラグ="翻訳者", 姓="訳者"),
            index_row(作品ID="000007", 分類番号="NDC 911"),
            index_row(作品ID="000008", テキストファイルURL="https://www.aozora.gr.jp/cards/000001/files/8.html"),
        ]
        self.assertEqual([row["作品ID"] for row in collect_corpus.eligible_aozora_works(rows)], ["000001"])

    def test_選ぶ順は入力の順によらない(self):
        rows = [index_row(作品ID=f"{number:06}") for number in range(1, 30)]
        self.assertEqual(
            [row["作品ID"] for row in collect_corpus.eligible_aozora_works(rows)],
            [row["作品ID"] for row in collect_corpus.eligible_aozora_works(list(reversed(rows)))],
        )


class ParagraphTests(unittest.TestCase):
    """段落の並びを、上限の文字数と目次の扱いに合わせて切ることを確かめる。"""

    def test_上限を超えない所までの段落を返す(self):
        self.assertEqual(collect_corpus.capped_paragraphs(["一二三", "四五六", "七八九"], 7), ["一二三", "四五六"])

    def test_上限ちょうどの段落は返す(self):
        self.assertEqual(collect_corpus.capped_paragraphs(["一二三", "四五六"], 6), ["一二三", "四五六"])

    def test_最初の段落だけで超える時は句点の後で切る(self):
        self.assertEqual(collect_corpus.capped_paragraphs(["一文目。二文目。三文目。"], 9), ["一文目。二文目。"])

    def test_最初の文だけで超える時は何も返さない(self):
        self.assertEqual(collect_corpus.capped_paragraphs(["長い一文目です。"], 3), [])

    def test_目次で始まる本文は最初の長い段落の前までを除く(self):
        body = "本文" * 25
        self.assertEqual(collect_corpus.without_table_of_contents(["目次", "序", "一 読書", body, "短い"]), [body, "短い"])

    def test_目次で始まらない本文はそのまま返す(self):
        self.assertEqual(collect_corpus.without_table_of_contents(["序", "本文"]), ["序", "本文"])


class WhitePaperTests(unittest.TestCase):
    """環境白書の節のページから、本文の段落だけを取り出すことを確かめる。"""

    def test_本文の段落だけを取り出し図と脚注とパンくずを除く(self):
        parser = collect_corpus.WhitePaperSectionParser()
        parser.feed(
            """
        <html><body><div class="header"><p>ヘッダーの文</p></div>
        <div class="hakusho">
          <div class="crumb"><p>環境省＞白書</p></div>
          <h3 class="part1">第1節　危機と課題</h3>
          <p>世界の平均気温は上昇しています（<span class="fig">図1-1-1</span>）。</p>
          <div class="figblock"><img src="a.gif" alt="図"/><p>図の説明</p></div>
          <p>デコ活応援団※2に参画する。</p>
          <p>資料：気象庁</p>
          <div class="chu"><p>※2 脚注の文</p></div>
        </div>
        <div class="footer"><p>フッターの文</p></div></body></html>
        """
        )
        self.assertEqual(parser.title, "第1節　危機と課題")
        self.assertEqual(
            collect_corpus.white_paper_paragraphs(parser.paragraphs),
            ["世界の平均気温は上昇しています。", "デコ活応援団に参画する。"],
        )


if __name__ == "__main__":
    unittest.main()
