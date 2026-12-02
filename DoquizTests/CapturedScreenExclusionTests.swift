import Foundation
import Testing

@testable import Doquiz

/// 取り込んだ画面を、問いの材料 (ページ) にせずに除くかの判定を確かめる。
struct CapturedScreenExclusionTests {
    /// 見本の本の 2 ページ目を、横書きの画面から抽出した時の行の並び (行の折り返しは見本の読書の画面の 20pt と同じ位置)。
    private let horizontalBodyPageText = """
        霧の濃い日は、灯りだけでは船に届かない。三
        枝は霧笛を三十秒おきに鳴らし、沖の漁船に岬
        の位置を知らせた。
        ある冬の朝、霧笛の音に混じって、遠くから汽
        笛が二度返ってきた。三枝は双眼鏡を手に取っ
        たが、白い壁のような霧の向こうには何も見え
        なかった。
        2
        """

    // MARK: - 本文のページの判定

    /// 本文のページは、横書き・縦書き (1 行が縦の 1 列)・英語の本のどれでも、ページの番号の行や章の見出しがあっても本文のページとみなす。
    @Test(arguments: [
        """
        霧の濃い日は、灯りだけでは船に届かない。三
        枝は霧笛を三十秒おきに鳴らし、沖の漁船に岬
        の位置を知らせた。
        2
        """,
        """
        翌朝、三枝は霧笛を鳴らす間
        隔を記した表を作り直した。
        祖父の記録から、霧が濃い日
        ほど短い間隔で鳴らした方が
        五
        """,
        // 章の終わりのページ (文が 1 つだけ)
        "三枝はそれきり灯台に戻らなかった。\n42",
        // 英語の本で、単語の間の折り返しが空白と数字で終わる行のあるページ
        "He moved to the city in 1999\nand opened a small shop on April 3\nwhere he sold old maps.",
        // 英語の本で、日付 (番号が「,」を挟んで並ぶ) で終わる行のあるページ
        "The keeper wrote it down\non April 3, 1999\nand never spoke of it again.",
        """
        第1章
        The keeper climbed the stairs at five,
        wiped the lens with a soft cloth, and
        wrote down how thick the fog was.
        """,
    ])
    func 本文のページは本文のページとみなす(pageText: String) {
        #expect(isBodyPageText(pageText: pageText))
        #expect(capturedScreenExclusionReason(pageText: pageText, previousPageText: nil) == nil)
    }

    /// 表紙・目次・索引・読書アプリの本の一覧と設定の画面・句読点の 1 つしか無い短い文は、本文のページとみなさず `notBodyText` で除く。
    @Test(arguments: [
        // 表紙
        "岬の灯りと霧の日誌\n灯台守 三枝",
        // 目次 (点線とページの番号)
        "目次\nはじめに……3\n第1章 習慣のループ……15\n第2章 霧の日の記録……42",
        // 縦書きの目次 (漢数字のページの番号)
        "目次\nはじめに 三\n第一章 灯台 一五\n第二章 霧笛 四二",
        // 索引 (並ぶページの番号)
        "索引\nおやすみモード 12, 45\n通知の設定 3, 18, 27\n画面共有 9",
        // 読書アプリの本の一覧
        "ライブラリ\nすべて\n岬の灯りと霧の日誌\n三枝\n読み終えた本\n並べ替え",
        // 読書アプリの設定の画面
        "表示の設定\n文字の大きさ\n背景の色\n行の間隔\n完了",
        // 英字の小文字を含む言葉の索引 (ビジネス書の索引)
        "索引\niPhone 3, 18\nWi-Fi 9, 27\nmacOS 12, 45",
        // 英語の本の索引 (読点の後のページの番号)
        "Index\ncue, 23, 45\nhabit loop, 15, 42\nroutine, 7",
        // 英語の本の目次 (点線とページの番号)
        "Contents\nIntroduction ..... 3\nThe Lighthouse ..... 15",
        // 通知だけの画面 (読書アプリの外で通知を開いた時)
        "通知センター\nメッセージ\n千尋: 港に着きました\nカレンダー\n10:00 打ち合わせ",
    ])
    func 本文でない画面は除く(pageText: String) {
        #expect(!isBodyPageText(pageText: pageText))
        #expect(capturedScreenExclusionReason(pageText: pageText, previousPageText: nil) == .notBodyText)
    }

