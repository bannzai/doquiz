#!/usr/bin/env python3
"""青空文庫のテキストのファイルから、見本の本の定義 Doquiz/DeveloperMenu/SampleReadingAozoraBooks.swift を作る。

開発者メニューの見本の読書の画面 (Doquiz/DeveloperMenu/SampleReadingView.swift) がこの本を出し、
品質チェック (documents/quality-check-macos.md) が録画から抽出した本文をここに書いたページと比べる。
ページは決まった規則だけで作る (モデルを通さない) ため、同じ入力のファイルからは同じ Swift のファイルができる。

使い方:
  python3 scripts/make-sample-reading-aozora-books.py <取得した zip のディレクトリ> > Doquiz/DeveloperMenu/SampleReadingAozoraBooks.swift

ディレクトリには AOZORA_BOOKS の zip を置く (各本の file_url から取得する)。
青空文庫収録ファイルの取り扱い規準 (https://www.aozora.gr.jp/guide/kijyunn.html 。2026-12-02 に読んだ) では、
著作権の切れた作品のファイルは自由に複製でき、作品名・著者名・底本・入力者名・校正者名・日付などの情報を
削除しないことが希望されている。この情報は、各本の奥付のページ (colophonLines) に全部残す。
"""

import io
import re
import sys
import unicodedata
import zipfile
from pathlib import Path

# ファイルを取得した日。Swift のファイルに取得した日として書く。
RETRIEVED_DATE = "2026-12-02"

# 1 ページの文字数の上限 (ルビを除いて数える)。段落の区切りは、その行の残りが空くため PARAGRAPH_BREAK_COST 文字と数える。
# 170 と 10 は、ルビを付けて横書きと縦書きのどちらでも iPhone 17 の本文の枠に収まる量 (DoquizTests/SampleReadingBookTests.swift で確かめる)。190 では 4 ページが 1〜3 文字はみ出した (CI の run 46817411615)。
PAGE_CHARACTER_LIMIT = 170
PARAGRAPH_BREAK_COST = 10

# 抜き出した範囲にある外字 (JIS X 0208 に無い文字) の注記と、その文字。文字は注記の JIS X 0213 の面区点番号の文字。
GAIJI = {
    "※［＃「特のへん＋廴＋聿」、第3水準1-87-71］": "\u728d",  # 犍
}

# 各本の character_count (抜き出す本文の文字数) は 3000 にした。1 ページ 170 文字ほどで 21〜26 ページになり、
# 1 回の読書で作る問いが 800 文字ごとに 1 問 (Doquiz/Quiz/QuestionPlan.swift) の 3〜4 問になる量で、録画 1 本が 2〜3 分に収まるため。
AOZORA_BOOKS = [
    {
        "id": "gakumon",
        "zip": "47061_ruby_28378.zip",
        "card_url": "https://www.aozora.gr.jp/cards/000296/card47061.html",
        "file_url": "https://www.aozora.gr.jp/cards/000296/files/47061_ruby_28378.zip",
        "genre": "実用・啓蒙",
        "writing_direction": "horizontal",
        "shows_ruby": True,
        # 初編の前半だけを使う。
        "start": "「天は人の上に人を造らず",
        "character_count": 3000,
        "table_of_contents": ["初編", "二編　人は同等なること", "三編　国は同等なること", "四編　学者の職分を論ず"],
        "index_terms": ["実学", "分限", "自由独立", "貴賤", "西洋"],
    },
    {
        "id": "kagakusha",
        "zip": "2359_ruby_4688.zip",
        "card_url": "https://www.aozora.gr.jp/cards/000042/card2359.html",
        "file_url": "https://www.aozora.gr.jp/cards/000042/files/2359_ruby_4688.zip",
        "genre": "随筆・評論",
        "writing_direction": "vertical",
        "shows_ruby": True,
        "start": "　私に親しいある老科学者が",
        "character_count": 3000,
        "table_of_contents": ["科学者とあたま", "茶わんの湯", "電車と風呂"],
        "index_terms": ["富士", "錯覚", "パラドックス", "迂愚者", "向上心"],
    },
    {
        "id": "kojinshugi",
        "zip": "772_ruby_33099.zip",
        "card_url": "https://www.aozora.gr.jp/cards/000148/card772.html",
        "file_url": "https://www.aozora.gr.jp/cards/000148/files/772_ruby_33099.zip",
        "genre": "講演",
        "writing_direction": "horizontal",
        "shows_ruby": False,
        "start": "　私は今日初めてこの学習院",
        "character_count": 3000,
        "table_of_contents": ["私の個人主義", "現代日本の開化", "道楽と職業"],
        "index_terms": ["学習院", "岡田", "講演", "早稲田", "十一月二十五日"],
    },
    {
        "id": "kumonoito",
        "zip": "92_ruby_164.zip",
        "card_url": "https://www.aozora.gr.jp/cards/000879/card92.html",
        "file_url": "https://www.aozora.gr.jp/cards/000879/files/92_ruby_164.zip",
        "genre": "小説",
        "writing_direction": "vertical",
        "shows_ruby": True,
        "start": "　ある日の事でございます。",
        "character_count": 3000,
        "table_of_contents": ["一", "二", "三"],
        "index_terms": ["極楽", "蓮池", "地獄", "蜘蛛の糸", "血の池"],
    },
]

