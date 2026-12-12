#!/usr/bin/env python3
"""品質チェックの本文 (QualityCheckCorpus/) を、青空文庫と環境白書から集め直す。

品質チェックの macOS アプリ (documents/quality-check-macos.md の「本文から大量に問いを作る」) が、ここに書き出した本文の文字列から
録画と文字認識を通さずに問いを作る。本文は言語モデルを通さず、下の決まった規則だけで選び、取り出す。
同じ入力のファイル (青空文庫の作品の一覧の CSV・各作品の zip・各記事の HTML) からは同じ本文と一覧ができる。

使い方:
  python3 scripts/collect-quality-check-corpus.py <取得したファイルを置くディレクトリ> [<書き出すディレクトリ>]

書き出すディレクトリの既定は QualityCheckCorpus。取得したファイルは、置くディレクトリにあれば取得し直さない (同じ入力で作り直すため)。
書き出すもの:
  - sources.json: 本文 1 件ごとの出典の URL・利用の条件・確かめた日・(青空文庫は) 著者の没年と底本・入力者・校正者の行
  - texts/<id>.txt: 本文。段落ごとに改行で区切る。ルビと注記は除く

利用の条件 (2026-12-13 に読んだ):
  - 青空文庫: 収録ファイルの取り扱い規準 (https://www.aozora.gr.jp/guide/kijyunn.html ) で、著作権の切れた作品のファイルは自由に複製できる。
    作品の一覧の CSV の「作品著作権フラグ」と「人物著作権フラグ」が「なし」の作品だけを選ぶ。
    作品名・著者名・底本・入力者名・校正者名を消さないことが希望されているため、各作品の奥付の行を sources.json に全部残す
  - 環境白書: 環境省ホームページの「著作権・リンクについて」(https://www.env.go.jp/mail.html ) で、権利表記の無いコンテンツは
    公共データ利用規約 (第1.0版) (PDL1.0。CC BY 4.0 と互換) で利用できる。編集・加工した時は、出典と別に加工したことと加工した者を書く。
    図・写真 (第三者の写真を含む) と脚注は取り出さない。sources.json に出典と「〜を加工して作成」の表示を書く
"""

import csv
import hashlib
import io
import json
import re
import sys
import time
import unicodedata
import urllib.request
import zipfile
from html.parser import HTMLParser
from pathlib import Path

# 利用の条件と、選ぶ規則を確かめた日。sources.json に確かめた日として書く。
CHECKED_DATE = "2026-12-13"

# 青空文庫の作品の一覧 (公開中の作品の全部。拡張版の CSV。https://www.aozora.gr.jp/index_pages/person_all.html の「公開中 作家別作品一覧拡充版：全て」)。
AOZORA_INDEX_URL = "https://www.aozora.gr.jp/index_pages/list_person_all_extended_utf8.zip"
# この日までに公開された作品だけから選ぶ。一覧は毎日増えるため、作り直した時に選ぶ作品が変わらないようにする。
AOZORA_PUBLISHED_UNTIL = "2026-11-30"
# 作品を選ぶ順を決める文字列。作品 ID にこの文字列を付けた SHA-256 の順に並べ、上から選ぶ (作品 ID の若い順だと古く公開された作品に偏るため)。
AOZORA_SELECTION_SEED = "doquiz-quality-check-corpus-2026-12"
# 種類ごとに選ぶ作品の数。issue 186 の完了条件の「小説だけに偏らず、実用・評論・随筆・講演を半分以上にする」ため、小説でない作品を 3 分の 2 にした。
# 合計の数は、本文の合計が 80 万文字 (本文 800 文字ごとに 1 問で 1,000 問) を超える量として、作品の平均の文字数の実測 (約 7,000 文字) から決めた。
AOZORA_CATEGORY_QUOTAS = {"評論・実用・講演": 50, "随筆・記録": 20, "小説": 35}
# 1 人の著者から選ぶ作品の数の上限。1 人の文体に偏らないようにするため。
AOZORA_WORKS_PER_AUTHOR = 2
# 1 つの作品・記事から使う本文の文字数の上限。issue 186 の完了条件の「1 つの作品・記事から使う量に上限を置く」の値で、
# 本文の合計 (約 80 万文字) の 1.5% ほどにした。長い作品は先頭から段落の切れ目までを使う。
SOURCE_CHARACTER_LIMIT = 12000
# 使う本文の文字数の下限。これより短い作品は、問いが 1〜2 問しか作れず読書 1 回の大きさとして小さすぎるため選ばない。
SOURCE_CHARACTER_MINIMUM = 2000
# 本文の合計の下限。issue 186 の完了条件の「本文 800 文字ごとに 1 問の決まりで 1,000 問以上を作れる量」。
TOTAL_CHARACTER_MINIMUM = 800000