    /// 本文の文の行の文字数が全部の行の文字数の半分に満たない画面 (句読点のある文が 1 行だけで、残りは項目の短い行) は、
    /// 句読点が 2 つ以上あっても本文のページとみなさない。半分ちょうどは本文のページとみなす (境界)。
    @Test func 本文の文の行が半分に満たない画面は本文のページとみなさない() {
        // 本文の文の行は「霧の日は、灯りを、守る。」(12 文字)。短い行 (5 文字以下) を合わせて 13 文字にすると半分に満たない。
        #expect(!isBodyPageText(pageText: "霧の日は、灯りを、守る。\nライブラリ\n並べ替え\nすべての"))
        // 短い行を合わせて 12 文字にすると、ちょうど半分になる。
        #expect(isBodyPageText(pageText: "霧の日は、灯りを、守る。\nライブラリ\n並べ替え\nすべて"))
    }

    /// 本文の文の行の句読点がちょうど `bodyPageMinimumPunctuationCount` 個 (1 つ) なら本文のページとみなし、1 つ少ない (無い) とみなさない (境界)。
    /// 句読点が 1 つの帯の文のような画面は、本文のページを誤って除かないよう残す側に倒す。
    @Test func 句読点が下限ちょうどなら本文のページとみなす() {
        #expect(isBodyPageText(pageText: "灯台守は毎朝霧の濃さを書いた。"))
        #expect(isBodyPageText(pageText: "灯台の灯りを、いまも守る人の物語"))
        #expect(!isBodyPageText(pageText: "灯台守は毎朝霧の濃さを書いた"))
    }

    /// 本文の文の行に数えるのは、空白を除いて `bodySentenceLineMinimumCharacterCount` 文字以上の行で、1 文字少ない行は数えない (境界)。
    /// 句読点か鉤括弧のある行は、文字数が少なくても数える (会話の短い台詞の行)。目次と索引の項目の行は数えない。
    @Test func 本文の文の行は下限の文字数か句読点か鉤括弧で数える() {
        #expect(isBodySentenceLine(line: "すべての本を"))
        #expect(!isBodySentenceLine(line: "ライブラリ"))
        #expect(isBodySentenceLine(line: "はい。"))
        #expect(isBodySentenceLine(line: "「はい」"))
        #expect(!isBodySentenceLine(line: "はじめに……3"))
    }

    /// 短い台詞の行が並ぶ会話の多い本文のページは、本文の文の行が少ない文字数でも本文のページとみなす。
    @Test func 会話の多い本文のページは本文のページとみなす() {
        #expect(isBodyPageText(pageText: "「はい」\n「うん」\n「ええ」\n「そう」\n彼女はうなずいた。"))
        // 「」の台詞だけが並び、句読点が 1 つも無いページ
        #expect(isBodyPageText(pageText: "「明日も霧が出るだろうか」\n「出るだろうね」\n「そうか」"))
    }

    /// 目次と索引の項目の行は、点線か空白を挟んだページの番号で終わる行。本文の行が数字で終わる時 (空白を挟まない) と、
    /// 英字の小文字を含む行が空白と数字で終わる時 (英語の本の単語の間の折り返し) は項目の行にしない。
    @Test func 項目の行はページの番号で終わる行() {
        #expect(isEntryLine(line: "第1章 習慣のループ……15"))
        #expect(isEntryLine(line: "おやすみモード 12, 45"))
        #expect(isEntryLine(line: "第一章 灯台 一五"))
        #expect(isEntryLine(line: "はじめに・・・・3"))
        #expect(isEntryLine(line: "第２章　霧笛　４２"))
        #expect(!isEntryLine(line: "第２章　霧笛は４２"))
        #expect(isEntryLine(line: "Introduction ..... 3"))
        #expect(isEntryLine(line: "LIGHTHOUSE 15, 42"))
        #expect(!isEntryLine(line: "He moved to the city in 1999"))
        #expect(!isEntryLine(line: "and opened a small shop on April 3"))
        #expect(isEntryLine(line: "iPhone 3, 18"))
        #expect(isEntryLine(line: "routine, 7"))
        #expect(!isEntryLine(line: "routine 7 times a day"))
        #expect(!isEntryLine(line: "祖父の日誌は1999"))
        #expect(!isEntryLine(line: "霧の濃い日は、灯りだけでは船に届かない。"))
    }

