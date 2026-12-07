#if DEBUG
    import CoreText
    import Foundation
    import UIKit

    /// 読書アプリを模倣した見本の読書の画面の、本文の並べ方。電子書籍のアプリによくある 3 つの読み方
    /// (issue https://github.com/bannzai/doquiz/issues/166 で起票した agent が挙げた形。それぞれのアプリの実際の画面を調べて決めたものではない)。
    nonisolated enum SampleReadingAppLayout: String, CaseIterable, Codable, Identifiable {
        /// 並べ方を見分ける名前 (`fullScreenCover(item:)` に渡すため)。
        var id: String {
            rawValue
        }

        /// 横書きで、横に払って左から右へめくる形。
        case paged
        /// 横書きで、縦にスクロールして読む形。
        case scrolling
        /// 縦書きで、右から左へめくる形。
        case verticalPaged

        /// 開発者メニューに出す名前。
        var displayName: String {
            switch self {
            case .paged:
                "横にめくる"
            case .scrolling:
                "縦にスクロール"
            case .verticalPaged:
                "縦書きでめくる"
            }
        }

        /// 本文の書き方の向き。
        var writingDirection: SampleReadingWritingDirection {
            self == .verticalPaged ? .vertical : .horizontal
        }
    }

    /// 読書の画面の背景と文字の色の組。電子書籍のアプリの多くが選べる白・セピア・黒に、暗い灰色と薄い緑を足した 5 つ
    /// (文字認識が背景の明るさと色味で外れる所を見つけるため。明るい背景 3 つと暗い背景 2 つ)。
    nonisolated enum SampleReadingAppTheme: String, CaseIterable, Codable {
        /// 白の背景に黒に近い文字。
        case white
        /// セピアの背景に焦げ茶の文字。
        case sepia
        /// 黒の背景に明るい灰色の文字。真っ白より少し暗くするのは、電子書籍のアプリが黒の背景で眩しさを抑える色に近づけるため。
        case black
        /// 暗い灰色の背景に白に近い文字。
        case gray
        /// 薄い緑の背景に濃い緑の文字。
        case green

        /// 開発者メニューに出す名前。
        var displayName: String {
            switch self {
            case .white:
                "白"
            case .sepia:
                "セピア"
            case .black:
                "黒"
            case .gray:
                "灰"
            case .green:
                "緑"
            }
        }

        /// 背景の色 (赤・緑・青を 0 から 1 で)。
        var backgroundColorComponents: (red: Double, green: Double, blue: Double) {
            switch self {
            case .white:
                (red: 1, green: 1, blue: 1)
            case .sepia:
                (red: 0.96, green: 0.91, blue: 0.82)
            case .black:
                (red: 0.07, green: 0.07, blue: 0.07)
            case .gray:
                (red: 0.3, green: 0.3, blue: 0.32)
            case .green:
                (red: 0.82, green: 0.91, blue: 0.82)
            }
        }

        /// 本文の文字の色。めくる形の本文 (CoreText) とスクロールの形の本文・本の名前 (SwiftUI) の両方がこの色を使う。
        var textColor: CGColor {
            CGColor(red: textColorComponents.red, green: textColorComponents.green, blue: textColorComponents.blue, alpha: 1)
        }

        /// 本文の文字の色 (赤・緑・青を 0 から 1 で)。
        var textColorComponents: (red: Double, green: Double, blue: Double) {
            switch self {
            case .white:
                (red: 0.1, green: 0.1, blue: 0.1)
            case .sepia:
                (red: 0.25, green: 0.18, blue: 0.1)
            case .black:
                (red: 0.82, green: 0.82, blue: 0.82)
            case .gray:
                (red: 0.93, green: 0.93, blue: 0.93)
            case .green:
                (red: 0.1, green: 0.22, blue: 0.1)
            }
        }
    }

    /// 本文の字の形。電子書籍のアプリの多くが選べる明朝とゴシックの 2 つ (文字認識が字の形で外れる所を見つけるため)。どちらも iOS に入っているヒラギノ。
    nonisolated enum SampleReadingAppTypeface: String, CaseIterable, Codable {
        /// ヒラギノ明朝。
        case mincho
        /// ヒラギノ角ゴシック。
        case gothic

        /// 開発者メニューに出す名前。
        var displayName: String {
            self == .mincho ? "明朝" : "ゴシック"
        }

        /// 細い字 (本文) と太い字 (見出し・太字) の PostScript 名。明朝の W3・W6 と、ゴシックの W3・W6 は、どちらも iOS に入っている。
        /// 明朝の名前を「HiraginoMinchoProN-W3」にすると、iOS Simulator では見つからず Helvetica に置き換わった (CI の run 47497528750 の `字の形の細い字と太い字が端末に入っている`)。
        var fontNames: (regular: String, bold: String) {
            switch self {
            case .mincho:
                (regular: "HiraMinProN-W3", bold: "HiraMinProN-W6")
            case .gothic:
                (regular: "HiraginoSans-W3", bold: "HiraginoSans-W6")
            }
        }
    }

    /// 読書アプリを模倣した見本の読書の画面の見た目 1 つ。配置と動きだけを電子書籍のアプリに似せた画面で、本物のアプリの画面ではない。
    /// ほかの会社の商品名・ロゴ・アイコンは使わない。
    nonisolated struct SampleReadingAppLook: Hashable, Codable {
        /// 本文の並べ方。
        let layout: SampleReadingAppLayout
        /// 背景と文字の色の組。
        let theme: SampleReadingAppTheme
        /// 本文の字の形。
        let typeface: SampleReadingAppTypeface
        /// 本文の文字の大きさ (pt)。
        let fontSize: CGFloat

        /// 見た目を見分ける名前。録画のファイルの名前と accessibility identifier に使うため、英数字とハイフンだけにする。
        var id: String {
            "\(layout.rawValue)-\(theme.rawValue)-\(typeface.rawValue)-\(Int(fontSize))"
        }

        /// 開発者メニューに出す見た目の名前。
        var displayName: String {
            "\(layout.displayName) \(theme.displayName) \(typeface.displayName) \(Int(fontSize))pt"
        }
    }

    /// 開発者メニューから開ける、読書アプリを模倣した見た目の一覧。
    ///
    /// 並べ方 3 つ × 背景 5 つ × 字の形 2 つ × 文字の大きさの組み合わせから、どの並べ方にも背景が 4 つ以上・字の形が 2 つ・小さい字と大きい字が入るように選んだ 13 個。
    /// 文字の大きさは 14〜21pt (電子書籍のアプリの初期の大きさの前後で、文字認識が小さい字と大きい字で外れる所を見つけるため)。
    /// 21pt より大きくしないのは、見本の本のページが iPhone 17 の画面の本文の枠に収まらなくなるため (`SampleReadingAppLookTests`)。
    nonisolated let sampleReadingAppLooks = [
        SampleReadingAppLook(layout: .paged, theme: .sepia, typeface: .mincho, fontSize: 18),
        SampleReadingAppLook(layout: .paged, theme: .white, typeface: .gothic, fontSize: 16),
        SampleReadingAppLook(layout: .paged, theme: .black, typeface: .mincho, fontSize: 21),
        SampleReadingAppLook(layout: .paged, theme: .gray, typeface: .gothic, fontSize: 14),
        SampleReadingAppLook(layout: .paged, theme: .green, typeface: .mincho, fontSize: 20),
        SampleReadingAppLook(layout: .scrolling, theme: .white, typeface: .gothic, fontSize: 17),
        SampleReadingAppLook(layout: .scrolling, theme: .black, typeface: .gothic, fontSize: 15),
        SampleReadingAppLook(layout: .scrolling, theme: .sepia, typeface: .mincho, fontSize: 20),
        SampleReadingAppLook(layout: .scrolling, theme: .green, typeface: .mincho, fontSize: 14),
        SampleReadingAppLook(layout: .verticalPaged, theme: .black, typeface: .mincho, fontSize: 20),
        SampleReadingAppLook(layout: .verticalPaged, theme: .white, typeface: .mincho, fontSize: 17),
        SampleReadingAppLook(layout: .verticalPaged, theme: .sepia, typeface: .gothic, fontSize: 19),
        SampleReadingAppLook(layout: .verticalPaged, theme: .gray, typeface: .mincho, fontSize: 15),
    ]

    /// 見本のビジネス書の本文のページ。読む順。このアプリのために書いた文で、実在の本の本文ではない。
    ///
    /// ビジネス書にある形 (章の見出し・小見出し・箇条書き・番号つきの手順・図と表の説明・脚注・太字) を入れている。
    /// 記法: 行頭の「# 」は章の見出し、「## 」は小見出し、「※」で始まる行は脚注、「**」で囲んだ所は太字 (`sampleReadingAppBookLine`)。
    nonisolated let sampleReadingBusinessPageMarkups = [
        "# 第2章　会議を短くする三つの決まり\n　会議が長くなる理由の多くは、話し合う中身ではなく、始め方と終わり方にある。この章では、明日から使える**三つの決まり**を紹介する。\n## 決まり1　目的を一文で書く\n　招待を送る前に、会議で決めたいことを一文で書く。書けない時は、まだ会議を開く時ではない。",
        "　目的の一文は、次の形にすると書きやすい。\n・何を決めるか（例：新しい名札の色）\n・誰が決めるか（例：総務の三人）\n・いつまでに決めるか（例：金曜の夕方）\n　この三つがそろうと、呼ぶ人と時間の長さも自然に決まる※1。\n※1　呼ぶ人が五人を超える時は、決める人と聞くだけの人を分けるとよい。",
        "## 決まり2　時間を十五分ずつに切る\n　予定表の初期の長さは三十分か一時間のことが多い。だが、話し合う中身がその長さに合わせて伸びてしまう。\n　そこで、会議の長さを十五分単位で決め、残り五分になったら次の行動を確かめる。",
        "　十五分の会議を進める手順は次のとおり。\n1.　最初の一分で目的の一文を読み上げる\n2.　次の十分で、案を出して比べる\n3.　残りの四分で、誰が何をいつまでにするかを決める\n　手順を紙に書いて机に置いておくと、進行役が替わっても同じ形で進められる。",
        "## 決まり3　決めたことを三行で残す\n　会議の記録は長いほど読まれない。**決めたこと・やる人・期限の三行**だけを、会議が終わる前に全員の前で書く。\n図1　三行の記録の例\n　決めたこと：名札の色を緑にする\n　やる人：佐野\n　期限：十二月十日",
        "表1　会議の種類と長さの目安\n　定例の確認　十五分　週に一回\n　案を比べる　三十分　必要な時\n　振り返り　四十五分　月に一回\n　表の長さは目安で、目的の一文が短く書けた会議ほど、短く終わる傾向がある。",
        "## まとめ\n　三つの決まりは、どれも会議の前か終わりにすることで、話し合いの中身には手を入れない。そのため、職場の習慣を大きく変えずに始められる。\n　次の章では、会議に呼ばれた側が使える工夫を紹介する。",
    ]

    /// 見本の技術書の本文のページ。読む順。このアプリのために書いた文で、実在の本の本文ではない。
    ///
    /// ビジネス書の形に加えて、英字・数字・記号の多い行 (HTTP のヘッダーの例・数字の手順・表) を入れる。
    /// 縦書きの見た目では英字が横に倒れ、数字が縦中横で立って並び、文字認識が外れやすい所を見つけるため。記法はビジネス書と同じ。
    nonisolated let sampleReadingTechnicalPageMarkups = [
        "# 第5章　APIの呼び出しを数える\n　外部のAPIには、一定の時間に呼べる回数の上限がある。上限を超えると、サーバーは**HTTP 429**を返して、しばらく待つように求める。\n## 5.1　上限を確かめる\n　多くのAPIは、応答のヘッダーに残りの回数を書いて返す。",
        "　応答のヘッダーの例を次に示す。\nX-RateLimit-Limit: 100\nX-RateLimit-Remaining: 12\nRetry-After: 30\n　この例では、1分に100回まで呼べて、残りは12回である。上限に達した時は、30秒待ってから呼び直す。",
        "## 5.2　待ち時間を伸ばしながら呼び直す\n　失敗するたびに待ち時間を2倍にする方法を、指数バックオフと呼ぶ。\n1.　1回目の失敗の後は1秒待つ\n2.　2回目の失敗の後は2秒待つ\n3.　3回目の失敗の後は4秒待つ\n　待ち時間の上限は60秒にしておく※2。\n※2　上限が無いと、利用者が長く待たされることがある。",
        "表5-1　呼び出しの種類と上限の例\n　一覧の取得　1分に100回\n　1件の更新　1分に20回\n　画像の送信　1時間に50回\n　表の値は例で、実際の上限はAPIの説明書で確かめる。",
        "## まとめ\n　上限を超えないためには、**残りの回数を読み、待つべき時は待つ**ことが大切である。次の章では、呼び出しの結果を端末に保存して、呼ぶ回数そのものを減らす方法を扱う。",
    ]

    /// 読書アプリを模倣した見た目で読む見本の本 1 冊。
    nonisolated struct SampleReadingAppBook: Hashable {
        /// 本を見分ける名前。録画のファイルの名前に使うため、英数字だけにする。
        let id: String
        /// 本の名前。読書の画面の上端・本の一覧・メニューに出す。
        let title: String
        /// 本文のページの記法 (`sampleReadingAppBookLine`)。読む順。
        let pageMarkups: [String]
    }

    /// 見本のビジネス書。
    nonisolated let sampleReadingBusinessBook = SampleReadingAppBook(id: "kaigi", title: "小さな会議の進め方", pageMarkups: sampleReadingBusinessPageMarkups)

    /// 見本の技術書。
    nonisolated let sampleReadingTechnicalBook = SampleReadingAppBook(id: "api", title: "APIとつきあう技術", pageMarkups: sampleReadingTechnicalPageMarkups)

    /// 読書アプリを模倣した見た目で読める見本の本。本の一覧に似た画面にもこの順に並べる。
    nonisolated let sampleReadingAppBooks = [sampleReadingBusinessBook, sampleReadingTechnicalBook]

    /// `book` を、録画から問いまでを通しで動かす処理 (`runSampleReadingPipeline`) に渡す形にした本。本文のページは記法を除いた正解の本文。
    ///
    /// 見本の本の一覧 (`sampleReadingBooks`) には入れない。入れると、品質チェックの macOS アプリが、この本を既存の見本の読書の画面の録画として探すため
    /// (この本の録画は、読書アプリを模倣した見た目の台本の録画で、`sampleReadingRecordings` の形と違う)。
    func sampleReadingPipelineBook(book: SampleReadingAppBook) -> SampleReadingBook {
        SampleReadingBook(
            id: book.id,
            title: book.title,
            author: "見本 (このアプリのために書いた文)",
            genre: "ビジネス書",
            // 台本の録画は見た目ごとに向きが決まり、この値は使わない。横書きと縦書きの両方の見た目で読むことを書いておく
            recordedWritingDirections: [.horizontal, .vertical],
            showsRuby: false,
            source: nil,
            tableOfContents: [],
            indexTerms: [],
            bodyPageMarkups: book.pageMarkups.map { sampleReadingAppPlainPageText(pageMarkup: $0) }
        )
    }

    /// 見本の本のページの記法 `pageMarkup` から、見出しと太字の記法を除いた本文を返す。録画と比べる正解の本文に使う。
    nonisolated func sampleReadingAppPlainPageText(pageMarkup: String) -> String {
        pageMarkup.split(separator: "\n", omittingEmptySubsequences: false)
            .map { sampleReadingAppBookLine(markupLine: String($0)).text.replacing("**", with: "") }
            .joined(separator: "\n")
    }

    /// 見本の本の 1 行の種類。
    nonisolated enum SampleReadingAppBookLineKind {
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
    nonisolated func sampleReadingAppBookLine(markupLine: String) -> (kind: SampleReadingAppBookLineKind, text: String) {
        if markupLine.hasPrefix("# ") {
            return (kind: .chapterHeading, text: String(markupLine.dropFirst(2)))
        }
        if markupLine.hasPrefix("## ") {
            return (kind: .sectionHeading, text: String(markupLine.dropFirst(3)))
        }
        return (kind: markupLine.hasPrefix("※") ? .footnote : .body, text: markupLine)
    }

    /// `book` の本文のブロック (正解の本文の 1 行。段落・見出し・箇条書きの項目・手順・図と表の行・脚注) と、そのブロックのあるページの位置。読む順。
    func sampleReadingAppBodyBlocks(book: SampleReadingAppBook) -> [(pageIndex: Int, text: String)] {
        book.pageMarkups.enumerated().flatMap { pageIndex, pageMarkup in
            capturedScreenLines(pageText: sampleReadingAppPlainPageText(pageMarkup: pageMarkup)).map { (pageIndex: pageIndex, text: $0) }
        }
    }

    /// 種類が `lineKind` の行を「**」で区切った `segmentIndex` 番目 (0 から数える) の区間を `typeface` で描く字の名前。
    /// 奇数番目の区間 (「**」で囲んだ所) と見出しは太い字、ほかは細い字。
    nonisolated func sampleReadingAppFontName(typeface: SampleReadingAppTypeface, lineKind: SampleReadingAppBookLineKind, segmentIndex: Int) -> String {
        segmentIndex % 2 == 1 || lineKind == .chapterHeading || lineKind == .sectionHeading ? typeface.fontNames.bold : typeface.fontNames.regular
    }

    /// 本文の文字の大きさに掛ける倍率。章の見出しは大きく、小見出しは少し大きく、脚注は小さくする (ビジネス書の組版に近い大きさの差にするため)。
    nonisolated func sampleReadingAppFontScale(lineKind: SampleReadingAppBookLineKind) -> CGFloat {
        switch lineKind {
        case .chapterHeading:
            1.3
        case .sectionHeading:
            1.1
        case .footnote:
            0.8
        case .body:
            1
        }
    }

    /// `pageMarkup` を、`look` の見た目で読書の画面に描く文字列にして返す。見出しと太字は太い字、脚注は小さい字にする。
    /// 縦書きの見た目では、4 桁までの続いた半角の数字を縦中横にして立てる (文字列は変えない)。
    func sampleReadingAppAttributedPage(pageMarkup: String, look: SampleReadingAppLook) -> NSAttributedString {
        let page = NSMutableAttributedString()
        for (lineIndex, markupLine) in pageMarkup.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let line = sampleReadingAppBookLine(markupLine: String(markupLine))
            let fontSize = look.fontSize * sampleReadingAppFontScale(lineKind: line.kind)
            let paragraphStyle = NSMutableParagraphStyle()
            // 行の間の広さは、既存の見本の読書の画面 (`sampleReadingAttributedPage`) と同じ割合。
            paragraphStyle.lineSpacing = fontSize * 0.8
            if lineIndex > 0 {
                page.append(NSAttributedString(string: "\n"))
            }
            for (segmentIndex, segment) in line.text.components(separatedBy: "**").enumerated() {
                page.append(
                    NSAttributedString(
                        string: segment,
                        attributes: [
                            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(
                                sampleReadingAppFontName(typeface: look.typeface, lineKind: line.kind, segmentIndex: segmentIndex) as CFString, fontSize, nil
                            ),
                            NSAttributedString.Key(kCTForegroundColorAttributeName as String): look.theme.textColor,
                            NSAttributedString.Key(kCTVerticalFormsAttributeName as String): look.layout.writingDirection == .vertical,
                            .paragraphStyle: paragraphStyle,
                        ]
                    )
                )
            }
        }
        if look.layout.writingDirection == .vertical {
            // 縦書きでは、半角の数字が英字と同じく横に倒れて描かれる (run 47660057874 の録画で「決まり2」「※1」の数字が倒れていた)。
            // 縦書きの本は 1〜2 桁の数字を立てて組むため、続いた数字を縦中横にして立てる (owner の指摘。2026-12-07)。
            // 4 桁までにするのは、縦中横の属性が受ける桁の数が 1〜4 のため (CoreText の CTStringAttributes.h の kCTHorizontalInVerticalFormsAttributeName)。
            let pageString = page.string
            for digitsMatch in pageString.matches(of: #/[0-9]+/#) where digitsMatch.output.count <= 4 {
                page.addAttribute(
                    NSAttributedString.Key(kCTHorizontalInVerticalFormsAttributeName as String), value: digitsMatch.output.count,
                    range: NSRange(digitsMatch.range, in: pageString)
                )
            }
        }
        return page
    }

    /// `attributedPage` の中で、縦中横にして立てる文字の範囲と桁の数。読む順。
    func sampleReadingAppHorizontalInVerticalRanges(attributedPage: NSAttributedString) -> [(text: String, digitCount: Int)] {
        var ranges: [(text: String, digitCount: Int)] = []
        attributedPage.enumerateAttribute(
            NSAttributedString.Key(kCTHorizontalInVerticalFormsAttributeName as String), in: NSRange(location: 0, length: attributedPage.length)
        ) { value, range, _ in
            if let digitCount = value as? Int {
                ranges.append((text: attributedPage.attributedSubstring(from: range).string, digitCount: digitCount))
            }
        }
        return ranges
    }
#endif