# 環境白書 (環境・循環型社会・生物多様性白書) の HTML 版の年度。各年度の第 1 部 (総合的な施策等に関する報告) の節を記事として使う。
# 白書の本文は現代の説明文で、owner が実機で読むビジネス書に近い文として混ぜる (issue 186 の「手段を選ぶ時の制約」)。
# 政府広報オンラインのお役立ち記事も候補だったが、ブラウザでない User-Agent に 403 を返すため使わない (2026-12-13 に確かめた)。
WHITE_PAPER_YEARS = ["r04", "r05", "r06", "r07"]
WHITE_PAPER_ORIGIN = "https://www.env.go.jp/policy/hakusyo/"
# 記事として選ぶ節の数。issue 186 の完了条件の「公開の記事 20 以上」を超える数にした。
WHITE_PAPER_SECTION_QUOTA = 30
WHITE_PAPER_LICENSE = "公共データ利用規約 (第1.0版) (PDL1.0) https://www.digital.go.jp/resources/open_data/public_data_license_v1.0 。環境省ホームページの利用の条件: https://www.env.go.jp/mail.html"
AOZORA_LICENSE = "著作権の保護期間の切れた作品 (青空文庫の作品の一覧の作品著作権フラグと人物著作権フラグが「なし」)。青空文庫収録ファイルの取り扱い規準: https://www.aozora.gr.jp/guide/kijyunn.html"
# 取得の間に置く秒数。青空文庫と環境省の server に続けて要求を送らないため。
FETCH_INTERVAL_SECONDS = 1
USER_AGENT = "doquiz-quality-check-corpus/1.0 (+https://github.com/bannzai/doquiz)"

ANNOTATION = re.compile(r"［＃[^］]*］")
RUBY_WITH_BAR = re.compile(r"｜([^｜《》]+)《[^《》]+》")
RUBY = re.compile(r"《[^《》]*》")
GAIJI_JIS = re.compile(r"※［＃[^］]*?第[34]水準(\d)-(\d+)-(\d+)[^］]*］")
GAIJI_UNICODE = re.compile(r"※［＃[^］]*?[Uu]\+([0-9A-Fa-f]{4,5})[^］]*］")


def fetch(url: str, path: Path) -> bytes:
    """`url` を `path` に取得して中身を返す。`path` が既にあれば取得せずにその中身を返す (同じ入力で作り直すため)。"""
    if not path.exists():
        with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": USER_AGENT}), timeout=60) as response:
            path.write_bytes(response.read())
        time.sleep(FETCH_INTERVAL_SECONDS)
    return path.read_bytes()


def jis_character(plane: int, row: int, cell: int):
    """JIS X 0213 の面・区・点の文字を返す。読めない時は None。"""
    try:
        return (bytes([0xA0 + row, 0xA0 + cell]) if plane == 1 else bytes([0x8F, 0xA0 + row, 0xA0 + cell])).decode("euc_jis_2004")
    except UnicodeDecodeError:
        return None


def resolve_gaiji(line: str) -> str:
    """外字の注記を、JIS X 0213 の面区点か Unicode の符号位置で書かれたものは文字にして返す。そのほかの外字の注記は残す。"""
    line = GAIJI_UNICODE.sub(lambda match: chr(int(match.group(1), 16)), line)
    return GAIJI_JIS.sub(
        lambda match: jis_character(int(match.group(1)), int(match.group(2)), int(match.group(3))) or match.group(0),
        line,
    )


def plain_aozora_line(line: str):
    """青空文庫の本文の 1 行から、ルビと注記を除いた文を返す。文字にできない外字の注記がある行と、空になる行は None (その段落を使わない)。"""
    line = resolve_gaiji(line)
    if "※［＃" in line:
        return None
    line = RUBY_WITH_BAR.sub(lambda match: match.group(1), line)
    line = RUBY.sub("", ANNOTATION.sub("", line)).replace("｜", "")
    # くの字点 (／＼ と ／″＼) は、縦書きの踊り字の Unicode の文字にする
    line = line.replace("／″＼", "〴〵").replace("／＼", "〳〵")
    line = unicodedata.normalize("NFC", line).strip().strip("　")
    return line or None