KANJI = r"[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff々〆〇ヶヵ\U00020000-\U0002ffff]"
RUBY_WITH_BAR = re.compile(r"｜([^｜《》]+)《([^《》]+)》")
RUBY_WITHOUT_BAR = re.compile(r"(" + KANJI + r"+|[\u30a0-\u30ff]+|[\u3041-\u309f]+|[A-Za-zＡ-Ｚａ-ｚ0-9０-９]+)《([^《》]+)》")
ANNOTATION = re.compile(r"［＃[^］]*］")


def read_aozora_text(zip_path: Path) -> str:
    """青空文庫の zip の中のテキストのファイルを、Shift_JIS (CP932) から読んで返す。"""
    with zipfile.ZipFile(zip_path) as archive:
        name = next(name for name in archive.namelist() if name.endswith(".txt"))
        return io.TextIOWrapper(archive.open(name), encoding="cp932").read().replace("\r\n", "\n")


def body_and_colophon(text: str):
    """青空文庫のテキストを、本文 (記号の説明の後から底本の前まで) と、奥付の行 (底本以降) に分けて返す。"""
    body, colophon = text.split("-------------------------------------------------------\n", 2)[2].split("\n底本：", 1)
    return body, ("底本：" + colophon).strip().split("\n")


def markup(text: str) -> str:
    """青空文庫のルビを見本の本のルビの記法 (｜親文字《ルビ》) にし、ほかの注記を除いた文を返す。外字は GAIJI の文字にし、GAIJI に無い外字があれば止める。"""
    for gaiji, character in GAIJI.items():
        text = text.replace(gaiji, character)
    text = ANNOTATION.sub("", text)
    if "※" in text:
        raise SystemExit("gaiji not in GAIJI: " + text[text.index("※"): text.index("※") + 40])
    # ｜のあるルビは書かれた親文字のまま、｜の無いルビは《の前に続く同じ字種の文字を親文字にする (青空文庫の注記の決まり)。
    placeholder = []

    def keep(match):
        """ルビを「｜親文字《ルビ》」にして placeholder に入れ、ほかの規則に読み替えられないよう、その位置を示す印を返す。"""
        placeholder.append("｜" + match.group(1) + "《" + match.group(2) + "》")
        return "\0" + str(len(placeholder) - 1) + "\0"

    text = RUBY_WITH_BAR.sub(keep, text)
    text = RUBY_WITHOUT_BAR.sub(keep, text)
    return re.sub("\0(\\d+)\0", lambda match: placeholder[int(match.group(1))], text)


def visible(markup_text: str) -> str:
    """ルビを除いた文 (ページの正解の本文) を返す。"""
    return RUBY_WITH_BAR.sub(lambda match: match.group(1), markup_text)


def page_cost(markup_text: str) -> int:
    """ページが使う文字数 (ルビを除いた文字数に、段落の区切りごとに PARAGRAPH_BREAK_COST を足した数) を返す。"""
    return len(visible(markup_text).replace("\n", "")) + PARAGRAPH_BREAK_COST * markup_text.count("\n")


