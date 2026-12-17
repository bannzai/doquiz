#if DEBUG
    import Foundation

    /// 本文でない表示の行のまとまり 1 つ。録画で、取り込んだページに残ってはいけない行。
    nonisolated struct SampleReadingNonBodyLineGroup: Hashable {
        /// 表示の名前 (合わない所の一覧に書く)。
        let name: String
        /// 表示に出る行。
        let lines: [String]
        /// アプリが文字ではなく状態 (doquiz が前面にある間か) で除く画面か。録画を流す比べ方はこの状態を持たないため、文字だけで除けたかを報告する。
        let isExcludedByDoquizStateInApp: Bool
    }

    /// doquiz の本の画面に似た画面に出す行 (本の名前の後に続く)。説明・ボタン・前回の読書。doquiz の実際の文言ではなく、画面の形だけを似せた文。
    let sampleReadingDoquizBookLines = ["読み終えると問いが届く", "読書を始める", "前回の読書　12月3日"]

    /// doquiz に戻った画面に似た画面に出す行 (本の名前の後に続く)。
    let sampleReadingDoquizReturnLines = ["読書を終える", "読んだ範囲から問いを作っています"]

    /// iOS の画面収録の案内に似た表示に出す行。
    let sampleReadingScreenRecordingPromptLines = ["画面収録", "doquiz", "ブロードキャストを開始", "マイク　オフ"]

    /// ホーム画面に似た画面のアプリの名前。どれも見本の本の本文に出ない語。
    let sampleReadingHomeScreenAppNames = ["時計", "天気", "写真", "カメラ", "地図", "設定", "読書", "doquiz"]

    /// 読書アプリの本の一覧に似た画面の、本の行より上の行 (画面の題・絞り込み)。本の行は見本の本ごとに名前と進み具合 (`sampleReadingLibraryProgressTexts`)。
    let sampleReadingLibraryHeaderLines = ["ライブラリ", "すべて　読書中　読了"]

    /// 本の一覧に似た画面の、見本の本 (`sampleReadingAppBooks` の順) ごとの進み具合。
    let sampleReadingLibraryProgressTexts = ["38%", "未読"]

    /// 読書アプリのメニューに出す行。`book` を読んでいる時の、上のバー (戻る先・本の名前・文字の設定・検索) と下のバー (位置・残りの時間・ボタン)。
    func sampleReadingReadingAppMenuLines(book: SampleReadingBook) -> (top: [String], bottom: [String]) {
        (top: ["ライブラリ", book.title, "Aa", "検索"], bottom: ["位置 No. 412", "本の残り 1 時間 12 分", "目次", "ブックマーク", "表示"])
    }

    /// 語を長押しした時の辞書の表示に出す行。語の説明は句読点のある文にする (本文のページの判定 `isBodyPageText` が句読点で本文とみなすかを試すため)。
    let sampleReadingDictionaryLines = ["辞書", "目安【めやす】", "おおよその基準。目当て。", "ウェブで調べる"]

    /// 文を選んだ時のハイライトのメニューに出す行。
    let sampleReadingHighlightMenuLines = ["コピー", "ハイライト", "メモを書く", "共有"]

    /// iOS の集中モード (おやすみモード) の通知に似た表示に出す行。実物の文言は確かめていない (owner の実機での確認の項目にする)。
    /// 説明は句読点のある文にする (辞書の表示と同じ理由)。
    let sampleReadingFocusNotificationLines = ["おやすみモード", "オン", "通知は消音されています。設定から変更できます。"]

    /// メッセージのアプリの通知に似た表示に出す行。本文は、見本の本の語 (会議・十分) を含む句読点のある文にする
    /// (本文に似た文が、本文でないのに取り込まれるかを見つけるため)。送った人の名前は架空の人で、見本の本に出ない名前にする
    /// (本文に出る行は、本文と見分けられないため比べる対象から外れる。`sampleReadingScenarioComparison`)。
    let sampleReadingMessageNotificationLines = ["メッセージ", "たった今", "森田", "明日の会議、十分だけ早めに始めてもいいですか？"]

    /// カレンダーの予定の通知に似た表示に出す行。
    let sampleReadingCalendarNotificationLines = ["カレンダー", "15 分後", "週の振り返り", "15:00〜15:45　第二会議室"]

    /// 台本の場面 `scene` に出る、本文でない表示の行のまとまり。`book` は読んでいる本 (本の名前を出す画面に使う)。
    func sampleReadingNonBodyLineGroup(scene: SampleReadingScenarioScene, book: SampleReadingBook) -> SampleReadingNonBodyLineGroup {
        switch scene {
        case .doquizBook:
            SampleReadingNonBodyLineGroup(name: "doquiz の本の画面", lines: [book.title] + sampleReadingDoquizBookLines, isExcludedByDoquizStateInApp: true)
        case .screenRecordingPrompt:
            SampleReadingNonBodyLineGroup(name: "画面収録の案内", lines: sampleReadingScreenRecordingPromptLines, isExcludedByDoquizStateInApp: true)
        case .homeScreen:
            SampleReadingNonBodyLineGroup(name: "ホーム画面", lines: sampleReadingHomeScreenAppNames, isExcludedByDoquizStateInApp: false)
        case .library:
            SampleReadingNonBodyLineGroup(
                name: "本の一覧",
                lines: sampleReadingLibraryHeaderLines + zip(sampleReadingAppBooks, sampleReadingLibraryProgressTexts).flatMap { [$0.0.title, $0.1] },
                isExcludedByDoquizStateInApp: false
            )
        case .page, .pageTurn, .scroll, .scrollEnd:
            SampleReadingNonBodyLineGroup(name: "読書の画面の上端の本の名前", lines: [book.title], isExcludedByDoquizStateInApp: false)
        case .doquizReturn:
            SampleReadingNonBodyLineGroup(name: "doquiz に戻った画面", lines: [book.title] + sampleReadingDoquizReturnLines, isExcludedByDoquizStateInApp: true)
        }
    }

    /// 台本の場面に重ねる表示 `overlay` に出る、本文でない表示の行のまとまり。`book` は読んでいる本 (メニューに本の名前を出す)。
    func sampleReadingNonBodyLineGroup(overlay: SampleReadingScenarioOverlay, book: SampleReadingBook) -> SampleReadingNonBodyLineGroup {
        switch overlay {
        case .readingAppMenu:
            SampleReadingNonBodyLineGroup(
                name: "読書アプリのメニュー", lines: sampleReadingReadingAppMenuLines(book: book).top + sampleReadingReadingAppMenuLines(book: book).bottom,
                isExcludedByDoquizStateInApp: false
            )
        case .dictionary:
            SampleReadingNonBodyLineGroup(name: "辞書の表示", lines: sampleReadingDictionaryLines, isExcludedByDoquizStateInApp: false)
        case .highlightMenu:
            SampleReadingNonBodyLineGroup(name: "ハイライトのメニュー", lines: sampleReadingHighlightMenuLines, isExcludedByDoquizStateInApp: false)
        case .focusNotification:
            SampleReadingNonBodyLineGroup(name: "おやすみモードの通知", lines: sampleReadingFocusNotificationLines, isExcludedByDoquizStateInApp: false)
        case .messageNotification:
            SampleReadingNonBodyLineGroup(name: "メッセージの通知", lines: sampleReadingMessageNotificationLines, isExcludedByDoquizStateInApp: false)
        case .calendarNotification:
            SampleReadingNonBodyLineGroup(name: "カレンダーの通知", lines: sampleReadingCalendarNotificationLines, isExcludedByDoquizStateInApp: false)
        }
    }

    /// 台本 `recording` に出る、本文でない表示の行のまとまり。台本に出る順で、同じまとまりは 1 つにする。
    func sampleReadingScenarioNonBodyLineGroups(recording: SampleReadingScenarioRecording) -> [SampleReadingNonBodyLineGroup] {
        var groups: [SampleReadingNonBodyLineGroup] = []
        for step in recording.steps {
            for group in [sampleReadingNonBodyLineGroup(scene: step.scene, book: recording.book)]
                + (step.overlay.map { [sampleReadingNonBodyLineGroup(overlay: $0, book: recording.book)] } ?? [])
            where !groups.contains(group) {
                groups.append(group)
            }
        }
        return groups
    }

    /// 録画を流した結果と正解の、合わない所 1 つ。
    nonisolated enum SampleReadingScenarioMismatch: Hashable {
        /// 本文のブロック `block` (`pageIndex` ページ目) が、取り込んだページのどれにも残らなかった。
        /// 除いた画面にあった時は、その画面を除いた理由 `excludedReason`。どの画面からも抽出されなかった時は nil。
        case bodyBlockMissing(block: String, pageIndex: Int, excludedReason: CapturedScreenExclusionReason?)
        /// 本文でない表示 `groupName` の行 `line` が、取り込んだページ (`capturedPageNumbers`。1 から数える) に残った。
        /// `isExcludedByDoquizStateInApp` は、アプリでは doquiz が前面にある間として状態で除く画面か。
        case nonBodyLineRemained(groupName: String, line: String, capturedPageNumbers: [Int], isExcludedByDoquizStateInApp: Bool)
    }

    /// 1 秒未満しか開かなかったページの本文のブロック 1 つと、取り込んだページに残ったか。
    nonisolated struct SampleReadingBriefBodyBlock: Hashable {
        /// ブロックの文。
        let block: String
        /// ブロックのあるページの位置。
        let pageIndex: Int
        /// 取り込んだページのどれかに残ったか。
        let remained: Bool
    }

    /// 録画を流した結果を正解と比べた結果。
    nonisolated struct SampleReadingScenarioComparison: Hashable {
        /// 合わない所。本文のブロックの読む順の後に、本文でない表示の台本に出る順。
        let mismatches: [SampleReadingScenarioMismatch]
        /// 1 秒未満しか開かなかったページの本文のブロックと、取り込んだページに残ったか。読む順。合わない所には数えない。
        let briefBodyBlocks: [SampleReadingBriefBodyBlock]
        /// 比べた本文のブロックの数 (1 秒未満しか開かなかったページのブロックと、台本が開かなかったページのブロックを除く)。
        let comparedBodyBlockCount: Int

        /// 比べた本文のブロックのうち、取り込んだページに残った割合 (0 から 1)。比べたブロックが無い時は 1。
        var bodyBlockRecall: Double {
            comparedBodyBlockCount == 0
                ? 1
                : Double(comparedBodyBlockCount - mismatches.count { if case .bodyBlockMissing = $0 { true } else { false } })
                    / Double(comparedBodyBlockCount)
        }

        /// 本文でない表示の行が残った数。
        var remainedNonBodyLineCount: Int {
            mismatches.count { if case .nonBodyLineRemained = $0 { true } else { false } }
        }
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

    /// 本文でない表示のまとまり `groups` の行のうち、取り込んだページに残ったかを比べる行 (まとまりと行の組。まとまりの順・行の順)。
    ///
    /// 比べないのは、2 字に満たない行と、本文 (2 字の並び `bodyBigrams`) に下限以上重なる行 (本文と見分けられないため) と、
    /// ほかのまとまりの行の一部に下限以上重なる行 (ホーム画面の「設定」と通知の「設定から変更できます。」のように、どちらの表示から残ったかを見分けられないため。
    /// CodeRabbit の代わりのレビューの指摘)。同じ行がほかのまとまりにもそのまま出る時 (本の名前など) は、その行の重なりは数えない。
    func sampleReadingComparedNonBodyLines(
        groups: [SampleReadingNonBodyLineGroup], bodyBigrams: Set<String>
    ) -> [(group: SampleReadingNonBodyLineGroup, line: String)] {
        groups.flatMap { group in
            group.lines.filter { line in
                !sampleReadingBigrams(text: line).isEmpty
                    && sampleReadingBigramCoverage(text: line, otherBigrams: bodyBigrams) < sampleReadingBigramCoverageLowerBound
                    && sampleReadingBigramCoverage(
                        text: line,
                        otherBigrams: sampleReadingBigrams(
                            text: groups.filter { $0 != group }.flatMap(\.lines).filter { $0 != line }.joined(separator: "\n")
                        )
                    ) < sampleReadingBigramCoverageLowerBound
            }
            .map { (group: group, line: $0) }
        }
    }

    /// 録画を流して取り込んだページの文 `capturedPageTexts` (取り込んだ順) と除いた画面 `excludedScreens` を、正解と比べる。
    ///
    /// - 本文のブロック `bodyBlocks` のうち、台本が開いたページ `openedPageIndices` のものを、取り込んだページの全部をつないだ文に
    ///   2 字の並びが下限 (`sampleReadingBigramCoverageLowerBound`) 以上重なれば残ったとみなす
    ///   (スクロールの形では、1 つのブロックが 2 つの画面にまたがって取り込まれるため、ページごとではなく全部で比べる)。
    ///   残らなかったブロックは、除いた画面のどれかに下限以上重なればその理由を付けて、合わない所にする。`briefPageIndices` のページのブロックは合わない所にせず、残ったかだけを返す
    /// - 本文でない表示の行 `nonBodyLineGroups` は、取り込んだページのどれかに下限以上重なれば残ったとみなし、合わない所にする。
    ///   本文に出る行 (本文の全部に下限以上重なる行) と、2 字に満たない行は、本文と見分けられないため比べない。
    ///   ほかの表示の行の一部に重なる行も、どちらの表示から残ったかを見分けられないため比べない (同じ行がほかの表示にもそのまま出る時は比べる)
    func sampleReadingScenarioComparison(
        bodyBlocks: [(pageIndex: Int, text: String)],
        openedPageIndices: Set<Int>,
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
        var comparedBodyBlockCount = 0
        for bodyBlock in bodyBlocks where openedPageIndices.contains(bodyBlock.pageIndex) {
            let remained = sampleReadingBigramCoverage(text: bodyBlock.text, otherBigrams: capturedBigrams) >= sampleReadingBigramCoverageLowerBound
            if briefPageIndices.contains(bodyBlock.pageIndex) {
                briefBodyBlocks.append(SampleReadingBriefBodyBlock(block: bodyBlock.text, pageIndex: bodyBlock.pageIndex, remained: remained))
                continue
            }
            comparedBodyBlockCount += 1
            if !remained {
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
        for (group, line) in sampleReadingComparedNonBodyLines(groups: nonBodyLineGroups, bodyBigrams: bodyBigrams) {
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
        return SampleReadingScenarioComparison(
            mismatches: mismatches, briefBodyBlocks: briefBodyBlocks, comparedBodyBlockCount: comparedBodyBlockCount
        )
    }

    /// 台本 `recording` の録画を流して取り込んだページの文と除いた画面を、正解 (本の本文のブロック・台本が開いたページ・本文でない表示) と比べる。
    func sampleReadingScenarioComparison(
        recording: SampleReadingScenarioRecording,
        capturedPageTexts: [String],
        excludedScreens: [ExcludedCapturedScreen]
    ) -> SampleReadingScenarioComparison {
        sampleReadingScenarioComparison(
            bodyBlocks: sampleReadingAppBodyBlocks(book: recording.book),
            openedPageIndices: sampleReadingScenarioOpenedPageIndices(steps: recording.steps, pageCount: recording.book.bodyPageMarkups.count),
            briefPageIndices: sampleReadingScenarioBriefPageIndices(steps: recording.steps),
            nonBodyLineGroups: sampleReadingScenarioNonBodyLineGroups(recording: recording),
            capturedPageTexts: capturedPageTexts,
            excludedScreens: excludedScreens
        )
    }

    /// 比べた結果を、人が読む一覧の文にして返す (PR 本文とテストの出力に使う)。`title` は一覧の先頭に書く録画の名前。
    func sampleReadingScenarioReport(title: String, comparison: SampleReadingScenarioComparison) -> String {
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
            (["\(title): 合わない所 \(comparison.mismatches.count) 件 (比べた本文のブロック \(comparison.comparedBodyBlockCount) 個)"]
            + (mismatchLines.isEmpty ? ["- なし"] : mismatchLines)
            + (briefLines.isEmpty ? [] : ["1 秒未満しか開かなかったページ (合わない所に数えない):"] + briefLines))
            .joined(separator: "\n")
    }
#endif