def aozora_body_and_colophon(text: str):
    """青空文庫のテキストを、本文の段落 (表題と記号の説明の後から底本の前まで) と、奥付の行 (底本以降) に分けて返す。"""
    text = text.replace("\r\n", "\n")
    parts = text.split("-------------------------------------------------------\n")
    body = parts[2] if len(parts) >= 3 else text.split("\n\n", 1)[1]
    body, colophon = body.split("\n底本：", 1)
    return body.split("\n"), ("底本：" + colophon).strip().split("\n")


def without_table_of_contents(paragraphs):
    """本文が「目次」の行で始まる時は、目次 (「目次」の行から、最初の 50 文字以上の段落の前まで) を除いた段落を返す。そうでない時はそのまま返す。

    目次の見出しの並びを 1 回の読書の本文にすると、問いを作れない本文になるため。
    """
    if not paragraphs or paragraphs[0] != "目次":
        return paragraphs
    return paragraphs[next((index for index, paragraph in enumerate(paragraphs) if len(paragraph) >= 50), len(paragraphs)) :]


def capped_paragraphs(paragraphs, character_limit: int):
    """段落を先頭から、合計の文字数が `character_limit` を超えない所まで返す。1 段落目だけで超える時は、その段落を句点の後で切って返す。"""
    kept = []
    count = 0
    for paragraph in paragraphs:
        if count + len(paragraph) > character_limit:
            if not kept:
                head = ""
                for sentence in re.findall(r".+?(?:。|$)", paragraph):
                    if len(head + sentence) > character_limit:
                        break
                    head += sentence
                kept = [head] if head else []
            break
        kept.append(paragraph)
        count += len(paragraph)
    return kept


def aozora_category(ndc: str):
    """作品の一覧の分類番号 (例: 「NDC 914」) から、本文の種類を返す。選ばない分類 (児童書・詩歌・戯曲・外国の文学・分類の無い作品) は None。"""
    numbers = re.findall(r"\d{3}", ndc)
    if not ndc.startswith("NDC ") or not numbers or "K" in ndc:
        return None
    number = numbers[0]
    if number == "913":
        return "小説"
    if number in ("914", "915", "916"):
        return "随筆・記録"
    if number.startswith("9"):
        return None
    return "評論・実用・講演"


def eligible_aozora_works(index_rows):
    """作品の一覧の行から、選んでよい作品 (新字新仮名・著作権の切れた作品・著者 1 人だけ・選ぶ分類) を作品 ID ごとに 1 行にして返す。"""
    rows_by_work = {}
    for row in index_rows:
        rows_by_work.setdefault(row["作品ID"], []).append(row)
    works = []
    for work_id, rows in rows_by_work.items():
        row = rows[0]
        if (
            len(rows) != 1
            or row["役割フラグ"] != "著者"
            or row["文字遣い種別"] != "新字新仮名"
            or row["作品著作権フラグ"] != "なし"
            or row["人物著作権フラグ"] != "なし"
            or row["公開日"] > AOZORA_PUBLISHED_UNTIL
            or not row["テキストファイルURL"].endswith(".zip")
            or aozora_category(row["分類番号"]) is None
        ):
            continue
        works.append(row)
    return sorted(works, key=lambda row: hashlib.sha256((AOZORA_SELECTION_SEED + row["作品ID"]).encode()).hexdigest())


def read_aozora_zip(data: bytes) -> str:
    """青空文庫の zip の中のテキストのファイルを、Shift_JIS (CP932) から読んで返す。"""
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        name = next(name for name in archive.namelist() if name.endswith(".txt"))
        return archive.read(name).decode("cp932", errors="replace")