    // MARK: - 直前のページと同じ画面の判定

    /// 直前のページの本文の上に通知 (3 行) が重なり、本文の最初の 2 行が隠れた画面は、行の過半が直前のページと同じため `samePageAsPreviousPage` で除く。
    /// 通知の文に句読点が無くても、本文のページの判定より先に見分ける。
    @Test func 通知が重なった画面は直前のページと同じとみなして除く() {
        let notificationOverlaidText = "メッセージ\nいま\n千尋: 港に着きました\n" + capturedScreenLines(pageText: horizontalBodyPageText).dropFirst(2).joined(separator: "\n")

        #expect(isSamePageAsPreviousPage(pageText: notificationOverlaidText, previousPageText: horizontalBodyPageText))
        #expect(capturedScreenExclusionReason(pageText: notificationOverlaidText, previousPageText: horizontalBodyPageText) == .samePageAsPreviousPage)
    }

    /// 直前のページと同じ行がちょうど半分の画面は同じページとみなさず、半分より 1 行多いと同じページとみなす (境界)。
    /// 続けて読み進める (スクロールする) 読書アプリで、新しい行が半分ある画面をページにするため。
    @Test func 同じ行が半分ちょうどなら別のページとみなす() {
        let previousPageText = "一行目の本文です。\n二行目の本文です。\n三行目の本文です。\n四行目の本文です。"
        let halfSame = "三行目の本文です。\n四行目の本文です。\n五行目の本文です。\n六行目の本文です。"

        #expect(!isSamePageAsPreviousPage(pageText: halfSame, previousPageText: previousPageText))
        #expect(capturedScreenExclusionReason(pageText: halfSame, previousPageText: previousPageText) == nil)
        #expect(isSamePageAsPreviousPage(pageText: "二行目の本文です。\n三行目の本文です。\n四行目の本文です。\n五行目の本文です。", previousPageText: previousPageText))
    }

    /// 短い台詞の行 (空白を除いて `bodySentenceLineMinimumCharacterCount` 文字に満たない行) は比べる行に数えないため、
    /// 「「はい」」「「うん」」が直前のページと同じでも、会話の多い次のページは別のページとみなす。長い行が 1 つも無い画面も同じページとみなさない。
    @Test func 短い台詞の行は同じページの判定に数えない() {
        #expect(!isSamePageAsPreviousPage(pageText: "「はい」\n「うん」\n「そうか」", previousPageText: "「はい」\n「うん」\n彼女はうなずいた。"))
        #expect(!isSamePageAsPreviousPage(pageText: "「はい」\n「うん」", previousPageText: "「はい」\n「うん」"))
        #expect(isSamePageAsPreviousPage(pageText: "「はい」\n「うん」\n彼女はうなずいた。", previousPageText: "「はい」\n「うん」\n彼女はうなずいた。\n「そうか」"))
    }

    /// 直前のページの行をそのままの順で先頭に持ち、後ろに本文の文が続いた画面 (ページをめくる途中で本文の前の部分だけを先にページにした後の、
    /// 本文の全部の画面) は、同じページとみなさずページにする。
    @Test func 本文が続いた画面は別のページとみなす() {
        let partialPageText = "一行目の本文です。\n二行目の本文です。\n三行目の本文です。"
        let wholePageText = partialPageText + "\n四行目の本文です。\n五行目の本文です。"

        #expect(isContinuedPageText(pageText: wholePageText, previousPageText: partialPageText))
        #expect(!isSamePageAsPreviousPage(pageText: wholePageText, previousPageText: partialPageText))
        #expect(capturedScreenExclusionReason(pageText: wholePageText, previousPageText: partialPageText) == nil)
    }

