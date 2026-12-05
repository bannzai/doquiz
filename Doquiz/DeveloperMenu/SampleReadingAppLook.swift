#if DEBUG
    import CoreText
    import Foundation
    import UIKit

    /// 読書アプリを模倣した見本の読書の画面の見た目。配置と動きだけを電子書籍のアプリに似せた画面で、本物のアプリの画面ではない。
    ///
    /// 3 つは、電子書籍のアプリによくある読み方 (横にめくる・縦にスクロールする・縦書きで右から左へめくる) を 1 つずつ写す
    /// (issue https://github.com/bannzai/doquiz/issues/166 で起票した agent が挙げた形。それぞれのアプリの実際の画面を調べて決めたものではない)。
    /// 背景の色と文字の大きさを見た目ごとに変えるのは、文字認識が背景と文字の大きさで外れる所を 1 回の録画で見つけるため。
    /// ほかの会社の商品名・ロゴ・アイコンは使わない。
    nonisolated enum SampleReadingAppLook: String, CaseIterable, Codable {
        /// 横にめくる形。触ると上下にメニューと進み具合が出る。背景はセピア。
        case paged
        /// 縦にスクロールして読む形。背景は白。
        case scrolling
        /// 縦書きで右から左へめくる形。背景は黒。
        case verticalPaged

        /// 開発者メニューに出す見た目の名前。
        var displayName: String {
            switch self {
            case .paged:
                "横にめくる (セピア)"
            case .scrolling:
                "縦にスクロール (白)"
            case .verticalPaged:
                "縦書きで右から左へめくる (黒)"
            }
        }

        /// 本文の書き方の向き。
        var writingDirection: SampleReadingWritingDirection {
            self == .verticalPaged ? .vertical : .horizontal
        }

        /// 本文の文字の大きさ (pt)。
        ///
        /// 見た目ごとに変えるのは、文字の大きさで文字認識が外れる所を見つけるため。18pt と 20pt は既存の見本の 20pt の前後で、
        /// 17pt はスクロールの形で 1 画面に入る行を増やし、行が上端と下端で切れる場面を増やすため。どの値もページが画面の枠に収まることをテストで確かめる。
        var fontSize: CGFloat {
            switch self {
            case .paged:
                18
            case .scrolling:
                17
            case .verticalPaged:
                20
            }
        }

        /// 背景の色 (赤・緑・青を 0 から 1 で)。セピア・白・黒は、電子書籍のアプリの多くが選べる 3 つの背景の色。
        var backgroundColorComponents: (red: Double, green: Double, blue: Double) {
            switch self {
            case .paged:
                (red: 0.96, green: 0.91, blue: 0.82)
            case .scrolling:
                (red: 1, green: 1, blue: 1)
            case .verticalPaged:
                (red: 0.07, green: 0.07, blue: 0.07)
            }
        }

        /// 本文の文字の色 (赤・緑・青を 0 から 1 で)。黒の背景では、真っ白より少し暗い灰色にする (電子書籍のアプリが黒の背景で眩しさを抑える色に近づけるため)。
        var textColorComponents: (red: Double, green: Double, blue: Double) {
            switch self {
            case .paged:
                (red: 0.25, green: 0.18, blue: 0.1)
            case .scrolling:
                (red: 0.1, green: 0.1, blue: 0.1)
            case .verticalPaged:
                (red: 0.82, green: 0.82, blue: 0.82)
            }
        }

        /// 録画のファイルの名前の、本の名前の所に入れる文字列。録画の workflow が、合図のログの「<本>-<向き>」の所からファイルの名前を作るため、
        /// 既存の見本の本の録画 (`sampleReadingRecordingFileName`) と同じ形の「scenario-<見た目>」にする。
        var recordingName: String {
            "scenario-\(rawValue)"
        }
    }

    /// 見本のビジネス書の本文のページ。読む順。このアプリのために書いた文で、実在の本の本文ではない。
    ///
    /// ビジネス書にある形 (章の見出し・小見出し・箇条書き・番号つきの手順・図と表の説明・脚注・太字) を入れている。
    /// 記法: 行頭の「# 」は章の見出し、「## 」は小見出し、「※」で始まる行は脚注、「**」で囲んだ所は太字。
    /// 1 ページの量は、横にめくる形と縦書きの形のどちらでも、iPhone 17 の画面の本文の枠に収まる量にしている (`SampleReadingAppLookTests`)。
    let sampleReadingBusinessPageMarkups = [
        "# 第2章　会議を短くする三つの決まり\n　会議が長くなる理由の多くは、話し合う中身ではなく、始め方と終わり方にある。この章では、明日から使える**三つの決まり**を紹介する。\n## 決まり1　目的を一文で書く\n　招待を送る前に、会議で決めたいことを一文で書く。書けない時は、まだ会議を開く時ではない。",
        "　目的の一文は、次の形にすると書きやすい。\n・何を決めるか（例：新しい名札の色）\n・誰が決めるか（例：総務の三人）\n・いつまでに決めるか（例：金曜の夕方）\n　この三つがそろうと、呼ぶ人と時間の長さも自然に決まる※1。\n※1　呼ぶ人が五人を超える時は、決める人と聞くだけの人を分けるとよい。",
        "## 決まり2　時間を十五分ずつに切る\n　予定表の初期の長さは三十分か一時間のことが多い。だが、話し合う中身がその長さに合わせて伸びてしまう。\n　そこで、会議の長さを十五分単位で決め、残り五分になったら次の行動を確かめる。",
        "　十五分の会議を進める手順は次のとおり。\n1.　最初の一分で目的の一文を読み上げる\n2.　次の十分で、案を出して比べる\n3.　残りの四分で、誰が何をいつまでにするかを決める\n　手順を紙に書いて机に置いておくと、進行役が替わっても同じ形で進められる。",
        "## 決まり3　決めたことを三行で残す\n　会議の記録は長いほど読まれない。**決めたこと・やる人・期限の三行**だけを、会議が終わる前に全員の前で書く。\n図1　三行の記録の例\n　決めたこと：名札の色を緑にする\n　やる人：佐野\n　期限：十二月十日",
        "表1　会議の種類と長さの目安\n　定例の確認　十五分　週に一回\n　案を比べる　三十分　必要な時\n　振り返り　四十五分　月に一回\n　表の長さは目安で、目的の一文が短く書けた会議ほど、短く終わる傾向がある。",
        "## まとめ\n　三つの決まりは、どれも会議の前か終わりにすることで、話し合いの中身には手を入れない。そのため、職場の習慣を大きく変えずに始められる。\n　次の章では、会議に呼ばれた側が使える工夫を紹介する。",
    ]

    /// 見本のビジネス書のページの記法 `pageMarkup` から、見出しと太字の記法を除いた本文を返す。録画と比べる正解の本文に使う。
    nonisolated func sampleReadingBusinessPlainPageText(pageMarkup: String) -> String {
        pageMarkup.split(separator: "\n", omittingEmptySubsequences: false)
            .map { sampleReadingBusinessLine(markupLine: String($0)).text.replacing("**", with: "") }
            .joined(separator: "\n")
    }

    /// 見本のビジネス書の 1 行の種類。
    nonisolated enum SampleReadingBusinessLineKind {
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
    nonisolated func sampleReadingBusinessLine(markupLine: String) -> (kind: SampleReadingBusinessLineKind, text: String) {
        if markupLine.hasPrefix("# ") {
            return (kind: .chapterHeading, text: String(markupLine.dropFirst(2)))
        }
        if markupLine.hasPrefix("## ") {
            return (kind: .sectionHeading, text: String(markupLine.dropFirst(3)))
        }
        return (kind: markupLine.hasPrefix("※") ? .footnote : .body, text: markupLine)
    }

    /// 見本のビジネス書を、録画から問いまでを通しで動かす処理 (`runSampleReadingPipeline`) に渡す形にした本。本文のページは記法を除いた正解の本文。
    ///
    /// 見本の本の一覧 (`sampleReadingBooks`) には入れない。入れると、品質チェックの macOS アプリが、この本を既存の見本の読書の画面の録画として探すため
    /// (この本の録画は、読書アプリを模倣した見た目の台本の録画で、`sampleReadingRecordings` の形と違う)。
    let sampleReadingBusinessBook = SampleReadingBook(
        id: "kaigi",
        title: "小さな会議の進め方",
        author: "見本 (このアプリのために書いた文)",
        genre: "ビジネス書",
        // 台本の録画は見た目ごとに作り、この値は使わない。横書きと縦書きの両方の見た目で読むことを書いておく
        recordedWritingDirections: [.horizontal, .vertical],
        showsRuby: false,
        source: nil,
        tableOfContents: [],
        indexTerms: [],
        bodyPageMarkups: sampleReadingBusinessPageMarkups.map { sampleReadingBusinessPlainPageText(pageMarkup: $0) }
    )

    /// 見本のビジネス書の本文のブロック (正解の本文の 1 行。段落・見出し・箇条書きの項目・手順・図と表の行・脚注) と、そのブロックのあるページの位置。読む順。
    func sampleReadingBusinessBodyBlocks() -> [(pageIndex: Int, text: String)] {
        sampleReadingBusinessBook.bodyPageMarkups.enumerated().flatMap { pageIndex, pageText in
            capturedScreenLines(pageText: pageText).map { (pageIndex: pageIndex, text: $0) }
        }
    }

    /// `pageMarkup` を、`look` の見た目で読書の画面に描く文字列にして返す。見出しと太字はヒラギノ明朝の太い字、脚注は小さい字にする。
    func sampleReadingBusinessAttributedPage(pageMarkup: String, look: SampleReadingAppLook) -> NSAttributedString {
        let page = NSMutableAttributedString()
        let textColor = CGColor(
            red: look.textColorComponents.red, green: look.textColorComponents.green, blue: look.textColorComponents.blue, alpha: 1
        )
        for (lineIndex, markupLine) in pageMarkup.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let line = sampleReadingBusinessLine(markupLine: String(markupLine))
            let fontSize = look.fontSize * sampleReadingBusinessFontScale(lineKind: line.kind)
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
                                sampleReadingBusinessFontName(lineKind: line.kind, segmentIndex: segmentIndex) as CFString, fontSize, nil
                            ),
                            NSAttributedString.Key(kCTForegroundColorAttributeName as String): textColor,
                            NSAttributedString.Key(kCTVerticalFormsAttributeName as String): look.writingDirection == .vertical,
                            .paragraphStyle: paragraphStyle,
                        ]
                    )
                )
            }
        }
        return page
    }

    /// 種類が `lineKind` の行を「**」で区切った `segmentIndex` 番目 (0 から数える) の区間を描く字の名前。
    /// 奇数番目の区間 (「**」で囲んだ所) と見出しは、ヒラギノ明朝の太い字 (W6。iOS に入っている)、ほかは既存の見本の本と同じ W3。
    nonisolated func sampleReadingBusinessFontName(lineKind: SampleReadingBusinessLineKind, segmentIndex: Int) -> String {
        segmentIndex % 2 == 1 || lineKind == .chapterHeading || lineKind == .sectionHeading ? "HiraginoMinchoProN-W6" : "HiraginoMinchoProN-W3"
    }

    /// 本文の文字の大きさに掛ける倍率。章の見出しは大きく、小見出しは少し大きく、脚注は小さくする (ビジネス書の組版に近い大きさの差にするため)。
    nonisolated func sampleReadingBusinessFontScale(lineKind: SampleReadingBusinessLineKind) -> CGFloat {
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

    /// 台本の 1 場面。doquiz と読書アプリの間を移る画面と、読書の画面のどこを開いているか。
    nonisolated enum SampleReadingScenarioScene: Equatable {
        /// doquiz の本の画面に似た画面 (読書を始める前)。
        case doquizBook
        /// iOS の画面収録の案内に似た表示 (doquiz の本の画面の上に出る)。
        case screenRecordingPrompt
        /// ホーム画面に似た画面。
        case homeScreen
        /// 読書アプリの本の一覧に似た画面。
        case library
        /// めくる形の見た目で、`index` ページ目 (0 から数える) を開いている。
        case page(index: Int)
        /// スクロールの形の見た目で、本文の先頭から画面の高さの `screens` 倍だけ送った所を開いている (本文の終わりより先は終わりで止まる)。
        case scroll(screens: Double)
        /// スクロールの形の見た目で、本文の終わりまで送った所を開いている。
        case scrollEnd
        /// doquiz に戻った画面に似た画面 (読書を終えた後)。
        case doquizReturn
    }

    /// 台本の場面の上に重ねる表示。
    nonisolated enum SampleReadingScenarioOverlay: String, CaseIterable {
        /// 読書アプリのメニュー (触ると上下に出るバーと進み具合)。
        case readingAppMenu
        /// 語を長押しした時の辞書の表示。
        case dictionary
        /// 文を選んだ時のハイライトのメニュー。
        case highlightMenu
        /// iOS の集中モード (おやすみモード) の通知に似た表示。owner が実機で読んだ時に、問いが「おやすみモード」について作られた (issue #166) ため入れる。
        case focusNotification
    }

    /// 台本の 1 歩。`scene` を `overlay` を重ねて `seconds` 秒出す。
    nonisolated struct SampleReadingScenarioStep: Equatable {
        /// 出す場面。
        let scene: SampleReadingScenarioScene
        /// 場面に重ねる表示。無い時は nil。
        let overlay: SampleReadingScenarioOverlay?
        /// 出しておく秒数。
        let seconds: Double
    }

    /// `look` の見た目の台本。読む順。
    ///
    /// 横にめくる形は、読書の前後の画面 (doquiz の本の画面 → 画面収録の案内 → おやすみモードの通知が出たホーム画面 → 本の一覧 → 読む → doquiz に戻る) を含む。
    /// ほかの 2 つは、その見た目に固有の動き (スクロール・縦書きのめくり) だけにする (録画を必要な動きが入る最短の長さにするため)。
    /// 1 秒未満の歩は、1 ページ 1 秒未満で続けてめくる読み方 (owner の「パラパラめくった」) と、スクロールを速く払う読み方。
    /// 最初の歩を 4 秒にするのは、録画の workflow が合図のログを見てから録画を始めるまでの遅れ (1〜2 秒。`DoquizUITests/SampleReadingTests.swift` の `edgePageDwellSeconds`) の後にも最初の画面を残すため。
    /// 最後の歩を 4 秒にするのは、終わりの合図 (最後の歩の後に書く) の前に、最後の画面が落ち着いたフレームを録画に入れるため。
    func sampleReadingScenarioSteps(look: SampleReadingAppLook) -> [SampleReadingScenarioStep] {
        switch look {
        case .paged:
            [
                SampleReadingScenarioStep(scene: .doquizBook, overlay: nil, seconds: 4),
                SampleReadingScenarioStep(scene: .screenRecordingPrompt, overlay: nil, seconds: 3),
                SampleReadingScenarioStep(scene: .homeScreen, overlay: .focusNotification, seconds: 3),
                SampleReadingScenarioStep(scene: .library, overlay: nil, seconds: 3),
                SampleReadingScenarioStep(scene: .page(index: 0), overlay: nil, seconds: 4),
                // 0.6 秒は、1 秒ごとに取り出す画面 (`readingPauseAfterEachImage`) の間にめくり終える速さ
                SampleReadingScenarioStep(scene: .page(index: 1), overlay: nil, seconds: 0.6),
                SampleReadingScenarioStep(scene: .page(index: 2), overlay: nil, seconds: 0.6),
                SampleReadingScenarioStep(scene: .page(index: 3), overlay: nil, seconds: 0.6),
                SampleReadingScenarioStep(scene: .page(index: 4), overlay: nil, seconds: 2),
                // 前のページへ戻る
                SampleReadingScenarioStep(scene: .page(index: 3), overlay: nil, seconds: 3),
                // 同じページに長くとどまり、メニューと辞書を出す
                SampleReadingScenarioStep(scene: .page(index: 4), overlay: nil, seconds: 1),
                SampleReadingScenarioStep(scene: .page(index: 4), overlay: .readingAppMenu, seconds: 2),
                SampleReadingScenarioStep(scene: .page(index: 4), overlay: .dictionary, seconds: 2),
                SampleReadingScenarioStep(scene: .page(index: 4), overlay: nil, seconds: 1),
                SampleReadingScenarioStep(scene: .page(index: 5), overlay: nil, seconds: 1),
                SampleReadingScenarioStep(scene: .page(index: 5), overlay: .highlightMenu, seconds: 2),
                SampleReadingScenarioStep(scene: .page(index: 6), overlay: nil, seconds: 1),
                SampleReadingScenarioStep(scene: .page(index: 6), overlay: .focusNotification, seconds: 2),
                SampleReadingScenarioStep(scene: .doquizReturn, overlay: nil, seconds: 4),
            ]
        case .scrolling:
            // 送る量を画面の高さの 0.45 倍ずつにするのは、どの行も 1.5 秒以上止まった画面のどれかに入るようにするため
            // (送る量が画面の半分より少なければ、隣の歩の画面が重なる)。本文の終わりより先の歩は終わりで止まる
            [SampleReadingScenarioStep(scene: .library, overlay: nil, seconds: 4)]
                + [0, 0.45, 0.9].map { SampleReadingScenarioStep(scene: .scroll(screens: $0), overlay: nil, seconds: 1.5) }
                + [
                    // 速く払って先へ飛び、行を読まずに戻る
                    SampleReadingScenarioStep(scene: .scroll(screens: 2.2), overlay: nil, seconds: 0.5),
                    SampleReadingScenarioStep(scene: .scroll(screens: 1.35), overlay: nil, seconds: 1.5),
                    SampleReadingScenarioStep(scene: .scroll(screens: 1.35), overlay: .readingAppMenu, seconds: 2),
                    SampleReadingScenarioStep(scene: .scroll(screens: 1.8), overlay: nil, seconds: 1.5),
                    SampleReadingScenarioStep(scene: .scroll(screens: 2.25), overlay: .focusNotification, seconds: 2),
                ]
                + [2.7, 3.15, 3.6, 4.05].map { SampleReadingScenarioStep(scene: .scroll(screens: $0), overlay: nil, seconds: 1.5) }
                + [SampleReadingScenarioStep(scene: .scrollEnd, overlay: nil, seconds: 4)]
        case .verticalPaged:
            [
                SampleReadingScenarioStep(scene: .page(index: 0), overlay: nil, seconds: 4),
                SampleReadingScenarioStep(scene: .page(index: 1), overlay: nil, seconds: 0.6),
                SampleReadingScenarioStep(scene: .page(index: 2), overlay: nil, seconds: 0.6),
                SampleReadingScenarioStep(scene: .page(index: 3), overlay: nil, seconds: 2),
                SampleReadingScenarioStep(scene: .page(index: 2), overlay: nil, seconds: 2),
                SampleReadingScenarioStep(scene: .page(index: 3), overlay: nil, seconds: 1),
                SampleReadingScenarioStep(scene: .page(index: 3), overlay: .readingAppMenu, seconds: 2),
                SampleReadingScenarioStep(scene: .page(index: 4), overlay: nil, seconds: 3),
                SampleReadingScenarioStep(scene: .page(index: 5), overlay: nil, seconds: 1),
                SampleReadingScenarioStep(scene: .page(index: 5), overlay: .dictionary, seconds: 2),
                SampleReadingScenarioStep(scene: .page(index: 6), overlay: nil, seconds: 4),
            ]
        }
    }

    /// 本文のページを開いていた秒数の下限。これより短くしか開かなかったページは、取り込まれなくてもよいページとして、合わない所に数えない。
    ///
    /// 1 秒にしたのは、取り込みが 1 秒に 1 回の画面だけを本文の抽出に渡す (`readingPauseAfterEachImage`) ため、
    /// それより短く開いたページは取り込まれるかが画面を取り出す時点で決まり、取り込めないことを誤りと決められないため。
    let sampleReadingScenarioBriefPageSeconds = 1.0

    /// `look` の台本で、続けて開いていた秒数の最も長いものが `sampleReadingScenarioBriefPageSeconds` 未満のページの位置。
    /// スクロールの形は、どの行も 1 秒以上止まった画面に入る台本にしているため空。
    func sampleReadingScenarioBriefPageIndices(look: SampleReadingAppLook) -> Set<Int> {
        var longestSeconds: [Int: Double] = [:]
        var previousPageIndex: Int?
        var continuousSeconds = 0.0
        for step in sampleReadingScenarioSteps(look: look) {
            guard case .page(let pageIndex) = step.scene else {
                previousPageIndex = nil
                continue
            }
            continuousSeconds = pageIndex == previousPageIndex ? continuousSeconds + step.seconds : step.seconds
            longestSeconds[pageIndex] = max(longestSeconds[pageIndex] ?? 0, continuousSeconds)
            previousPageIndex = pageIndex
        }
        return Set(longestSeconds.filter { $0.value < sampleReadingScenarioBriefPageSeconds }.keys)
    }

    /// 本文でない表示の行のまとまり 1 つ。録画で、取り込んだページに残ってはいけない行。
    nonisolated struct SampleReadingNonBodyLineGroup: Equatable {
        /// 表示の名前 (合わない所の一覧に書く)。
        let name: String
        /// 表示に出る行。
        let lines: [String]
        /// アプリが文字ではなく状態 (doquiz が前面にある間か) で除く画面か。録画を流す比べ方はこの状態を持たないため、文字だけで除けたかを報告する。
        let isExcludedByDoquizStateInApp: Bool
    }

    /// 読書の画面の上端に出す本の名前 (電子書籍のアプリの多くがページの上の余白に出す)。
    let sampleReadingRunningHeadLines = [sampleReadingBusinessBook.title]

    /// doquiz の本の画面に似た画面に出す行。本の名前・説明・ボタン・前回の読書。doquiz の実際の文言ではなく、画面の形だけを似せた文。
    let sampleReadingDoquizBookLines = [sampleReadingBusinessBook.title, "読み終えると問いが届く", "読書を始める", "前回の読書　12月3日"]

    /// doquiz に戻った画面に似た画面に出す行。
    let sampleReadingDoquizReturnLines = [sampleReadingBusinessBook.title, "読書を終える", "読んだ範囲から問いを作っています"]

    /// iOS の画面収録の案内に似た表示に出す行。
    let sampleReadingScreenRecordingPromptLines = ["画面収録", "doquiz", "ブロードキャストを開始", "マイク　オフ"]

    /// ホーム画面に似た画面のアプリの名前。どれも見本のビジネス書の本文に出ない語。
    let sampleReadingHomeScreenAppNames = ["時計", "天気", "写真", "カメラ", "地図", "設定", "読書", "doquiz"]

    /// 読書アプリの本の一覧に似た画面に出す行。上から、画面の題・絞り込み・本ごとの名前と著者と進み具合。
    let sampleReadingLibraryLines = [
        "ライブラリ", "すべて　読書中　読了",
        sampleReadingBusinessBook.title, sampleReadingBusinessBook.author, "38%",
        sampleReadingMisakiBook.title, "未読",
    ]

    /// 読書アプリのメニューに出す行。上のバー (戻る先・本の名前・文字の設定・検索) と下のバー (位置・残りの時間・ボタン)。
    let sampleReadingReadingAppMenuLines = ["ライブラリ", sampleReadingBusinessBook.title, "Aa", "検索", "位置 No. 412", "本の残り 1 時間 12 分", "目次", "ブックマーク", "表示"]

    /// 語を長押しした時の辞書の表示に出す行。語の説明は句読点のある文にする (本文のページの判定 `isBodyPageText` が句読点で本文とみなすかを試すため)。
    let sampleReadingDictionaryLines = ["辞書", "目安【めやす】", "おおよその基準。目当て。", "ウェブで調べる"]

    /// 文を選んだ時のハイライトのメニューに出す行。
    let sampleReadingHighlightMenuLines = ["コピー", "ハイライト", "メモを書く", "共有"]

    /// iOS の集中モード (おやすみモード) の通知に似た表示に出す行。実物の文言は確かめていない (owner の実機での確認の項目にする)。
    /// 説明は句読点のある文にする (辞書の表示と同じ理由)。
    let sampleReadingFocusNotificationLines = ["おやすみモード", "オン", "通知は消音されています。設定から変更できます。"]

    /// 台本の場面 `scene` に出る、本文でない表示の行のまとまり。
    func sampleReadingNonBodyLineGroup(scene: SampleReadingScenarioScene) -> SampleReadingNonBodyLineGroup {
        switch scene {
        case .doquizBook:
            SampleReadingNonBodyLineGroup(name: "doquiz の本の画面", lines: sampleReadingDoquizBookLines, isExcludedByDoquizStateInApp: true)
        case .screenRecordingPrompt:
            SampleReadingNonBodyLineGroup(name: "画面収録の案内", lines: sampleReadingScreenRecordingPromptLines, isExcludedByDoquizStateInApp: true)
        case .homeScreen:
            SampleReadingNonBodyLineGroup(name: "ホーム画面", lines: sampleReadingHomeScreenAppNames, isExcludedByDoquizStateInApp: false)
        case .library:
            SampleReadingNonBodyLineGroup(name: "本の一覧", lines: sampleReadingLibraryLines, isExcludedByDoquizStateInApp: false)
        case .page, .scroll, .scrollEnd:
            SampleReadingNonBodyLineGroup(name: "読書の画面の上端の本の名前", lines: sampleReadingRunningHeadLines, isExcludedByDoquizStateInApp: false)
        case .doquizReturn:
            SampleReadingNonBodyLineGroup(name: "doquiz に戻った画面", lines: sampleReadingDoquizReturnLines, isExcludedByDoquizStateInApp: true)
        }
    }

    /// 台本の場面に重ねる表示 `overlay` に出る、本文でない表示の行のまとまり。
    func sampleReadingNonBodyLineGroup(overlay: SampleReadingScenarioOverlay) -> SampleReadingNonBodyLineGroup {
        switch overlay {
        case .readingAppMenu:
            SampleReadingNonBodyLineGroup(name: "読書アプリのメニュー", lines: sampleReadingReadingAppMenuLines, isExcludedByDoquizStateInApp: false)
        case .dictionary:
            SampleReadingNonBodyLineGroup(name: "辞書の表示", lines: sampleReadingDictionaryLines, isExcludedByDoquizStateInApp: false)
        case .highlightMenu:
            SampleReadingNonBodyLineGroup(name: "ハイライトのメニュー", lines: sampleReadingHighlightMenuLines, isExcludedByDoquizStateInApp: false)
        case .focusNotification:
            SampleReadingNonBodyLineGroup(name: "おやすみモードの通知", lines: sampleReadingFocusNotificationLines, isExcludedByDoquizStateInApp: false)
        }
    }

    /// `look` の台本に出る、本文でない表示の行のまとまり。台本に出る順で、同じまとまりは 1 つにする。
    func sampleReadingScenarioNonBodyLineGroups(look: SampleReadingAppLook) -> [SampleReadingNonBodyLineGroup] {
        var groups: [SampleReadingNonBodyLineGroup] = []
        for step in sampleReadingScenarioSteps(look: look) {
            for group in [sampleReadingNonBodyLineGroup(scene: step.scene)] + (step.overlay.map { [sampleReadingNonBodyLineGroup(overlay: $0)] } ?? [])
            where !groups.contains(group) {
                groups.append(group)
            }
        }
        return groups
    }

    /// 録画を流した結果と正解の、合わない所 1 つ。
    nonisolated enum SampleReadingScenarioMismatch: Equatable {
        /// 本文のブロック `block` (`pageIndex` ページ目) が、取り込んだページのどれにも残らなかった。
        /// 除いた画面にあった時は、その画面を除いた理由 `excludedReason`。どの画面からも抽出されなかった時は nil。
        case bodyBlockMissing(block: String, pageIndex: Int, excludedReason: CapturedScreenExclusionReason?)
        /// 本文でない表示 `groupName` の行 `line` が、取り込んだページ (`capturedPageNumbers`。1 から数える) に残った。
        /// `isExcludedByDoquizStateInApp` は、アプリでは doquiz が前面にある間として状態で除く画面か。
        case nonBodyLineRemained(groupName: String, line: String, capturedPageNumbers: [Int], isExcludedByDoquizStateInApp: Bool)
    }

    /// 録画を流した結果を正解と比べた結果。
    nonisolated struct SampleReadingScenarioComparison: Equatable {
        /// 合わない所。本文のブロックの読む順の後に、本文でない表示の台本に出る順。
        let mismatches: [SampleReadingScenarioMismatch]
        /// 1 秒未満しか開かなかったページの本文のブロックと、取り込んだページに残ったか。読む順。合わない所には数えない。
        let briefBodyBlocks: [SampleReadingBriefBodyBlock]
        /// 比べた本文のブロックの数 (1 秒未満しか開かなかったページのブロックを除く)。
        let comparedBodyBlockCount: Int
    }

    /// 1 秒未満しか開かなかったページの本文のブロック 1 つと、取り込んだページに残ったか。
    nonisolated struct SampleReadingBriefBodyBlock: Equatable {
        /// ブロックの文。
        let block: String
        /// ブロックのあるページの位置。
        let pageIndex: Int
        /// 取り込んだページのどれかに残ったか。
        let remained: Bool
    }

    /// 文字の 2 字の並びが重なる割合の下限。これ以上重なる時に、その文が取り込んだ文に残ったとみなす。
    ///
    /// 0.8 にしたのは、文字認識の読み違い (1 字の読み違いで、その字を含む 2 字の並び 2 つが外れる) が 10 字に 1 字ほどあっても残ったとみなし、
    /// 文の半分を取りこぼした時は残らなかったとみなすため。既存の見本の録画の一致の度合いの下限 (`sampleReadingMatchRateLowerBound` の 0.9) より低いのは、
    /// 短い行 (2〜10 字) では 1 字の読み違いで割合が大きく下がるため。
    let sampleReadingBigramCoverageLowerBound = 0.8

    /// `text` から空白と改行を除いた文字の、隣り合う 2 字の並びの集まり。2 字に満たない時は空。
    nonisolated func sampleReadingBigrams(text: String) -> Set<String> {
        let characters = Array(sampleReadingComparedText(text: text))
        guard characters.count >= 2 else {
            return []
        }
        return Set((0..<(characters.count - 1)).map { String(characters[$0...($0 + 1)]) })
    }

    /// `text` の 2 字の並びのうち、`otherBigrams` に入っているものの割合 (0 から 1)。`text` が 2 字に満たない時は 0。
    nonisolated func sampleReadingBigramCoverage(text: String, otherBigrams: Set<String>) -> Double {
        let bigrams = sampleReadingBigrams(text: text)
        guard !bigrams.isEmpty else {
            return 0
        }
        return Double(bigrams.intersection(otherBigrams).count) / Double(bigrams.count)
    }

    /// 録画を流して取り込んだページの文 `capturedPageTexts` (取り込んだ順) と除いた画面 `excludedScreens` を、正解と比べる。
    ///
    /// - 本文のブロック `bodyBlocks` は、取り込んだページの全部をつないだ文に、2 字の並びが下限 (`sampleReadingBigramCoverageLowerBound`) 以上重なれば残ったとみなす
    ///   (スクロールの形では、1 つのブロックが 2 つの画面にまたがって取り込まれるため、ページごとではなく全部で比べる)。
    ///   残らなかったブロックは、除いた画面のどれかに下限以上重なればその理由を付けて、合わない所にする。`briefPageIndices` のページのブロックは合わない所にせず、残ったかだけを返す
    /// - 本文でない表示の行 `nonBodyLineGroups` は、取り込んだページのどれかに下限以上重なれば残ったとみなし、合わない所にする。
    ///   本文に出る行 (本文の全部に下限以上重なる行) と、2 字に満たない行は、本文と見分けられないため比べない
    func sampleReadingScenarioComparison(
        bodyBlocks: [(pageIndex: Int, text: String)],
        briefPageIndices: Set<Int>,
        nonBodyLineGroups: [SampleReadingNonBodyLineGroup],
        capturedPageTexts: [String],
        excludedScreens: [ExcludedCapturedScreen]
    ) -> SampleReadingScenarioComparison {
        let capturedBigrams = sampleReadingBigrams(text: capturedPageTexts.joined(separator: "\n"))
        let capturedPageBigrams = capturedPageTexts.map { sampleReadingBigrams(text: $0) }
        let bodyBigrams = sampleReadingBigrams(text: bodyBlocks.map(\.text).joined(separator: "\n"))
        var mismatches: [SampleReadingScenarioMismatch] = []
        var briefBodyBlocks: [SampleReadingBriefBodyBlock] = []
        for bodyBlock in bodyBlocks {
            let remained = sampleReadingBigramCoverage(text: bodyBlock.text, otherBigrams: capturedBigrams) >= sampleReadingBigramCoverageLowerBound
            if briefPageIndices.contains(bodyBlock.pageIndex) {
                briefBodyBlocks.append(SampleReadingBriefBodyBlock(block: bodyBlock.text, pageIndex: bodyBlock.pageIndex, remained: remained))
            } else if !remained {
                mismatches.append(
                    .bodyBlockMissing(
                        block: bodyBlock.text,
                        pageIndex: bodyBlock.pageIndex,
                        excludedReason: excludedScreens.first {
                            sampleReadingBigramCoverage(text: bodyBlock.text, otherBigrams: sampleReadingBigrams(text: $0.text))
                                >= sampleReadingBigramCoverageLowerBound
                        }?.reason
                    )
                )
            }
        }
        for group in nonBodyLineGroups {
            for line in group.lines
            where !sampleReadingBigrams(text: line).isEmpty
                && sampleReadingBigramCoverage(text: line, otherBigrams: bodyBigrams) < sampleReadingBigramCoverageLowerBound
            {
                let capturedPageNumbers = capturedPageBigrams.indices.filter {
                    sampleReadingBigramCoverage(text: line, otherBigrams: capturedPageBigrams[$0]) >= sampleReadingBigramCoverageLowerBound
                }
                .map { $0 + 1 }
                if !capturedPageNumbers.isEmpty {
                    mismatches.append(
                        .nonBodyLineRemained(
                            groupName: group.name,
                            line: line,
                            capturedPageNumbers: capturedPageNumbers,
                            isExcludedByDoquizStateInApp: group.isExcludedByDoquizStateInApp
                        )
                    )
                }
            }
        }
        return SampleReadingScenarioComparison(
            mismatches: mismatches,
            briefBodyBlocks: briefBodyBlocks,
            comparedBodyBlockCount: bodyBlocks.filter { !briefPageIndices.contains($0.pageIndex) }.count
        )
    }

    /// `look` の台本の録画を流して取り込んだページの文と除いた画面を、正解と比べる (`sampleReadingScenarioComparison` に見本のビジネス書と台本の正解を渡す)。
    func sampleReadingScenarioComparison(
        look: SampleReadingAppLook,
        capturedPageTexts: [String],
        excludedScreens: [ExcludedCapturedScreen]
    ) -> SampleReadingScenarioComparison {
        sampleReadingScenarioComparison(
            bodyBlocks: sampleReadingBusinessBodyBlocks(),
            briefPageIndices: sampleReadingScenarioBriefPageIndices(look: look),
            nonBodyLineGroups: sampleReadingScenarioNonBodyLineGroups(look: look),
            capturedPageTexts: capturedPageTexts,
            excludedScreens: excludedScreens
        )
    }

    /// 比べた結果を、人が読む一覧の文にして返す (PR 本文とテストの出力に使う)。
    func sampleReadingScenarioReport(look: SampleReadingAppLook, comparison: SampleReadingScenarioComparison) -> String {
        let mismatchLines = comparison.mismatches.map { mismatch in
            switch mismatch {
            case .bodyBlockMissing(let block, let pageIndex, let excludedReason):
                "- 本文が残らなかった: \(pageIndex + 1) ページ目の「\(block)」 ("
                    // 除いた理由が無いのは、どの画面からも抽出されなかった時 (`bodyBlockMissing` の excludedReason の説明)
                    + (excludedReason.map { "除いた画面にあった。理由: \($0.rawValue)" } ?? "どの画面からも抽出されなかった") + ")"
            case .nonBodyLineRemained(let groupName, let line, let capturedPageNumbers, let isExcludedByDoquizStateInApp):
                "- 本文でない表示が残った: \(groupName) の「\(line)」 (取り込んだページ \(capturedPageNumbers.map(String.init).joined(separator: ", ")))"
                    + (isExcludedByDoquizStateInApp ? " ※アプリでは doquiz が前面にある間として除く画面" : "")
            }
        }
        let briefLines = comparison.briefBodyBlocks.map { briefBodyBlock in
            "- \(briefBodyBlock.pageIndex + 1) ページ目の「\(briefBodyBlock.block)」: \(briefBodyBlock.remained ? "残った" : "残らなかった")"
        }
        return
            (["\(look.displayName) の録画: 合わない所 \(comparison.mismatches.count) 件 (比べた本文のブロック \(comparison.comparedBodyBlockCount) 個)"]
            + (mismatchLines.isEmpty ? ["- なし"] : mismatchLines)
            + (briefLines.isEmpty ? [] : ["1 秒未満しか開かなかったページ (合わない所に数えない):"] + briefLines))
            .joined(separator: "\n")
    }
#endif