def collect_aozora(cache_directory: Path):
    """青空文庫から AOZORA_CATEGORY_QUOTAS の数の作品を選び、(一覧の 1 件, 本文の段落) の組を選んだ順に返す。"""
    with zipfile.ZipFile(io.BytesIO(fetch(AOZORA_INDEX_URL, cache_directory / "aozora-index.zip"))) as archive:
        index_rows = list(csv.DictReader(io.TextIOWrapper(archive.open(archive.namelist()[0]), encoding="utf-8-sig")))
    selected = []
    counts = {category: 0 for category in AOZORA_CATEGORY_QUOTAS}
    author_counts = {}
    for row in eligible_aozora_works(index_rows):
        category = aozora_category(row["分類番号"])
        author = row["姓"] + row["名"]
        if counts[category] >= AOZORA_CATEGORY_QUOTAS[category] or author_counts.get(author, 0) >= AOZORA_WORKS_PER_AUTHOR:
            continue
        zip_url = row["テキストファイルURL"]
        body_lines, colophon = aozora_body_and_colophon(read_aozora_zip(fetch(zip_url, cache_directory / ("aozora-" + zip_url.rsplit("/", 1)[1]))))
        paragraphs = capped_paragraphs(without_table_of_contents([line for line in map(plain_aozora_line, body_lines) if line]), SOURCE_CHARACTER_LIMIT)
        if sum(map(len, paragraphs)) < SOURCE_CHARACTER_MINIMUM:
            continue
        counts[category] += 1
        author_counts[author] = author_counts.get(author, 0) + 1
        selected.append(
            (
                {
                    "id": "aozora-" + row["作品ID"],
                    "kind": "aozora",
                    "category": category,
                    "title": row["作品名"] + (" " + row["副題"] if row["副題"] else ""),
                    "author": row["姓"] + " " + row["名"],
                    "authorDeathYear": int(row["没年月日"][:4]),
                    "classification": row["分類番号"],
                    "url": row["図書カードURL"],
                    "textFileURL": zip_url,
                    "license": AOZORA_LICENSE,
                    "checkedDate": CHECKED_DATE,
                    "attribution": colophon,
                },
                paragraphs,
            )
        )
        if all(counts[category] >= quota for category, quota in AOZORA_CATEGORY_QUOTAS.items()):
            break
    return selected


class WhitePaperSectionParser(HTMLParser):
    """環境白書の HTML 版の節のページから、節の題と、本文の段落 (class が hakusho の div の中の p) を読む。

    画像の枠 (figblock)・脚注 (chu)・パンくず (crumb) の中の文は読まない。
    """

    SKIPPED_CLASSES = ("figblock", "chu", "crumb", "footlink")

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.title = None
        self.heading_depth = 0
        self.depth = 0
        self.skip_depth = 0
        self.paragraph = None
        self.paragraphs = []

    def handle_starttag(self, tag, attrs):
        """div.hakusho に入った時から数え始め、読み飛ばす要素・段落・最初の h3 の始まりを記録する (HTMLParser が呼ぶ)。"""
        classes = dict(attrs).get("class") or ""
        if tag in ("br", "img", "hr", "input", "meta", "link"):
            return
        if self.depth == 0:
            if tag == "div" and "hakusho" in classes.split():
                self.depth = 1
            return
        self.depth += 1
        if self.skip_depth or any(name in classes.split() for name in self.SKIPPED_CLASSES):
            self.skip_depth += 1
        elif tag == "p":
            self.paragraph = []
        elif tag == "h3" and self.title is None:
            self.heading_depth = self.depth
            self.title = ""

    def handle_endtag(self, tag):
        """段落と読み飛ばす要素と見出しの終わりを記録する (HTMLParser が呼ぶ)。"""
        if self.depth == 0 or tag in ("br", "img", "hr", "input", "meta", "link"):
            return
        if self.skip_depth:
            self.skip_depth -= 1
        elif tag == "p" and self.paragraph is not None:
            self.paragraphs.append("".join(self.paragraph))
            self.paragraph = None
        if self.depth == self.heading_depth:
            self.heading_depth = 0
        self.depth -= 1

    def handle_data(self, data):
        """本文の中の文字を、見出しか開いている段落に足す (HTMLParser が呼ぶ)。"""
        if self.depth == 0 or self.skip_depth:
            return
        if self.heading_depth:
            self.title += data.strip()
        if self.paragraph is not None:
            self.paragraph.append(data)


FIGURE_REFERENCE = re.compile(r"（[^（）]*(?:図|表|写真)\d[^（）]*）")
# 脚注の印 (例: 「デコ活応援団※2」の「※2」)。脚注そのものは取り出さないため、印も除く。
FOOTNOTE_MARK = re.compile(r"※\d+")