    /// 続いた行に句読点の無い折り返しの行がある時 (文の途中の折り返し) と、短い台詞の行だけが続いた時も、
    /// 続いた行の全体が本文のページなら本文が続いた画面とみなし、ページにする。
    @Test(arguments: [
        (previousPageText: "一行目の本文です。\n二行目の本文です。\n三行目の本文です。", continuedText: "彼は灯台の階段をゆっくりと上って\nいった。"),
        (previousPageText: "一行目の本文です。\n二行目の本文です。\n三行目の本文です。", continuedText: "「はい」\n「うん」"),
    ])
    func 句読点の無い折り返しや短い台詞が続いた画面も本文が続いた画面とみなす(previousPageText: String, continuedText: String) {
        let pageText = previousPageText + "\n" + continuedText

        #expect(isContinuedPageText(pageText: pageText, previousPageText: previousPageText))
        #expect(capturedScreenExclusionReason(pageText: pageText, previousPageText: previousPageText) == nil)
    }

    /// 本文を隠さずに通知が上に重なった画面 (直前のページの行の前に通知の行が足された画面) と、本文の後ろに句読点の無い下の帯が足された画面は、
    /// 本文が続いた画面にせず、同じページとみなして除く。
    @Test func 本文の前に足された通知と句読点の無い下の帯は同じページとみなす() {
        let previousPageText = "一行目の本文です。\n二行目の本文です。\n三行目の本文です。"
        let notificationOverlaidText = "メッセージ\n千尋: 港に着きました\n" + previousPageText
        let bottomBarText = previousPageText + "\n岬の灯りと霧の日誌"

        #expect(!isContinuedPageText(pageText: notificationOverlaidText, previousPageText: previousPageText))
        #expect(capturedScreenExclusionReason(pageText: notificationOverlaidText, previousPageText: previousPageText) == .samePageAsPreviousPage)
        #expect(!isContinuedPageText(pageText: bottomBarText, previousPageText: previousPageText))
        #expect(capturedScreenExclusionReason(pageText: bottomBarText, previousPageText: previousPageText) == .samePageAsPreviousPage)
    }

    /// 続いた行に句読点も鉤括弧も 1 つも無い時は、句読点の無い下の帯と見分けられないため、本文の折り返しの行 (縦書きの見本の続き) でも
    /// 本文が続いた画面にせず、同じページとみなして除く (`isContinuedPageText` のコメントに書いた限界)。
    @Test func 句読点の無い行だけが続いた画面は下の帯と同じく除く() {
        let previousPageText = "翌朝、三枝は霧笛を鳴らす間\n隔を記した表を作り直した。\n祖父の記録から、霧が濃い日"
        let pageText = previousPageText + "\nほど短い間隔で鳴らした方が\n五"

        #expect(!isContinuedPageText(pageText: pageText, previousPageText: previousPageText))
        #expect(capturedScreenExclusionReason(pageText: pageText, previousPageText: previousPageText) == .samePageAsPreviousPage)
    }