def pieces(paragraph: str):
    """段落を文 (。で区切る) に分け、1 ページに収まらない文は読点 (、) の後で分けて、順に返す。"""
    for sentence in re.findall(r".+?(?:。」?|$)", paragraph):
        if not sentence:
            continue
        if page_cost(sentence) <= PAGE_CHARACTER_LIMIT:
            yield sentence
            continue
        clause = ""
        for part in re.findall(r".+?(?:、|$)", sentence):
            if clause and page_cost(clause + part) > PAGE_CHARACTER_LIMIT:
                yield clause
                clause = ""
            clause += part
        if clause:
            yield clause


def paginate(paragraphs):
    """段落を、PAGE_CHARACTER_LIMIT に収まるページに詰めて返す。ページの区切りは段落の途中にも来る。"""
    pages = []
    page = ""
    for paragraph in paragraphs:
        separator = "\n" if page else ""
        for index, piece in enumerate(pieces(paragraph)):
            candidate = page + (separator if index == 0 else "") + piece
            if page and page_cost(candidate) > PAGE_CHARACTER_LIMIT:
                pages.append(page)
                page = piece
            else:
                page = candidate
        if page_cost(page) >= PAGE_CHARACTER_LIMIT - PARAGRAPH_BREAK_COST:
            pages.append(page)
            page = ""
    if page:
        pages.append(page)
    return pages


def excerpt_paragraphs(body: str, start: str, character_count: int):
    """`start` で始まる段落から、ルビを除いた文字数が `character_count` に届くまでの段落を返す。"""
    lines = [line.rstrip() for line in body.split("\n") if ANNOTATION.sub("", line).strip()]
    paragraphs = []
    count = 0
    for raw_line in lines[next(index for index, line in enumerate(lines) if line.startswith(start)):]:
        line = markup(raw_line)
        paragraphs.append(line)
        count += len(visible(line))
        if count >= character_count:
            break
    return paragraphs


def swift_string(text: str) -> str:
    """`text` を Swift の文字列リテラルにして返す。"""
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


def main():
    """引数のディレクトリの zip から、Swift のファイルを標準出力に書く。"""
    zip_directory = Path(sys.argv[1])
    print("// このファイルは scripts/make-sample-reading-aozora-books.py が青空文庫のファイルから作る。手で直さず、スクリプトを直して作り直す。")
    print("#if DEBUG")
    print("    import Foundation")
    print("")
    print("    /// 見本の読書の画面に出す、青空文庫の作品から抜き出した本。作り方と選んだ理由は `documents/quality-check-macos.md` の「見本の本」。")
    print("    let sampleReadingAozoraBooks: [SampleReadingBook] = [")
    for book in AOZORA_BOOKS:
        text = read_aozora_text(zip_directory / book["zip"])
        title, author = text.split("\n")[0].strip(), text.split("\n")[1].strip()
        body, colophon = body_and_colophon(text)
        pages = paginate(excerpt_paragraphs(body, book["start"], book["character_count"]))
        # 索引の語は、索引のページに本文のページの番号を並べるため、抜き出した本文に出る語だけにする
        for index_term in book["index_terms"]:
            if not any(index_term in visible(page) for page in pages):
                raise SystemExit(f"{book['id']} の索引の語が本文に無い: {index_term}")
        print("        SampleReadingBook(")
        print(f"            id: {swift_string(book['id'])},")
        print(f"            title: {swift_string(title)},")
        print(f"            author: {swift_string(author)},")
        print(f"            genre: {swift_string(book['genre'])},")
        print(f"            recordedWritingDirections: [.{book['writing_direction']}],")
        print(f"            showsRuby: {'true' if book['shows_ruby'] else 'false'},")
        print("            source: SampleReadingBookSource(")
        print(f"                cardURL: URL(string: {swift_string(book['card_url'])})!,")
        print(f"                fileURL: URL(string: {swift_string(book['file_url'])})!,")
        print(f"                retrievedDate: {swift_string(RETRIEVED_DATE)},")
        print("                colophonLines: [")
        for line in (line.strip() for line in colophon):
            print(f"                    {swift_string(unicodedata.normalize('NFC', line))},")
        print("                ]")
        print("            ),")
        print(f"            tableOfContents: [{', '.join(swift_string(entry) for entry in book['table_of_contents'])}],")
        print(f"            indexTerms: [{', '.join(swift_string(term) for term in book['index_terms'])}],")
        print("            bodyPageMarkups: [")
        for page in pages:
            print(f"                {swift_string(page)},")
        print("            ]")
        print("        ),")
    print("    ]")
    print("#endif")


if __name__ == "__main__":
    main()