def white_paper_paragraphs(paragraphs):
    """節の段落から、図表の参照の括弧 (例: 「（図1-1-1）」) を除き、空白をそろえた段落を返す。「資料：」で始まる段落と空の段落は除く。"""
    cleaned = []
    for paragraph in paragraphs:
        paragraph = unicodedata.normalize("NFC", re.sub(r"\s+", "", FOOTNOTE_MARK.sub("", FIGURE_REFERENCE.sub("", paragraph))))
        if paragraph and not paragraph.startswith(("資料：", "出典：")):
            cleaned.append(paragraph)
    return cleaned


def collect_white_papers(cache_directory: Path):
    """環境白書 (WHITE_PAPER_YEARS) の第 1 部の節から WHITE_PAPER_SECTION_QUOTA 件を選び、(一覧の 1 件, 本文の段落) の組を選んだ順に返す。

    節は、各年度の目次のページの第 1 部の節のページ (hjXX01 で始まるファイル) を、AOZORA_SELECTION_SEED を付けた URL の SHA-256 の順に並べて上から選ぶ。
    本文が SOURCE_CHARACTER_MINIMUM 文字に満たない節は選ばない。
    """
    section_urls = []
    for year in WHITE_PAPER_YEARS:
        section_urls += [
            WHITE_PAPER_ORIGIN + year + "/html/" + name
            for name in sorted(
                set(
                    re.findall(
                        r'href="html/(hj\d\d01\d+\.html)',
                        fetch(WHITE_PAPER_ORIGIN + year + "/index.html", cache_directory / ("white-paper-" + year + "-index.html")).decode("utf-8", errors="replace"),
                    )
                )
            )
        ]
    selected = []
    for url in sorted(section_urls, key=lambda url: hashlib.sha256((AOZORA_SELECTION_SEED + url).encode()).hexdigest()):
        year, name = url.split("/")[-3], url.split("/")[-1]
        html = fetch(url, cache_directory / ("white-paper-" + year + "-" + name)).decode("utf-8", errors="replace")
        parser = WhitePaperSectionParser()
        parser.feed(html)
        paragraphs = capped_paragraphs(white_paper_paragraphs(parser.paragraphs), SOURCE_CHARACTER_LIMIT)
        if sum(map(len, paragraphs)) < SOURCE_CHARACTER_MINIMUM or not parser.title:
            continue
        book_title = re.search(r"(令和\d+年版)\s*(環境・循環型社会・生物多様性白書)", html)
        book_title = book_title.group(1) + " " + book_title.group(2)
        selected.append(
            (
                {
                    "id": "white-paper-" + year + "-" + name.removesuffix(".html"),
                    "kind": "article",
                    "category": "記事",
                    "title": parser.title,
                    "author": "環境省",
                    "url": url,
                    "license": WHITE_PAPER_LICENSE,
                    "checkedDate": CHECKED_DATE,
                    "attribution": ["出典：「" + book_title + " " + parser.title + "」（環境省） " + url + " を加工して作成 (doquiz の品質チェックのため、本文の段落だけを取り出し、図表の参照を除き、先頭から切り詰めた。加工した者: doquiz の開発者)"],
                },
                paragraphs,
            )
        )
        if len(selected) >= WHITE_PAPER_SECTION_QUOTA:
            break
    return selected


def main():
    cache_directory = Path(sys.argv[1])
    output_directory = Path(sys.argv[2] if len(sys.argv) > 2 else "QualityCheckCorpus")
    cache_directory.mkdir(parents=True, exist_ok=True)
    (output_directory / "texts").mkdir(parents=True, exist_ok=True)
    sources = []
    for source, paragraphs in collect_aozora(cache_directory) + collect_white_papers(cache_directory):
        text = "\n".join(paragraphs) + "\n"
        (output_directory / "texts" / (source["id"] + ".txt")).write_text(text, encoding="utf-8")
        sources.append({**source, "characterCount": len("".join(paragraphs))})
    total = sum(source["characterCount"] for source in sources)
    (output_directory / "sources.json").write_text(json.dumps(sources, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    counts = {}
    for source in sources:
        counts[source["category"]] = counts.get(source["category"], 0) + 1
    print(json.dumps({"sourceCount": len(sources), "categoryCounts": counts, "totalCharacterCount": total}, ensure_ascii=False))
    if total < TOTAL_CHARACTER_MINIMUM:
        raise SystemExit(f"本文の合計が {TOTAL_CHARACTER_MINIMUM} 文字に足りない: {total}")


if __name__ == "__main__":
    main()