    /// 直前のページの行が 1 つでも欠けた画面 (通知が本文の 1 行目を隠した画面) は、後ろに行が足されていても本文が続いた画面にしない。
    @Test func 直前のページの行が欠けた画面は本文が続いた画面にしない() {
        #expect(
            !isContinuedPageText(
                pageText: "二行目の本文です。\n三行目の本文です。\n四行目の本文です。",
                previousPageText: "一行目の本文です。\n二行目の本文です。\n三行目の本文です。"
            )
        )
    }

    /// 行は前後の空白を除いて比べ、空の行は数えない。
    @Test func 行は前後の空白を除いて比べる() {
        #expect(capturedScreenLines(pageText: "  一行目  \n\n\t二行目\n   ") == ["一行目", "二行目"])
        #expect(isSamePageAsPreviousPage(pageText: " 一行目の本文です。\n\n二行目の本文です。 ", previousPageText: "一行目の本文です。\n二行目の本文です。"))
    }

    /// 直前のページが無い時は、同じページの判定をせず、本文のページの判定だけで決める。
    @Test func 直前のページが無い時は本文のページの判定だけで決める() {
        #expect(capturedScreenExclusionReason(pageText: horizontalBodyPageText, previousPageText: nil) == nil)
        #expect(capturedScreenExclusionReason(pageText: "目次\nはじめに……3", previousPageText: nil) == .notBodyText)
    }

    // MARK: - doquiz が出ているかの判定

    /// doquiz が前面にある間 (背面に移った日時が nil) は、doquiz が出ているとみなす。
    @Test func 前面にある間はdoquizが出ているとみなす() {
        #expect(doquizIsShown(usesFakeCapture: false, backgroundEnteredDateTime: nil, currentDateTime: Date(timeIntervalSince1970: 0)))
    }

    /// 背面に移ってから `doquizScreenSettleDuration` が経つまでは doquiz が出ているとみなし、ちょうど経った時からはみなさない (境界)。
    @Test func 背面に移ってから決めた時間が経つとdoquizが出ていないとみなす() {
        let backgroundEnteredDateTime = Date(timeIntervalSince1970: 1_000)

        #expect(doquizIsShown(usesFakeCapture: false, backgroundEnteredDateTime: backgroundEnteredDateTime, currentDateTime: backgroundEnteredDateTime))
        #expect(doquizIsShown(usesFakeCapture: false, backgroundEnteredDateTime: backgroundEnteredDateTime, currentDateTime: backgroundEnteredDateTime + doquizScreenSettleDuration - 0.001))
        #expect(!doquizIsShown(usesFakeCapture: false, backgroundEnteredDateTime: backgroundEnteredDateTime, currentDateTime: backgroundEnteredDateTime + doquizScreenSettleDuration))
    }

    /// 偽の取り込みの時は、前面にある間でも背面に移った直後でも doquiz が出ていないとみなす (偽の取り込みは doquiz の画面を映さないため)。
    @Test func 偽の取り込みの時はdoquizが出ていないとみなす() {
        let backgroundEnteredDateTime = Date(timeIntervalSince1970: 1_000)

        #expect(!doquizIsShown(usesFakeCapture: true, backgroundEnteredDateTime: nil, currentDateTime: backgroundEnteredDateTime))
        #expect(!doquizIsShown(usesFakeCapture: true, backgroundEnteredDateTime: backgroundEnteredDateTime, currentDateTime: backgroundEnteredDateTime))
    }

    // MARK: - 背面に移った日時

    /// 背面に移った時に今の日時を入れ、背面にある間に何度変わっても最初に移った日時を保ち、前面に戻り始めた時 (inactive を含む背面でない時) に nil に戻す。
    @Test func 背面に移った日時は最初に移った日時を保ち前面に戻ると消す() {
        let firstDateTime = Date(timeIntervalSince1970: 1_000)
        let laterDateTime = Date(timeIntervalSince1970: 1_005)

        #expect(nextDoquizBackgroundEnteredDateTime(isInBackground: true, previousBackgroundEnteredDateTime: nil, currentDateTime: firstDateTime) == firstDateTime)
        #expect(nextDoquizBackgroundEnteredDateTime(isInBackground: true, previousBackgroundEnteredDateTime: firstDateTime, currentDateTime: laterDateTime) == firstDateTime)
        #expect(nextDoquizBackgroundEnteredDateTime(isInBackground: false, previousBackgroundEnteredDateTime: firstDateTime, currentDateTime: laterDateTime) == nil)
        #expect(nextDoquizBackgroundEnteredDateTime(isInBackground: false, previousBackgroundEnteredDateTime: nil, currentDateTime: laterDateTime) == nil)
    }
}
