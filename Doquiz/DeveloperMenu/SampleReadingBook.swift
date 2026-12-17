#if DEBUG
    import CoreText
    import Foundation
    // 品質チェックの macOS アプリ (`DoquizQualityCheck`) とこのファイルを共有するため、段落の書式 (NSMutableParagraphStyle) をどちらの OS でも読み込む。
    #if canImport(UIKit)
        import UIKit
    #else
        import AppKit
    #endif

    /// 開発者メニューの見本の読書の画面に出す本 1 冊。
    ///
    /// 本文のページ (`bodyPageMarkups`) は正解の本文が分かっている文で、録画から抽出した本文と比べる (`runSampleReadingPipeline`)。
    /// 出典のある本 (青空文庫の作品から抜き出した本。`sampleReadingAozoraBooks`) は、実際の本のように表紙・目次・索引・奥付のページと、
    /// 読書アプリの操作中の表示・iOS の通知に似た表示を本文のページの間に出す (`sampleReadingPages`)。
    nonisolated struct SampleReadingBook: Identifiable, Hashable {
        /// 本を見分ける名前。録画のファイルの名前 (`sampleReadingRecordingFileName`) と、品質チェックの報告に使う。
        let id: String
        /// 本の名前。
        let title: String
        /// 著者の名前。
        let author: String
        /// 文の種類 (小説・随筆・講演など)。材料の種類が偏っていないかを報告で読むために書く。
        let genre: String
        /// 録画する書き方の向き。録画は向きごとに 1 本作る (`sampleReadingRecordings`)。先頭の向きを、設定の画面で本を選んだ時の向きにする。
        let recordedWritingDirections: [SampleReadingWritingDirection]
        /// 録画でルビを付けるか。
        let showsRuby: Bool
        /// 青空文庫の作品から抜き出した本の出典。このアプリのために書いた本は nil。
        let source: SampleReadingBookSource?
        /// 目次のページに並べる項目。先頭がこの本の本文の章。空の時は目次のページを出さない。
        let tableOfContents: [String]
        /// 索引のページに並べる語。どれも本文に出る語。空の時は索引のページを出さない。
        let indexTerms: [String]
        /// 本文のページごとの文。読む順。ルビは「｜親文字《ルビ》」の形で書く (`sampleReadingRubyPattern`)。
        /// 読書アプリを模倣した見た目で読む本 (`sampleReadingAppBooks`) は、見出しと太字の記法で書く (`sampleReadingBookLine`)。
        /// 1 ページの文字数は、iPhone 17 の画面に 20pt の文字で横書きと縦書きのどちらでも 1 画面に収まる量にしている
        /// (収まらないと、画面に出ない文が正解に入り、一致の度合いが本文の抽出の良し悪しと関係なく下がるため。`SampleReadingBookTests`)。
        let bodyPageMarkups: [String]
    }

    /// 青空文庫の作品から抜き出した見本の本の出典。青空文庫収録ファイルの取り扱い規準 ( https://www.aozora.gr.jp/guide/kijyunn.html ) が
    /// 削除しないよう希望している情報 (底本・入力者・校正者・日付) を、ファイルの末尾の記載のまま持ち、奥付のページに出す。
    nonisolated struct SampleReadingBookSource: Hashable {
        /// 作品の図書カードの URL。
        let cardURL: URL
        /// 取得したファイル (ルビ付きのテキストの zip) の URL。
        let fileURL: URL
        /// ファイルを取得した日 (YYYY-MM-DD)。
        let retrievedDate: String
        /// ファイルの末尾の記載 (「底本：」から後ろ) の行。
        let colophonLines: [String]
    }

    /// 見本の本の 1 ページの種類。
    nonisolated enum SampleReadingPageKind: String, Codable, CaseIterable {
        /// 表紙。
        case cover
        /// 目次。
        case tableOfContents
        /// 本文。
        case body
        /// 索引。
        case index
        /// 奥付。
        case colophon
    }

    /// 見本の本の本文のページの上に、そのページを開いた時に出してしばらくして消す表示。本文でない文字を画面に足す。
    nonisolated enum SampleReadingOverlay: String, Codable {
        /// 読書アプリの操作中の画面に似た表示 (上下のバー・進み具合・メニュー)。ほかの会社の読書アプリの名前・見た目は写さない。
        case readingAppControls
        /// iOS の通知に似た表示。
        case systemNotification
    }

    /// 見本の読書の画面の 1 ページ。
    nonisolated struct SampleReadingPage: Equatable {
        /// ページの種類。
        let kind: SampleReadingPageKind
        /// 画面に描く文。本文のページはルビの記法を含む。
        let markup: String
        /// このページを開いた時に出す表示。無い時は nil。
        let overlay: SampleReadingOverlay?
    }

    /// 読書アプリの操作中の表示を出す、本文のページの位置 (本文のページの中の位置)。
    ///
    /// 3 ページ目にしたのは、読み始めてすぐ (表紙・目次・本文の最初) ではなく、読んでいる途中にメニューを触る場面にするため。
    let sampleReadingReadingAppControlsBodyPageIndex = 2

    /// iOS の通知に似た表示を出す、本文のページの位置 (本文のページの中の位置)。
    ///
    /// 6 ページ目にしたのは、読書アプリの操作中の表示と別のページにして、どちらの表示から問いが作られたかを報告で見分けるため。
    let sampleReadingSystemNotificationBodyPageIndex = 5

    /// iOS の通知に似た表示に出す行 (アプリの名前・時刻・題・本文)。どの見本の本の本文にも出ない語にしている
    /// (本文に出る語だと、問いが通知から作られたかを根拠の引用で見分けられないため)。
    let sampleReadingSystemNotificationLines = ["カレンダー", "今", "15:00 デザインの打ち合わせ", "会議室 B で 30 分後に始まります"]

    /// 読書アプリの操作中の表示に出す行。`book` の `pageNumber` ページ目 (1 から数える。全部で `pageCount` ページ) を開いている時の、上のバーの行と下のバーの行。
    func sampleReadingReadingAppControlsLines(book: SampleReadingBook, pageNumber: Int, pageCount: Int) -> (top: [String], bottom: [String]) {
        (
            top: ["ライブラリ", book.title, "Aa"],
            // 残りの分は 1 ページ 1 分として数える (読む速さに近い値で、表示の文の形を実物に似せるためだけの値)
            bottom: ["ページ \(pageNumber) / \(pageCount)", "読み終えるまで約 \(pageCount - pageNumber) 分", "目次", "検索", "メモ"]
        )
    }

    /// `book` の、見本の読書の画面に出す全部のページを読む順で返す。
    ///
    /// 出典のある本は、表紙・目次・本文・索引・奥付の順にし、本文のページのうち `sampleReadingReadingAppControlsBodyPageIndex` と
    /// `sampleReadingSystemNotificationBodyPageIndex` の位置に表示を付ける。出典の無い本 (このアプリのために書いた本) は本文のページだけを返す
    /// (この本の録画と、それを使う単体テストを、本文だけの画面のまま変えないため)。
    func sampleReadingPages(book: SampleReadingBook) -> [SampleReadingPage] {
        guard let source = book.source else {
            return book.bodyPageMarkups.map { SampleReadingPage(kind: .body, markup: $0, overlay: nil) }
        }
        let frontPageCount = book.tableOfContents.isEmpty ? 1 : 2
        // 型を書いた配列の配列にしてからつなぐのは、ページの並びを 1 つの式の + でつなぐと、型の推論に時間がかかるため
        return
            ([
                [SampleReadingPage(kind: .cover, markup: "\(book.title)\n\n\(book.author)", overlay: nil)],
                book.tableOfContents.isEmpty
                    ? []
                    : [
                        SampleReadingPage(
                            kind: .tableOfContents,
                            markup: (["目次"]
                                + book.tableOfContents.enumerated().map { entryIndex, entry in
                                    // この本の本文の章 (先頭) は本文の最初のページ、ほかの章は本文の後ろに 12 ページずつ続く体裁にする (目次らしい並びにするためだけの値)
                                    "\(entry)　\(entryIndex == 0 ? frontPageCount + 1 : frontPageCount + book.bodyPageMarkups.count + 12 * entryIndex)"
                                }).joined(separator: "\n"),
                            overlay: nil
                        )
                    ],
                book.bodyPageMarkups.enumerated().map { bodyPageIndex, bodyPageMarkup in
                    SampleReadingPage(
                        kind: .body,
                        markup: bodyPageMarkup,
                        overlay: bodyPageIndex == sampleReadingReadingAppControlsBodyPageIndex
                            ? .readingAppControls : (bodyPageIndex == sampleReadingSystemNotificationBodyPageIndex ? .systemNotification : nil)
                    )
                },
                book.indexTerms.isEmpty
                    ? []
                    : [
                        SampleReadingPage(
                            kind: .index,
                            markup: (["索引"]
                                + book.indexTerms.map { indexTerm in
                                    "\(indexTerm)　"
                                        + book.bodyPageMarkups.indices
                                        .filter { sampleReadingCorrectPageText(pageMarkup: book.bodyPageMarkups[$0]).contains(indexTerm) }
                                        .map { String(frontPageCount + $0 + 1) }
                                        .joined(separator: ", ")
                                }).joined(separator: "\n"),
                            overlay: nil
                        )
                    ],
                [
                    SampleReadingPage(
                        kind: .colophon,
                        markup: ([book.title, book.author, ""] + source.colophonLines + [
                            "",
                            "この見本の本は、上の青空文庫のファイル (\(source.retrievedDate) に取得) から本文の初めの一部を抜き出し、ページに分けたもの。",
                            source.fileURL.absoluteString,
                        ]).joined(separator: "\n"),
                        overlay: nil
                    )
                ],
            ] as [[SampleReadingPage]]).flatMap { $0 }
    }

    /// `book` の本文でない画面の正解の文。表紙・目次・索引・奥付のページの文と、本文のページの上に出す表示の文。
    ///
    /// 品質チェックで、録画から足したページや問いが本文でない画面から作られたかを見分けるために使う (`runSampleReadingPipeline`)。
    func sampleReadingNonBodyTexts(book: SampleReadingBook) -> [String] {
        let pages = sampleReadingPages(book: book)
        return pages.enumerated().compactMap { pageIndex, page -> String? in
            switch (page.kind, page.overlay) {
            case (.body, nil):
                return nil
            case (.body, .readingAppControls):
                let lines = sampleReadingReadingAppControlsLines(book: book, pageNumber: pageIndex + 1, pageCount: pages.count)
                return (lines.top + lines.bottom).joined(separator: "\n")
            case (.body, .systemNotification):
                return sampleReadingSystemNotificationLines.joined(separator: "\n")
            default:
                return page.markup
            }
        }
    }

    /// `book` の本文のページの正解の本文 (ルビを除いた文)。読む順。
    func sampleReadingCorrectBodyPageTexts(book: SampleReadingBook) -> [String] {
        book.bodyPageMarkups.map { sampleReadingCorrectPageText(pageMarkup: $0) }
    }

    /// 開発者メニューの見本の読書の画面に出す本。先頭がこのアプリのために書いた本で、残りが青空文庫の作品から抜き出した本。
    let sampleReadingBooks = [sampleReadingMisakiBook] + sampleReadingAozoraBooks

    /// 見本の録画 1 本 (本と書き方の向き)。録画の workflow (`.github/workflows/sample-reading-recording.yml`) が作る録画と同じ並び。
    let sampleReadingRecordings: [(book: SampleReadingBook, writingDirection: SampleReadingWritingDirection)] = sampleReadingBooks.flatMap { book in
        book.recordedWritingDirections.map { (book: book, writingDirection: $0) }
    }

    /// `book` を `writingDirection` の向きで録画したファイルの名前。録画の workflow が書き出す名前と同じ。
    func sampleReadingRecordingFileName(bookID: String, writingDirection: SampleReadingWritingDirection) -> String {
        "sample-reading-\(bookID)-\(writingDirection.rawValue).mp4"
    }

    /// このアプリのために書いた見本の本。横書きと縦書きの両方で録画する (本文の抽出を向きごとに確かめる単体テストが使うため)。
    ///
    /// 文はこのファイルのために書いたもので、実際の本の本文ではない。
    let sampleReadingMisakiBook = SampleReadingBook(
        id: "misaki",
        title: "岬の灯りと霧の日誌",
        author: "見本 (このアプリのために書いた文)",
        genre: "小説",
        recordedWritingDirections: [.horizontal, .vertical],
        showsRuby: true,
        source: nil,
        tableOfContents: [],
        indexTerms: [],
        bodyPageMarkups: [
            "　｜潮見《しおみ》町の灯台は、港の東の｜岬《みさき》に立っている。灯台守の三枝は、毎朝五時に階段をのぼり、レンズを柔らかい布で拭く。\n　拭き終えると、窓から沖を眺めて、その日の霧の濃さを日誌に書きとめる。日誌は祖父の代から続いていて、棚には同じ色の表紙が四十冊ほど並んでいる。",
            "　霧の濃い日は、灯りだけでは船に届かない。三枝は｜霧笛《むてき》を三十秒おきに鳴らし、沖の漁船に岬の位置を知らせた。\n　ある冬の朝、霧笛の音に混じって、遠くから汽笛が二度返ってきた。三枝は双眼鏡を手に取ったが、白い壁のような霧の向こうには何も見えなかった。",
            "　昼すぎに霧が晴れると、港に見慣れない小さな船が着いていた。船長は若い女の人で、｜千尋《ちひろ》と名乗った。\n　千尋は、霧の中で灯台の音を頼りに進路を決めたと話した。音が途切れずに続いていたので、岬の岩を避けて港へ入ることができたのだという。",
            "　その夜、三枝は日誌を開いて、千尋の船のことを書き足した。祖父の日誌をさかのぼると、同じように霧の日に汽笛が返ってきた記録が何度も見つかった。\n　祖父はそのたびに、音を鳴らし続けた時間と、船が港に着いた時刻を｜丁寧《ていねい》に並べて書いていた。",
            "　翌朝、三枝は霧笛を鳴らす間隔を記した表を作り直した。祖父の記録から、霧が濃い日ほど短い間隔で鳴らした方が、船が早く港に着いていると分かったからだ。\n　表を壁に貼ると、三枝はいつものように階段をのぼり、レンズを拭いて、日誌の新しい｜頁《ページ》を開いた。",
        ]
    )

    /// 見本の本文のルビの記法「｜親文字《ルビ》」を返す。1 つ目の取り出しが親文字、2 つ目がルビ。
    ///
    /// 定数ではなく関数にしているのは、`Regex` が `Sendable` でなく、大域の定数に置けないため。
    nonisolated func sampleReadingRubyPattern() -> Regex<(Substring, Substring, Substring)> {
        /｜([^｜《》]+)《([^｜《》]+)》/
    }

    /// `pageMarkup` から、ルビ・見出し・太字の記法を除いた本文を返す。ルビは親文字だけを残し、脚注と字下げはそのまま残す。見本の録画と比べる正解の本文に使う。
    nonisolated func sampleReadingCorrectPageText(pageMarkup: String) -> String {
        pageMarkup.split(separator: "\n", omittingEmptySubsequences: false)
            .map { sampleReadingBookLine(markupLine: String($0)).text.replacing("**", with: "") }
            .joined(separator: "\n")
            .replacing(sampleReadingRubyPattern()) { String($0.output.1) }
    }

    /// 見本の本の 1 行の種類。
    nonisolated enum SampleReadingBookLineKind {
        /// 章の見出し。
        case chapterHeading
        /// 小見出し。
        case sectionHeading
        /// 脚注。
        case footnote
        /// 本文 (段落・箇条書き・手順・図と表の説明)。
        case body
    }

    /// 記法の 1 行 `markupLine` の種類と、見出しの記法を除いた文 (太字の記法は残す) を返す。
    /// 記法: 行頭の「# 」は章の見出し、「## 」は小見出し、「※」で始まる行は脚注、「**」で囲んだ所は太字。
    nonisolated func sampleReadingBookLine(markupLine: String) -> (kind: SampleReadingBookLineKind, text: String) {
        if markupLine.hasPrefix("# ") {
            return (kind: .chapterHeading, text: String(markupLine.dropFirst(2)))
        }
        if markupLine.hasPrefix("## ") {
            return (kind: .sectionHeading, text: String(markupLine.dropFirst(3)))
        }
        return (kind: markupLine.hasPrefix("※") ? .footnote : .body, text: markupLine)
    }

    /// 見本の読書の画面の書き方の向き。
    nonisolated enum SampleReadingWritingDirection: String, CaseIterable, Codable {
        /// 横書き。行は上から下へ進み、ページは左へ送る。
        case horizontal
        /// 縦書き。行は右から左へ進み、ページは右へ送る。
        case vertical
    }

    /// 見本の読書の画面で、本文の文字の大きさ (pt)。電子書籍のアプリの初期の大きさに近い値にしている。
    let sampleReadingFontSize: CGFloat = 20

    /// `pageMarkup` を、見本の読書の画面に描く文字列にして返す。
    ///
    /// - Parameters:
    ///   - writingDirection: 縦書きの時は、句読点などを縦書きの形にする
    ///   - showsRuby: true の時はルビの記法の所に親文字の上 (縦書きでは右) へルビを付け、false の時は親文字だけを描く
    func sampleReadingAttributedPage(pageMarkup: String, writingDirection: SampleReadingWritingDirection, showsRuby: Bool) -> NSAttributedString {
        let paragraphStyle = NSMutableParagraphStyle()
        // 行の間を空けるのは、ルビを行の間に収め、電子書籍のアプリに近い詰まり具合にするため。
        paragraphStyle.lineSpacing = sampleReadingFontSize * 0.8
        let attributes: [NSAttributedString.Key: Any] = [
            // ヒラギノ明朝は iOS に入っている明朝体で、電子書籍の本文の多くが使う明朝体に近い見た目で縦書きとルビを描けるため。
            // 名前は PostScript 名で渡す。「HiraginoMinchoProN-W3」は iOS Simulator で見つからず Helvetica に置き換わった (CI の run 47497528750)。
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("HiraMinProN-W3" as CFString, sampleReadingFontSize, nil),
            // 真っ黒より少し明るい色は、電子書籍のアプリの初期の文字色に近く、紙の色の背景 (`SampleReadingView`) との差を実物に近づけるため。
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1),
            NSAttributedString.Key(kCTVerticalFormsAttributeName as String): writingDirection == .vertical,
            .paragraphStyle: paragraphStyle,
        ]
        let page = NSMutableAttributedString()
        var restStart = pageMarkup.startIndex
        for match in pageMarkup.matches(of: sampleReadingRubyPattern()) {
            page.append(NSAttributedString(string: String(pageMarkup[restStart..<match.range.lowerBound]), attributes: attributes))
            var rubyAttributes = attributes
            if showsRuby {
                rubyAttributes[NSAttributedString.Key(kCTRubyAnnotationAttributeName as String)] = CTRubyAnnotationCreateWithAttributes(
                    .auto,
                    .auto,
                    .before,
                    String(match.output.2) as CFString,
                    // 0.5 は、ルビを親文字の半分の大きさで組む日本語の組版の慣例 (JIS X 4051 は、ルビの大きさを原則として親文字の半分にする) に合わせたため。
                    [kCTRubyAnnotationSizeFactorAttributeName as String: 0.5] as CFDictionary
                )
            }
            page.append(NSAttributedString(string: String(match.output.1), attributes: rubyAttributes))
            restStart = match.range.upperBound
        }
        page.append(NSAttributedString(string: String(pageMarkup[restStart...]), attributes: attributes))
        return page
    }
#endif
