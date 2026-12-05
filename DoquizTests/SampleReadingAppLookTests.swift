import CoreGraphics
import CoreText
import Foundation
import Testing

@testable import Doquiz

/// 読書アプリを模倣した見た目の見本 (見本のビジネス書・台本・録画と正解の比べ方) を確かめる。
@MainActor struct SampleReadingAppLookTests {
    /// めくる形の見た目 (横にめくる・縦書き) で、見本のビジネス書のどのページも iPhone 17 の画面の本文の枠に全部収まることを確かめる。
    ///
    /// 収まらない文は画面に出ないまま正解に入り、本文が残らなかった所として数えられるため。
    /// 枠の大きさは、既存の見本の本の検査 (`SampleReadingBookTests`) と同じく、iPhone 17 の画面 (402 × 874pt) から安全な領域の外 (上 62pt・下 34pt) と `sampleReadingTextInsets` を引いた大きさ。
    @Test(arguments: [SampleReadingAppLook.paged, .verticalPaged])
    func ビジネス書のどのページも画面の枠に収まる(look: SampleReadingAppLook) {
        let frameSize = CGSize(
            width: 402 - sampleReadingTextInsets.leading - sampleReadingTextInsets.trailing,
            height: 874 - 62 - 34 - sampleReadingTextInsets.top - sampleReadingTextInsets.bottom
        )
        for pageMarkup in sampleReadingBusinessPageMarkups {
            let attributedPage = sampleReadingBusinessAttributedPage(pageMarkup: pageMarkup, look: look)
            #expect(
                CTFrameGetVisibleStringRange(sampleReadingFrame(attributedPage: attributedPage, writingDirection: look.writingDirection, size: frameSize)).length
                    == attributedPage.length,
                "\(look) で枠に収まらないページ: \(pageMarkup)"
            )
        }
    }

    /// 見出し・太字の記法は正解の本文から除き、脚注と字下げはそのまま残す。
    @Test func 見出しと太字の記法は正解の本文に残らない() {
        #expect(
            sampleReadingBusinessPlainPageText(pageMarkup: "# 第1章　始め\n　**太字**の文。\n## 小見出し\n※1　脚注")
                == "第1章　始め\n　太字の文。\n小見出し\n※1　脚注"
        )
    }

    /// 見本のビジネス書が、issue #166 の挙げたビジネス書の形 (見出し・小見出し・箇条書き・番号つきの手順・図と表の説明・脚注・太字) を全部含む。
    @Test func 見本のビジネス書は見出し・箇条書き・手順・図表・脚注・太字を含む() {
        let markup = sampleReadingBusinessPageMarkups.joined(separator: "\n")
        #expect(markup.contains("\n# ") || markup.hasPrefix("# "))
        #expect(markup.contains("\n## "))
        #expect(markup.contains("\n・"))
        #expect(markup.contains("\n1.　"))
        #expect(markup.contains("図1"))
        #expect(markup.contains("表1"))
        #expect(markup.contains("\n※1"))
        #expect(markup.contains("**"))
    }

    /// 1 秒未満しか開かなかったページは、台本で続けてめくった途中のページだけで、後で戻って長く開いたページは含まない。
    @Test func 一秒未満しか開かなかったページは続けてめくった途中のページだけ() {
        // 横にめくる形は 2〜4 ページ目を 0.6 秒ずつめくり、4 ページ目には後で 3 秒戻る
        #expect(sampleReadingScenarioBriefPageIndices(look: .paged) == [1, 2])
        // 縦書きの形は 2・3 ページ目を 0.6 秒ずつめくり、3 ページ目には後で 2 秒戻る
        #expect(sampleReadingScenarioBriefPageIndices(look: .verticalPaged) == [1])
        #expect(sampleReadingScenarioBriefPageIndices(look: .scrolling).isEmpty)
    }

    /// 台本は、どの見た目でも本文の全部のページ (スクロールの形は終わりまで) を開き、最初と最後の歩は録画の遅れの分だけ長い。
    @Test(arguments: SampleReadingAppLook.allCases)
    func 台本は本文の全部を開き最初と最後の歩が長い(look: SampleReadingAppLook) throws {
        let steps = sampleReadingScenarioSteps(look: look)
        if look == .scrolling {
            #expect(steps.contains { $0.scene == .scrollEnd })
        } else {
            #expect(
                Set(
                    steps.compactMap { step -> Int? in
                        if case .page(let pageIndex) = step.scene { return pageIndex }
                        return nil
                    }) == Set(sampleReadingBusinessPageMarkups.indices)
            )
        }
        #expect(try #require(steps.first).seconds >= 4)
        #expect(try #require(steps.last).seconds >= 4)
    }

    /// 横にめくる形の台本だけが、読書の前後の画面 (doquiz の本の画面・画面収録の案内・ホーム画面・本の一覧・doquiz に戻った画面) とおやすみモードの通知を含む。
    @Test func 横にめくる形の台本は読書の前後の画面を含む() {
        let scenes = sampleReadingScenarioSteps(look: .paged).map(\.scene)
        for scene in [SampleReadingScenarioScene.doquizBook, .screenRecordingPrompt, .homeScreen, .library, .doquizReturn] {
            #expect(scenes.contains(scene), "\(scene) が無い")
        }
        #expect(Set(sampleReadingScenarioSteps(look: .paged).compactMap(\.overlay)) == Set(SampleReadingScenarioOverlay.allCases))
    }

    /// 本文でない表示のどの行も、本文に出ない (本文に出る行は比べる対象から外れ、残っても見つけられないため)。
    @Test(arguments: SampleReadingAppLook.allCases)
    func 本文でない表示の行は本文に出ない(look: SampleReadingAppLook) {
        let bodyBigrams = sampleReadingBigrams(text: sampleReadingBusinessBodyBlocks().map(\.text).joined(separator: "\n"))
        for group in sampleReadingScenarioNonBodyLineGroups(look: look) {
            for line in group.lines {
                #expect(sampleReadingBigrams(text: line).count >= 1, "\(group.name) の「\(line)」が 2 字に満たない")
                #expect(
                    sampleReadingBigramCoverage(text: line, otherBigrams: bodyBigrams) < sampleReadingBigramCoverageLowerBound,
                    "\(group.name) の「\(line)」が本文に出る"
                )
            }
        }
    }

    /// 2 字の並びの重なりの割合は、空白と改行を除いて数え、2 字に満たない文は 0 になる。
    @Test func 二字の並びの重なりは空白と改行を除いて数える() {
        #expect(sampleReadingBigramCoverage(text: "会議を 短く", otherBigrams: sampleReadingBigrams(text: "会議を\n短く")) == 1)
        #expect(sampleReadingBigramCoverage(text: "会議を短く", otherBigrams: sampleReadingBigrams(text: "会議を")) == 0.5)
        // 2 字に満たない文は比べられないため 0
        #expect(sampleReadingBigramCoverage(text: "会", otherBigrams: sampleReadingBigrams(text: "会議")) == 0)
    }

    /// 本文のブロックの比べ方の境界: 全部が取り込まれた時と 1 字だけ読み違えた時は残ったとみなし、半分を落とした時は残らなかったとみなす。
    /// 残らなかったブロックが除いた画面にあった時は、その理由を付ける。
    @Test func 本文のブロックは2字の並びの重なりで残ったかを決める() {
        let block = "会議の長さを十五分単位で決め、残り五分になったら次の行動を確かめる。"
        /// `block` 1 つだけを正解の本文にして、取り込んだページの文 `capturedPageTexts` と除いた画面 `excludedScreens` を比べた結果を返す。
        func comparison(capturedPageTexts: [String], excludedScreens: [ExcludedCapturedScreen] = []) -> SampleReadingScenarioComparison {
            sampleReadingScenarioComparison(
                bodyBlocks: [(pageIndex: 0, text: block)],
                briefPageIndices: [],
                nonBodyLineGroups: [],
                capturedPageTexts: capturedPageTexts,
                excludedScreens: excludedScreens
            )
        }
        #expect(comparison(capturedPageTexts: ["前の行\n" + block]).mismatches.isEmpty)
        // 2 つの画面にまたがって取り込まれた時も残ったとみなす (スクロールの形)
        #expect(comparison(capturedPageTexts: [String(block.prefix(18)), String(block.dropFirst(17))]).mismatches.isEmpty)
        // 1 字の読み違い (「五」を「玉」)
        #expect(comparison(capturedPageTexts: [block.replacing("残り五分", with: "残り玉分")]).mismatches.isEmpty)
        #expect(
            comparison(capturedPageTexts: [String(block.prefix(block.count / 2))]).mismatches
                == [.bodyBlockMissing(block: block, pageIndex: 0, excludedReason: nil)]
        )
        #expect(
            comparison(capturedPageTexts: [], excludedScreens: [ExcludedCapturedScreen(text: block, reason: .samePageAsPreviousPage)]).mismatches
                == [.bodyBlockMissing(block: block, pageIndex: 0, excludedReason: .samePageAsPreviousPage)]
        )
    }

    /// 1 秒未満しか開かなかったページのブロックは、残らなくても合わない所に数えず、残ったかだけを返す。
    @Test func 一秒未満しか開かなかったページのブロックは合わない所に数えない() {
        let result = sampleReadingScenarioComparison(
            bodyBlocks: [(pageIndex: 0, text: "長く開いたページの文。"), (pageIndex: 1, text: "速くめくったページの文。")],
            briefPageIndices: [1],
            nonBodyLineGroups: [],
            capturedPageTexts: [],
            excludedScreens: []
        )
        #expect(result.mismatches == [.bodyBlockMissing(block: "長く開いたページの文。", pageIndex: 0, excludedReason: nil)])
        #expect(result.briefBodyBlocks == [SampleReadingBriefBodyBlock(block: "速くめくったページの文。", pageIndex: 1, remained: false)])
        #expect(result.comparedBodyBlockCount == 1)
    }

    /// 本文でない表示の行は、取り込んだページに残った時だけ合わない所にし、残ったページの番号を返す。
    /// 本文に出る行と 2 字に満たない行は、本文と見分けられないため比べない。
    @Test func 本文でない表示の行は取り込んだページに残った時だけ合わない所にする() {
        let group = SampleReadingNonBodyLineGroup(
            name: "おやすみモードの通知", lines: ["通知は消音されています。", "会議の記録", "オ"], isExcludedByDoquizStateInApp: false
        )
        #expect(
            sampleReadingScenarioComparison(
                bodyBlocks: [(pageIndex: 0, text: "会議の記録は長いほど読まれない。")],
                briefPageIndices: [],
                nonBodyLineGroups: [group],
                capturedPageTexts: ["会議の記録は長いほど読まれない。", "会議の記録は長いほど読まれない。\n通知は消音されています。\nオ"],
                excludedScreens: []
            ).mismatches
                == [.nonBodyLineRemained(groupName: "おやすみモードの通知", line: "通知は消音されています。", capturedPageNumbers: [2], isExcludedByDoquizStateInApp: false)]
        )
        // 似ているが残っていない行 (2 字の並びの重なりが下限より少ない) は合わない所にしない
        #expect(
            sampleReadingScenarioComparison(
                bodyBlocks: [],
                briefPageIndices: [],
                nonBodyLineGroups: [group],
                capturedPageTexts: ["通知は届いています。"],
                excludedScreens: []
            ).mismatches.isEmpty
        )
    }

    /// 一覧の文に、合わない所の種類・場所・理由と、1 秒未満しか開かなかったページが出る。
    @Test func 一覧の文に合わない所と速くめくったページが出る() {
        #expect(
            sampleReadingScenarioReport(
                look: .paged,
                comparison: SampleReadingScenarioComparison(
                    mismatches: [
                        .bodyBlockMissing(block: "本文の行", pageIndex: 2, excludedReason: .notBodyText),
                        .nonBodyLineRemained(groupName: "ホーム画面", line: "時計", capturedPageNumbers: [1, 3], isExcludedByDoquizStateInApp: false),
                    ],
                    briefBodyBlocks: [SampleReadingBriefBodyBlock(block: "速い行", pageIndex: 1, remained: true)],
                    comparedBodyBlockCount: 10
                )
            ) == """
                横にめくる (セピア) の録画: 合わない所 2 件 (比べた本文のブロック 10 個)
                - 本文が残らなかった: 3 ページ目の「本文の行」 (除いた画面にあった。理由: notBodyText)
                - 本文でない表示が残った: ホーム画面 の「時計」 (取り込んだページ 1, 3)
                1 秒未満しか開かなかったページ (合わない所に数えない):
                - 2 ページ目の「速い行」: 残った
                """
        )
    }
}
