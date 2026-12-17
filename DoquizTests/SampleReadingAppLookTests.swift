import CoreGraphics
import CoreText
import Foundation
import SwiftUI
import Testing
import notify

@testable import Doquiz

/// 読書アプリを模倣した見た目の見本 (見た目・見本の本・台本・録画と正解の比べ方) を確かめる。録画を使わないテスト。
@MainActor struct SampleReadingAppLookTests {
    /// めくる形の見た目と見本の本の全部の組。
    nonisolated static let pagedLookAndBooks: [(SampleReadingAppLook, SampleReadingBook)] = sampleReadingAppLooks.filter { $0.layout != .scrolling }
        .flatMap { look in sampleReadingAppBooks.map { (look, $0) } }

    /// めくる形の見た目 (横にめくる・縦書き) で、見本の本のどのページも iPhone 17 の画面の本文の枠に全部収まることを、見た目と本の全部の組で確かめる。
    ///
    /// 収まらない文は画面に出ないまま正解に入り、本文が残らなかった所として数えられるため。
    /// 枠の大きさは、既存の見本の本の検査 (`SampleReadingBookTests`) と同じく、iPhone 17 の画面 (402 × 874pt) から安全な領域の外 (上 62pt・下 34pt) と `sampleReadingTextInsets` を引いた大きさ。
    @Test(arguments: pagedLookAndBooks)
    func 見本の本のどのページも画面の枠に収まる(look: SampleReadingAppLook, book: SampleReadingBook) {
        let frameSize = CGSize(
            width: 402 - sampleReadingTextInsets.leading - sampleReadingTextInsets.trailing,
            height: 874 - 62 - 34 - sampleReadingTextInsets.top - sampleReadingTextInsets.bottom
        )
        for pageMarkup in book.bodyPageMarkups {
            let attributedPage = sampleReadingAppAttributedPage(pageMarkup: pageMarkup, look: look)
            #expect(
                CTFrameGetVisibleStringRange(sampleReadingFrame(attributedPage: attributedPage, writingDirection: look.layout.writingDirection, size: frameSize))
                    .length == attributedPage.length,
                "\(look.id) で枠に収まらないページ: \(pageMarkup)"
            )
        }
    }

    /// 枠に収まる検査が、収まらないページを見つけられることを確かめる (上の検査が何でも通る検査でないことの確認)。
    /// 最も長いページを 2 回つないだページは、最も大きい字の見た目で枠に収まらない。
    @Test func 長すぎるページは枠に収まらないと判定される() throws {
        let pageMarkup = try #require(sampleReadingBusinessPageMarkups.max { $0.count < $1.count })
        let attributedPage = sampleReadingAppAttributedPage(
            pageMarkup: pageMarkup + "\n" + pageMarkup,
            look: try #require(sampleReadingAppLooks.filter { $0.layout == .paged }.max { $0.fontSize < $1.fontSize })
        )
        #expect(
            CTFrameGetVisibleStringRange(
                sampleReadingFrame(attributedPage: attributedPage, writingDirection: .horizontal, size: CGSize(width: 346, height: 666))
            ).length < attributedPage.length
        )
    }

    /// 見た目の一覧は、どの並べ方にも背景が 4 つ以上・字の形が 2 つとも・14〜15pt の小さい字と 19pt 以上の大きい字が入り、どの背景も使う。
    @Test(arguments: SampleReadingAppLayout.allCases)
    func 見た目の一覧は並べ方ごとに背景と字の形と大きさがばらける(layout: SampleReadingAppLayout) {
        let looks = sampleReadingAppLooks.filter { $0.layout == layout }
        #expect(Set(looks.map(\.theme)).count >= 4)
        #expect(Set(looks.map(\.typeface)) == Set(SampleReadingAppTypeface.allCases))
        #expect(looks.contains { $0.fontSize <= 15 })
        #expect(looks.contains { $0.fontSize >= 19 })
        #expect(Set(sampleReadingAppLooks.map(\.theme)) == Set(SampleReadingAppTheme.allCases))
    }

    /// 見た目を見分ける名前は重ならず、英数字とハイフンだけ (録画のファイルの名前と accessibility identifier に使うため)。
    @Test func 見た目の名前は重ならずファイルの名前に使える() {
        #expect(Set(sampleReadingAppLooks.map(\.id)).count == sampleReadingAppLooks.count)
        #expect(sampleReadingAppLooks.allSatisfy { $0.id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") } })
        #expect(sampleReadingAppLooks[0].id == "paged-sepia-mincho-18")
    }

    /// 字の形ごとの細い字と太い字が iOS に入っていて、名前のとおりの字が使われる (入っていない名前は別の字に置き換わり、太字を試せなくなるため)。
    @Test(arguments: SampleReadingAppTypeface.allCases)
    func 字の形の細い字と太い字が端末に入っている(typeface: SampleReadingAppTypeface) {
        for fontName in [typeface.fontNames.regular, typeface.fontNames.bold] {
            #expect(CTFontCopyPostScriptName(CTFontCreateWithName(fontName as CFString, 18, nil)) as String == fontName)
        }
    }

    /// 見出し・太字は太い字、本文・脚注は細い字で描く。
    @Test func 見出しと太字は太い字で描く() {
        #expect(sampleReadingAppFontName(typeface: .mincho, lineKind: .chapterHeading, segmentIndex: 0) == "HiraMinProN-W6")
        #expect(sampleReadingAppFontName(typeface: .gothic, lineKind: .sectionHeading, segmentIndex: 0) == "HiraginoSans-W6")
        #expect(sampleReadingAppFontName(typeface: .mincho, lineKind: .body, segmentIndex: 1) == "HiraMinProN-W6")
        #expect(sampleReadingAppFontName(typeface: .mincho, lineKind: .body, segmentIndex: 0) == "HiraMinProN-W3")
        #expect(sampleReadingAppFontName(typeface: .gothic, lineKind: .footnote, segmentIndex: 2) == "HiraginoSans-W3")
    }

    /// 読書アプリのメニューは、上のバーに戻る先・読んでいる本の名前・文字の設定・検索を、下のバーに位置・残りの時間・ボタンをこの順に出す。
    @Test(arguments: sampleReadingAppBooks)
    func 読書アプリのメニューは上のバーの真ん中に読んでいる本の名前を出す(book: SampleReadingBook) {
        let lines = sampleReadingReadingAppMenuLines(book: book)
        #expect(lines.top == ["ライブラリ", book.title, "Aa", "検索"])
        #expect(lines.bottom == ["位置 No. 412", "本の残り 1 時間 12 分", "目次", "ブックマーク", "表示"])
    }

    /// めくる形の本文 (CoreText) とスクロールの形の本文 (SwiftUI) は、どちらも見出しと「**」で囲んだ区間を太い字・ほかを細い字にし、
    /// 行の種類の倍率 (章の見出しは 1.3 倍・脚注は 0.8 倍) を掛けた大きさで描く。
    @Test func めくる形とスクロールの形は同じ字と大きさで描く() throws {
        let look = try #require(sampleReadingAppLooks.first { $0.typeface == .mincho })
        let expected: [(text: String, fontName: String, fontSize: CGFloat)] = [
            (text: "見出し", fontName: "HiraMinProN-W6", fontSize: look.fontSize * 1.3),
            (text: "　", fontName: "HiraMinProN-W3", fontSize: look.fontSize),
            (text: "太字", fontName: "HiraMinProN-W6", fontSize: look.fontSize),
            (text: "の文", fontName: "HiraMinProN-W3", fontSize: look.fontSize),
            (text: "※1　脚注", fontName: "HiraMinProN-W3", fontSize: look.fontSize * 0.8),
        ]
        let attributedPage = sampleReadingAppAttributedPage(pageMarkup: "# 見出し\n　**太字**の文\n※1　脚注", look: look)
        var attributedPageFonts: [(text: String, fontName: String, fontSize: CGFloat)] = []
        attributedPage.enumerateAttribute(
            NSAttributedString.Key(kCTFontAttributeName as String), in: NSRange(location: 0, length: attributedPage.length)
        ) { value, range, _ in
            // 行の間の改行は字を付けずにつなぐため、字の無い範囲は数えない
            guard let value else { return }
            let font = value as! CTFont
            attributedPageFonts.append(
                (text: attributedPage.attributedSubstring(from: range).string, fontName: CTFontCopyPostScriptName(font) as String, fontSize: CTFontGetSize(font))
            )
        }
        #expect(attributedPageFonts.map(\.text) == expected.map(\.text))
        #expect(attributedPageFonts.map(\.fontName) == expected.map(\.fontName))
        #expect(attributedPageFonts.map(\.fontSize) == expected.map(\.fontSize))

        let displayRuns = ["# 見出し", "　**太字**の文", "※1　脚注"].map { sampleReadingAppDisplayLine(markupLine: $0, look: look) }.flatMap { displayLine in displayLine.runs.map { (text: String(displayLine[$0.range].characters), font: $0.font) } }
        #expect(displayRuns.map(\.text) == expected.map(\.text))
        #expect(displayRuns.map(\.font) == expected.map { Optional(Font.custom($0.fontName, fixedSize: $0.fontSize)) })
    }

    /// 記法の 1 行の種類: 「# 」は章の見出し、「## 」は小見出し、「※」で始まる行は脚注、ほかは本文。記号だけで始まる行・空の行は本文。
    @Test func 記法の行の種類を見分ける() {
        #expect(sampleReadingBookLine(markupLine: "# 第1章").kind == .chapterHeading)
        #expect(sampleReadingBookLine(markupLine: "# 第1章").text == "第1章")
        #expect(sampleReadingBookLine(markupLine: "## 1.1　節").kind == .sectionHeading)
        #expect(sampleReadingBookLine(markupLine: "## 1.1　節").text == "1.1　節")
        #expect(sampleReadingBookLine(markupLine: "※1　脚注").kind == .footnote)
        #expect(sampleReadingBookLine(markupLine: "#タグ").kind == .body)
        #expect(sampleReadingBookLine(markupLine: "").kind == .body)
        #expect(sampleReadingBookLine(markupLine: "　本文の※印").kind == .body)
    }

    /// 見出し・太字の記法は正解の本文から除き、脚注と字下げはそのまま残す。
    @Test func 見出しと太字の記法は正解の本文に残らない() {
        #expect(
            sampleReadingCorrectPageText(pageMarkup: "# 第1章　始め\n　**太字**の文。\n## 小見出し\n※1　脚注")
                == "第1章　始め\n　太字の文。\n小見出し\n※1　脚注"
        )
        #expect(sampleReadingCorrectPageText(pageMarkup: "") == "")
    }

    /// 見本の本は、どれも issue #166 の挙げたビジネス書の形 (見出し・小見出し・箇条書きか手順・図か表の説明・脚注・太字) を含み、技術書は英字と数字の行を含む。
    @Test(arguments: sampleReadingAppBooks)
    func 見本の本はビジネス書の形を含む(book: SampleReadingBook) {
        let markup = book.bodyPageMarkups.joined(separator: "\n")
        #expect(markup.hasPrefix("# "))
        #expect(markup.contains("\n## "))
        #expect(markup.contains("\n1.　"))
        #expect(markup.contains("表"))
        #expect(markup.contains("\n※"))
        #expect(markup.contains("**"))
        #expect(book.bodyPageMarkups.count >= 5)
    }

    /// 技術書は英字・数字・記号の多い行を含む (縦書きで英字が横に倒れ、数字が縦中横で立って並ぶ所を試すため)。
    @Test func 技術書は英字と数字の行を含む() {
        #expect(sampleReadingTechnicalPageMarkups.joined().contains("X-RateLimit-Remaining: 12"))
        #expect(sampleReadingTechnicalPageMarkups.joined().contains("HTTP 429"))
    }

    /// 縦書きの見た目では、4 桁までの続いた半角の数字だけを縦中横にして立てる。5 桁以上の数字・英字・全角の数字・漢数字は立てず、横書きの見た目ではどれも立てない。
    @Test func 縦書きでは四桁までの数字だけを縦中横にする() throws {
        /// `pageMarkup` を `layout` の並べ方で描く文字列の、縦中横にする範囲の文字と桁の数を返す。
        func horizontalInVerticalTexts(pageMarkup: String, layout: SampleReadingAppLayout) throws -> [String] {
            let ranges = sampleReadingAppHorizontalInVerticalRanges(
                attributedPage: sampleReadingAppAttributedPage(pageMarkup: pageMarkup, look: try #require(sampleReadingAppLooks.first { $0.layout == layout }))
            )
            #expect(ranges.allSatisfy { $0.digitCount == $0.text.count })
            return ranges.map(\.text)
        }
        #expect(try horizontalInVerticalTexts(pageMarkup: "## 決まり2　時間\n※1　**HTTP 429**は1分に1000回", layout: .verticalPaged) == ["2", "1", "429", "1", "1000"])
        #expect(try horizontalInVerticalTexts(pageMarkup: "12345回 API ２回 三回", layout: .verticalPaged).isEmpty)
        #expect(try horizontalInVerticalTexts(pageMarkup: "## 決まり2　時間", layout: .paged).isEmpty)
        // 文字列は変えない (正解の本文と同じ字を描く)
        #expect(
            sampleReadingAppAttributedPage(pageMarkup: "決まり2", look: try #require(sampleReadingAppLooks.first { $0.layout == .verticalPaged })).string == "決まり2"
        )
    }

    /// 見本の本の名前と本の id は重ならない (録画のファイルの名前と本の一覧に使うため)。
    @Test func 見本の本の名前は重ならない() {
        #expect(Set(sampleReadingAppBooks.map(\.id)).count == sampleReadingAppBooks.count)
        #expect(Set(sampleReadingAppBooks.map(\.title)).count == sampleReadingAppBooks.count)
        #expect(sampleReadingLibraryProgressTexts.count == sampleReadingAppBooks.count)
    }

    /// 本文のブロックは、記法を除いた正解の本文の空でない行で、ページの位置を持つ。
    @Test func 本文のブロックは正解の本文の行() throws {
        let blocks = sampleReadingAppBodyBlocks(book: sampleReadingBusinessBook)
        #expect(try #require(blocks.first).text == "第2章　会議を短くする三つの決まり")
        #expect(try #require(blocks.first).pageIndex == 0)
        #expect(try #require(blocks.last).pageIndex == sampleReadingBusinessPageMarkups.count - 1)
        #expect(blocks.contains { $0.text.contains("三つの決まり") && !$0.text.contains("**") })
        #expect(blocks.allSatisfy { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty })
    }

    /// 並べ方・読み方・本の全部の組。
    nonisolated static let layoutBehaviorBooks: [(SampleReadingAppLayout, SampleReadingScenarioBehavior, SampleReadingBook)] = SampleReadingAppLayout.allCases
        .flatMap { layout in SampleReadingScenarioBehavior.allCases.flatMap { behavior in sampleReadingAppBooks.map { (layout, behavior, $0) } } }

    /// どの並べ方・読み方・本の組の台本も、最初と最後の歩が 4 秒以上で、開いたページは本のページの範囲にあり、本文の全部のページを開き、
    /// めくりかけの歩は隣り合うページの間で、どの歩も 0 秒より長い。
    @Test(arguments: layoutBehaviorBooks)
    func 台本は本文の全部を開き最初と最後の歩が長い(layout: SampleReadingAppLayout, behavior: SampleReadingScenarioBehavior, book: SampleReadingBook) throws {
        let steps = sampleReadingScenarioSteps(layout: layout, pageCount: book.bodyPageMarkups.count, behavior: behavior)
        #expect(try #require(steps.first).seconds >= 4)
        #expect(try #require(steps.last).seconds >= 4)
        #expect(steps.allSatisfy { $0.seconds > 0 })
        #expect(sampleReadingScenarioOpenedPageIndices(steps: steps, pageCount: book.bodyPageMarkups.count) == Set(book.bodyPageMarkups.indices))
        for step in steps {
            switch step.scene {
            case .page(let index):
                #expect(book.bodyPageMarkups.indices.contains(index))
                #expect(layout != .scrolling)
            case .pageTurn(let from, let to, let progress):
                #expect(to == from + 1)
                #expect(book.bodyPageMarkups.indices.contains(to))
                #expect(progress > 0 && progress < 1)
            case .scroll, .scrollEnd:
                #expect(layout == .scrolling)
            case .doquizBook, .screenRecordingPrompt, .homeScreen, .library, .doquizReturn:
                break
            }
        }
    }

    /// 読書の前後を通す読み方の台本は、doquiz の本の画面・画面収録の案内・ホーム画面・本の一覧で始まり、doquiz に戻った画面で終わる。
    @Test(arguments: SampleReadingAppLayout.allCases)
    func 読書の前後を通す台本はdoquizで始まりdoquizに戻る(layout: SampleReadingAppLayout) {
        let scenes = sampleReadingScenarioSteps(layout: layout, pageCount: 7, behavior: .journey).map(\.scene)
        #expect(Array(scenes.prefix(4)) == [.doquizBook, .screenRecordingPrompt, .homeScreen, .library])
        #expect(scenes.last == .doquizReturn)
    }

    /// 1 秒未満しか開かなかったページは、読み方ごとに決まる。速くめくる読み方は途中のページ (最初のページと、最後に戻って長く開く 2 ページ目と、最後のページを除く) で、
    /// ほかの読み方とスクロールの形は無い。
    @Test func 一秒未満しか開かなかったページは速くめくった途中のページだけ() {
        /// `layout` の並べ方で `pageCount` ページの本を `behavior` の読み方で読む台本の、1 秒未満しか開かなかったページの位置を返す。
        func briefPageIndices(layout: SampleReadingAppLayout, pageCount: Int, behavior: SampleReadingScenarioBehavior) -> Set<Int> {
            sampleReadingScenarioBriefPageIndices(steps: sampleReadingScenarioSteps(layout: layout, pageCount: pageCount, behavior: behavior))
        }
        #expect(briefPageIndices(layout: .paged, pageCount: 7, behavior: .rapidFlip) == [2, 3, 4, 5])
        #expect(briefPageIndices(layout: .verticalPaged, pageCount: 5, behavior: .rapidFlip) == [2, 3])
        for behavior in SampleReadingScenarioBehavior.allCases where behavior != .rapidFlip {
            #expect(briefPageIndices(layout: .paged, pageCount: 7, behavior: behavior).isEmpty, "\(behavior)")
        }
        for behavior in SampleReadingScenarioBehavior.allCases {
            #expect(briefPageIndices(layout: .scrolling, pageCount: 7, behavior: behavior).isEmpty, "\(behavior)")
        }
    }

    /// 約 10 分かけて長く読む読み方は、7 ページの本で 590〜610 秒で、読書の前の画面で始まり doquiz に戻った画面で終わり、重ねる表示を全部使い、
    /// 別のアプリの画面 (ホーム画面・doquiz の本の画面・本の一覧) を途中に挟み、どのページも 2 回以上開く。5 ページの本ではそれより短い。
    @Test func 長く読む読み方は七ページの本で約十分() {
        let steps = sampleReadingScenarioSteps(layout: .paged, pageCount: 7, behavior: .longRead)
        #expect((590.0...610.0).contains(steps.reduce(0) { $0 + $1.seconds }))
        #expect(Array(steps.map(\.scene).prefix(4)) == [.doquizBook, .screenRecordingPrompt, .homeScreen, .library])
        #expect(steps.last?.scene == .doquizReturn)
        #expect(Set(steps.compactMap(\.overlay)) == Set(SampleReadingScenarioOverlay.allCases))
        #expect(steps.dropFirst(4).contains { $0.scene == .homeScreen } && steps.dropFirst(4).contains { $0.scene == .library })
        for pageIndex in 0..<7 {
            #expect(steps.count { $0.scene == .page(index: pageIndex) && $0.seconds >= 30 } >= 2, "\(pageIndex)")
        }
        #expect(sampleReadingScenarioSteps(layout: .verticalPaged, pageCount: 5, behavior: .longRead).reduce(0) { $0 + $1.seconds } < 590)
    }

    /// 同じページを続けて開いた歩 (重ねる表示の切り替わり) は 1 つの続きとして足し、別のページか別の場面を挟むと数え直す。
    @Test func 同じページを続けて開いた秒数は足して数える() {
        /// `scene` に `overlay` を重ねて `seconds` 秒出す台本の歩を返す。
        func step(scene: SampleReadingScenarioScene, seconds: Double, overlay: SampleReadingScenarioOverlay? = nil) -> SampleReadingScenarioStep {
            SampleReadingScenarioStep(scene: scene, overlay: overlay, seconds: seconds)
        }
        // 0.5 + 0.6 (メニューを重ねた) で 1.1 秒続けて開いたページ 0 は、1 秒未満でない
        #expect(sampleReadingScenarioBriefPageIndices(steps: [step(scene: .page(index: 0), seconds: 0.5), step(scene: .page(index: 0), seconds: 0.6, overlay: .readingAppMenu)]).isEmpty)
        // ホーム画面を挟むと数え直すため、0.5 秒ずつの 2 回はどちらも 1 秒未満
        #expect(sampleReadingScenarioBriefPageIndices(steps: [step(scene: .page(index: 0), seconds: 0.5), step(scene: .homeScreen, seconds: 3), step(scene: .page(index: 0), seconds: 0.5)]) == [0])
        // めくりかけの歩も続きを切る
        #expect(
            sampleReadingScenarioBriefPageIndices(steps: [step(scene: .page(index: 1), seconds: 0.5), step(scene: .pageTurn(from: 1, to: 2, progress: 0.5), seconds: 2), step(scene: .page(index: 1), seconds: 0.5)])
                == [1]
        )
        // ちょうど 1 秒は 1 秒未満でない (境界)
        #expect(sampleReadingScenarioBriefPageIndices(steps: [step(scene: .page(index: 3), seconds: 1)]).isEmpty)
        #expect(sampleReadingScenarioBriefPageIndices(steps: []).isEmpty)
    }

    /// 録画する台本の一覧は、名前が重ならず、どの見た目もどの読み方も 1 回以上使い、どの並べ方にも読書の前後を通す台本と、どちらの本もある。
    @Test func 録画する台本は見た目と読み方と本をすべて使う() {
        #expect(sampleReadingScenarioRecordings.count == 26)
        #expect(Set(sampleReadingScenarioRecordings.map(\.recordingName)).count == sampleReadingScenarioRecordings.count)
        #expect(Set(sampleReadingScenarioRecordings.map(\.look)) == Set(sampleReadingAppLooks))
        #expect(Set(sampleReadingScenarioRecordings.map(\.behavior)) == Set(SampleReadingScenarioBehavior.allCases))
        for layout in SampleReadingAppLayout.allCases {
            let recordings = sampleReadingScenarioRecordings.filter { $0.look.layout == layout }
            #expect(recordings.contains { $0.behavior == .journey }, "\(layout)")
            #expect(Set(recordings.map(\.book)) == Set(sampleReadingAppBooks), "\(layout)")
            #expect(recordings.count >= 5, "\(layout)")
        }
        // 録画の workflow は合図のログの末尾の語でファイルの名前を作るため、名前に空白を含めない
        #expect(sampleReadingScenarioRecordings.allSatisfy { !$0.recordingName.contains(" ") && $0.recordingName.hasPrefix("scenario-") })
    }

    /// どの台本の、本文でない表示のどの行も、2 字以上で、読んでいる本の本文に出ない (本文に出る行は比べる対象から外れ、残っても見つけられないため)。
    @Test(arguments: sampleReadingScenarioRecordings)
    func 本文でない表示の行は本文に出ない(recording: SampleReadingScenarioRecording) {
        let bodyBigrams = sampleReadingBigrams(text: sampleReadingAppBodyBlocks(book: recording.book).map(\.text).joined(separator: "\n"))
        for group in sampleReadingScenarioNonBodyLineGroups(recording: recording) {
            for line in group.lines {
                #expect(sampleReadingBigrams(text: line).count >= 1, "\(group.name) の「\(line)」が 2 字に満たない")
                #expect(
                    sampleReadingBigramCoverage(text: line, otherBigrams: bodyBigrams) < sampleReadingBigramCoverageLowerBound,
                    "\(group.name) の「\(line)」が本文に出る"
                )
            }
        }
    }

    /// 台本に出る本文でない表示のまとまりは、台本の場面と重ねる表示から決まり、重ならない。読書の前後を通す台本は doquiz と画面収録の案内を含み、
    /// それらはアプリでは状態で除く画面として印が付く。
    @Test func 本文でない表示のまとまりは台本の場面から決まる() throws {
        let groups = sampleReadingScenarioNonBodyLineGroups(
            recording: try #require(sampleReadingScenarioRecordings.first { $0.behavior == .journey && $0.look.layout == .paged })
        )
        #expect(Set(groups).count == groups.count)
        #expect(
            groups.map(\.name)
                == ["doquiz の本の画面", "画面収録の案内", "ホーム画面", "おやすみモードの通知", "本の一覧", "読書の画面の上端の本の名前", "doquiz に戻った画面"]
        )
        #expect(groups.filter(\.isExcludedByDoquizStateInApp).map(\.name) == ["doquiz の本の画面", "画面収録の案内", "doquiz に戻った画面"])
        #expect(
            Set(
                sampleReadingScenarioNonBodyLineGroups(
                    recording: try #require(sampleReadingScenarioRecordings.first { $0.behavior == .overlays && $0.look.layout == .paged })
                )
                .map(\.name)
            )
                == ["読書の画面の上端の本の名前", "読書アプリのメニュー", "辞書の表示", "ハイライトのメニュー", "おやすみモードの通知", "メッセージの通知", "カレンダーの通知"]
        )
    }

    /// 2 字の並びの重なりの割合は、空白と改行を除いて数え、2 字に満たない文は 0 になる。
    @Test func 二字の並びの重なりは空白と改行を除いて数える() {
        #expect(sampleReadingBigramCoverage(text: "会議を 短く", otherBigrams: sampleReadingBigrams(text: "会議を\n短く")) == 1)
        #expect(sampleReadingBigramCoverage(text: "会議を短く", otherBigrams: sampleReadingBigrams(text: "会議を")) == 0.5)
        #expect(sampleReadingBigramCoverage(text: "会", otherBigrams: sampleReadingBigrams(text: "会議")) == 0)
        #expect(sampleReadingBigramCoverage(text: "", otherBigrams: sampleReadingBigrams(text: "会議")) == 0)
        #expect(sampleReadingBigramCoverage(text: "会議", otherBigrams: []) == 0)
        // 同じ並びが 2 回出ても 1 つと数える
        #expect(sampleReadingBigrams(text: "ああああ") == ["ああ"])
    }

    /// 1 つの本文のブロックだけを正解にして、取り込んだページの文 `capturedPageTexts` と除いた画面 `excludedScreens` を比べた結果を返す。
    private func comparison(block: String, capturedPageTexts: [String], excludedScreens: [ExcludedCapturedScreen] = []) -> SampleReadingScenarioComparison {
        sampleReadingScenarioComparison(
            bodyBlocks: [(pageIndex: 0, text: block)],
            openedPageIndices: [0],
            briefPageIndices: [],
            nonBodyLineGroups: [],
            capturedPageTexts: capturedPageTexts,
            excludedScreens: excludedScreens
        )
    }

    /// 本文のブロックの比べ方の境界: 全部が取り込まれた時・2 つの画面にまたがった時・1 字だけ読み違えた時は残ったとみなし、半分を落とした時は残らなかったとみなす。
    /// 残らなかったブロックが除いた画面にあった時は、その理由を付ける。
    @Test func 本文のブロックは2字の並びの重なりで残ったかを決める() {
        let block = "会議の長さを十五分単位で決め、残り五分になったら次の行動を確かめる。"
        #expect(comparison(block: block, capturedPageTexts: ["前の行\n" + block]).mismatches.isEmpty)
        #expect(comparison(block: block, capturedPageTexts: [String(block.prefix(18)), String(block.dropFirst(17))]).mismatches.isEmpty)
        #expect(comparison(block: block, capturedPageTexts: [block.replacing("残り五分", with: "残り玉分")]).mismatches.isEmpty)
        #expect(
            comparison(block: block, capturedPageTexts: [String(block.prefix(block.count / 2))]).mismatches
                == [.bodyBlockMissing(block: block, pageIndex: 0, excludedReason: nil)]
        )
        #expect(
            comparison(block: block, capturedPageTexts: [], excludedScreens: [ExcludedCapturedScreen(text: block, reason: .samePageAsPreviousPage)]).mismatches
                == [.bodyBlockMissing(block: block, pageIndex: 0, excludedReason: .samePageAsPreviousPage)]
        )
        #expect(
            comparison(block: block, capturedPageTexts: [], excludedScreens: [ExcludedCapturedScreen(text: block, reason: .notBodyText)]).mismatches
                == [.bodyBlockMissing(block: block, pageIndex: 0, excludedReason: .notBodyText)]
        )
        // 除いた画面にも無い時は理由が無い
        #expect(
            comparison(block: block, capturedPageTexts: [], excludedScreens: [ExcludedCapturedScreen(text: "別の画面", reason: .notBodyText)]).mismatches
                == [.bodyBlockMissing(block: block, pageIndex: 0, excludedReason: nil)]
        )
    }

    /// 2 字の並びの重なりがちょうど下限 (0.8) の時は残ったとみなし、下限を下回る時は残らなかったとみなす (境界)。
    @Test func 重なりがちょうど下限の時は残ったとみなす() {
        // 11 字の文の 2 字の並びは 10 個で、前の 9 字だけを取り込むと 8 個 (0.8)、前の 8 字だけだと 7 個 (0.7) が重なる
        let block = "あいうえおかきくけこさ"
        #expect(sampleReadingBigrams(text: block).count == 10)
        #expect(comparison(block: block, capturedPageTexts: [String(block.prefix(9))]).mismatches.isEmpty)
        #expect(comparison(block: block, capturedPageTexts: [String(block.prefix(8))]).mismatches.count == 1)
    }

    /// 台本が開かなかったページのブロックは比べず、1 秒未満しか開かなかったページのブロックは合わない所に数えずに残ったかだけを返す。
    @Test func 開かなかったページと一秒未満のページのブロックは合わない所に数えない() {
        let result = sampleReadingScenarioComparison(
            bodyBlocks: [
                (pageIndex: 0, text: "長く開いたページの文。"), (pageIndex: 1, text: "途中で飛ばした説明。"), (pageIndex: 2, text: "開かなかったページの文。"),
                (pageIndex: 3, text: "速くめくって残ったページの文。"),
            ],
            openedPageIndices: [0, 1, 3],
            briefPageIndices: [1, 3],
            nonBodyLineGroups: [],
            capturedPageTexts: ["速くめくって残ったページの文。"],
            excludedScreens: []
        )
        #expect(result.mismatches == [.bodyBlockMissing(block: "長く開いたページの文。", pageIndex: 0, excludedReason: nil)])
        #expect(
            result.briefBodyBlocks == [
                SampleReadingBriefBodyBlock(block: "途中で飛ばした説明。", pageIndex: 1, remained: false),
                SampleReadingBriefBodyBlock(block: "速くめくって残ったページの文。", pageIndex: 3, remained: true),
            ]
        )
        #expect(result.comparedBodyBlockCount == 1)
        #expect(result.bodyBlockRecall == 0)
    }

    /// 本文でない表示の行は、取り込んだページに残った時だけ合わない所にし、残ったページの番号を返す。
    /// 本文に出る行と 2 字に満たない行は、本文と見分けられないため比べない。似ているが残っていない行は合わない所にしない。
    @Test func 本文でない表示の行は取り込んだページに残った時だけ合わない所にする() {
        let group = SampleReadingNonBodyLineGroup(
            name: "おやすみモードの通知", lines: ["通知は消音されています。", "会議の記録", "オ"], isExcludedByDoquizStateInApp: false
        )
        /// 1 つの本文のブロックと `group` を正解にして、取り込んだページの文 `capturedPageTexts` を比べた結果を返す。
        func nonBodyComparison(capturedPageTexts: [String]) -> SampleReadingScenarioComparison {
            sampleReadingScenarioComparison(
                bodyBlocks: [(pageIndex: 0, text: "会議の記録は長いほど読まれない。")],
                openedPageIndices: [0],
                briefPageIndices: [],
                nonBodyLineGroups: [group],
                capturedPageTexts: capturedPageTexts,
                excludedScreens: []
            )
        }
        let result = nonBodyComparison(capturedPageTexts: ["会議の記録は長いほど読まれない。", "会議の記録は長いほど読まれない。\n通知は消音されています。\nオ", "通知は消音されています。"])
        #expect(
            result.mismatches
                == [
                    .nonBodyLineRemained(
                        groupName: "おやすみモードの通知", line: "通知は消音されています。", capturedPageNumbers: [2, 3], isExcludedByDoquizStateInApp: false
                    )
                ]
        )
        #expect(result.remainedNonBodyLineCount == 1)
        #expect(result.bodyBlockRecall == 1)
        #expect(nonBodyComparison(capturedPageTexts: ["会議の記録は長いほど読まれない。\n通知は届いています。"]).mismatches.isEmpty)
    }

    /// 比べたブロックが無い時の残った割合は 1 (割る数が 0 にならない)。
    @Test func 比べたブロックが無い時の残った割合は1() {
        #expect(SampleReadingScenarioComparison(mismatches: [], briefBodyBlocks: [], comparedBodyBlockCount: 0).bodyBlockRecall == 1)
    }

    /// どの台本でも、台本が開いた本文のページを全部そのまま取り込んだ時は合わない所が無く、本文の後ろの半分を落とした時は本文が残らなかった所が出て、
    /// 本文でない表示の行を全部取り込んだ時は、まとまりと行の組の数だけ残った所が出る (台本ごとの正解と比べ方が、録画の誤りを見つけられることの確認)。
    @Test(arguments: sampleReadingScenarioRecordings)
    func 台本ごとの正解は正しい取り込みを通し誤った取り込みを見つける(recording: SampleReadingScenarioRecording) {
        let pageTexts = recording.book.bodyPageMarkups.map { sampleReadingCorrectPageText(pageMarkup: $0) }
        let perfect = sampleReadingScenarioComparison(recording: recording, capturedPageTexts: pageTexts, excludedScreens: [])
        #expect(perfect.mismatches.isEmpty, "\(sampleReadingScenarioReport(title: recording.recordingName, comparison: perfect))")
        #expect(perfect.comparedBodyBlockCount > 0)
        #expect(perfect.bodyBlockRecall == 1)

        let halfDropped = sampleReadingScenarioComparison(
            recording: recording, capturedPageTexts: pageTexts.map { String($0.prefix($0.count / 2)) }, excludedScreens: []
        )
        #expect(halfDropped.bodyBlockRecall < 0.8, "\(sampleReadingScenarioReport(title: recording.recordingName, comparison: halfDropped))")

        // 残った所は、比べる行 (ほかの表示の行の一部に重なる行を除いた、まとまりと行の組) の数だけ出る
        let nonBodyLineGroups = sampleReadingScenarioNonBodyLineGroups(recording: recording)
        let withNonBody = sampleReadingScenarioComparison(
            recording: recording, capturedPageTexts: pageTexts + [nonBodyLineGroups.flatMap(\.lines).joined(separator: "\n")], excludedScreens: []
        )
        let comparedNonBodyLines = sampleReadingComparedNonBodyLines(
            groups: nonBodyLineGroups, bodyBigrams: sampleReadingBigrams(text: sampleReadingAppBodyBlocks(book: recording.book).map(\.text).joined(separator: "\n"))
        )
        #expect(!comparedNonBodyLines.isEmpty)
        #expect(withNonBody.remainedNonBodyLineCount == comparedNonBodyLines.count)
        #expect(withNonBody.bodyBlockRecall == 1)
    }

    /// 一覧の文に、合わない所の種類・場所・理由と、1 秒未満しか開かなかったページが出る。合わない所が無い時は「なし」。
    @Test func 一覧の文に合わない所と速くめくったページが出る() {
        #expect(
            sampleReadingScenarioReport(
                title: "scenario-rapidFlip-kaigi-paged-sepia-mincho-18",
                comparison: SampleReadingScenarioComparison(
                    mismatches: [
                        .bodyBlockMissing(block: "本文の行", pageIndex: 2, excludedReason: .notBodyText),
                        .bodyBlockMissing(block: "消えた行", pageIndex: 0, excludedReason: nil),
                        .nonBodyLineRemained(groupName: "ホーム画面", line: "時計", capturedPageNumbers: [1, 3], isExcludedByDoquizStateInApp: false),
                        .nonBodyLineRemained(groupName: "doquiz の本の画面", line: "読書を始める", capturedPageNumbers: [1], isExcludedByDoquizStateInApp: true),
                    ],
                    briefBodyBlocks: [
                        SampleReadingBriefBodyBlock(block: "速い行", pageIndex: 1, remained: true),
                        SampleReadingBriefBodyBlock(block: "落ちた行", pageIndex: 3, remained: false),
                    ],
                    comparedBodyBlockCount: 10
                )
            ) == """
                scenario-rapidFlip-kaigi-paged-sepia-mincho-18: 合わない所 4 件 (比べた本文のブロック 10 個)
                - 本文が残らなかった: 3 ページ目の「本文の行」 (除いた画面にあった。理由: notBodyText)
                - 本文が残らなかった: 1 ページ目の「消えた行」 (どの画面からも抽出されなかった)
                - 本文でない表示が残った: ホーム画面 の「時計」 (取り込んだページ 1, 3)
                - 本文でない表示が残った: doquiz の本の画面 の「読書を始める」 (取り込んだページ 1) ※アプリでは doquiz が前面にある間として除く画面
                1 秒未満しか開かなかったページ (合わない所に数えない):
                - 2 ページ目の「速い行」: 残った
                - 4 ページ目の「落ちた行」: 残らなかった
                """
        )
        #expect(
            sampleReadingScenarioReport(title: "t", comparison: SampleReadingScenarioComparison(mismatches: [], briefBodyBlocks: [], comparedBodyBlockCount: 3))
                == "t: 合わない所 0 件 (比べた本文のブロック 3 個)\n- なし"
        )
    }

    /// スクロールの歩を飛ばすのは、重ねる表示が無く、既に本文の終わりまで送っていて、送る量が終わり以上の時だけ。条件を 1 つずつ外すと飛ばさない。
    @Test func スクロールの歩は終わりより先で重ねる表示が無い時だけ飛ばす() {
        let plainStep = SampleReadingScenarioStep(scene: .scroll(screens: 2), overlay: nil, seconds: 1.5)
        // 画面の高さ 800・送れる量の最大 1000 で、2 画面分 (1600) は終わりより先
        #expect(sampleReadingScenarioSkipsScrollStep(step: plainStep, hasReachedScrollEnd: true, screenHeight: 800, maxScrollOffset: 1000))
        // 重ねる表示がある (run 47520495316 で全部飛んだ歩)
        #expect(
            !sampleReadingScenarioSkipsScrollStep(
                step: SampleReadingScenarioStep(scene: .scroll(screens: 2), overlay: .dictionary, seconds: 1.5),
                hasReachedScrollEnd: true, screenHeight: 800, maxScrollOffset: 1000
            )
        )
        // まだ終わりまで送っていない
        #expect(!sampleReadingScenarioSkipsScrollStep(step: plainStep, hasReachedScrollEnd: false, screenHeight: 800, maxScrollOffset: 1000))
        // 送る量が終わり未満 (1600 < 2000)
        #expect(!sampleReadingScenarioSkipsScrollStep(step: plainStep, hasReachedScrollEnd: true, screenHeight: 800, maxScrollOffset: 2000))
        // ちょうど終わり (1600 == 1600) は飛ばす (境界)
        #expect(sampleReadingScenarioSkipsScrollStep(step: plainStep, hasReachedScrollEnd: true, screenHeight: 800, maxScrollOffset: 1600))
        // スクロールでない歩と、本文の終わりの歩は飛ばさない
        #expect(
            !sampleReadingScenarioSkipsScrollStep(
                step: SampleReadingScenarioStep(scene: .page(index: 0), overlay: nil, seconds: 1), hasReachedScrollEnd: true, screenHeight: 800, maxScrollOffset: 0
            )
        )
        #expect(
            !sampleReadingScenarioSkipsScrollStep(
                step: SampleReadingScenarioStep(scene: .scrollEnd, overlay: nil, seconds: 4), hasReachedScrollEnd: true, screenHeight: 800, maxScrollOffset: 0
            )
        )
    }

    /// スクロールの形で速く払う読み方は、止まる所 3 つごとに、0.4 秒だけ 1.6 画面先へ飛ぶ歩を、止まる所の前に挟む。ほかの読み方は挟まない。
    @Test func 速く払う読み方は先へ飛ぶ歩を挟む() {
        let steps = sampleReadingScenarioSteps(layout: .scrolling, pageCount: 7, behavior: .scrollFlick)
        let flickIndices = steps.indices.filter { steps[$0].seconds == 0.4 }
        #expect(!flickIndices.isEmpty)
        for flickIndex in flickIndices {
            guard case .scroll(let flickScreens) = steps[flickIndex].scene, case .scroll(let stopScreens) = steps[flickIndex + 1].scene else {
                Issue.record("先へ飛ぶ歩の前後がスクロールの歩でない: \(flickIndex)")
                continue
            }
            #expect(abs(flickScreens - (stopScreens + 1.6)) < 0.0001)
        }
        #expect(!sampleReadingScenarioSteps(layout: .scrolling, pageCount: 7, behavior: .steadyRead).contains { $0.seconds == 0.4 })
    }

    /// 途中で別のアプリに移る読み方は、めくる形でもスクロールの形でも、読書の画面の歩の間にホーム画面 (メッセージの通知つき)・doquiz・本の一覧 (カレンダーの通知つき) を挟む。
    @Test(arguments: [SampleReadingAppLayout.paged, .scrolling, .verticalPaged])
    func 別のアプリに移る読み方は読書の途中に別の画面を挟む(layout: SampleReadingAppLayout) throws {
        let steps = sampleReadingScenarioSteps(layout: layout, pageCount: 5, behavior: .appSwitch)
        let homeIndex = try #require(steps.firstIndex { $0.scene == .homeScreen })
        #expect(steps[homeIndex].overlay == .messageNotification)
        #expect(steps.contains { $0.scene == .doquizBook })
        #expect(steps.contains { $0.scene == .library && $0.overlay == .calendarNotification })
        // 別の画面の前にも後にも読書の画面の歩がある
        let isReading: (SampleReadingScenarioStep) -> Bool = {
            switch $0.scene {
            case .page, .scroll, .scrollEnd: true
            default: false
            }
        }
        #expect(steps[..<homeIndex].contains(where: isReading))
        #expect(steps[(homeIndex + 1)...].contains(where: isReading))
    }

    /// 1 秒強でめくる読み方は、最初と最後のページを 4 秒、間のページを 1.4 秒ずつ開き、どのページも 1 秒未満しか開かなかったページにならない。
    @Test func 一秒強でめくる読み方はどのページも比べる対象に入る() {
        let steps = sampleReadingScenarioSteps(layout: .paged, pageCount: 7, behavior: .moderateFlip)
        #expect(steps.map(\.seconds) == [4, 1.4, 1.4, 1.4, 1.4, 1.4, 4])
        #expect(sampleReadingScenarioBriefPageIndices(steps: steps).isEmpty)
    }

    /// 録画が始まった合図 (Darwin notification) を受け取ると true を返し、来ないまま上限が過ぎると false を返す。
    @Test func 録画が始まった合図を待つ() async {
        let signal = sampleReadingRecordingStartedSignal()
        notify_post(sampleReadingRecordingStartedNotificationName)
        #expect(await signal.wait(timeout: .seconds(10)))
        #expect(await !sampleReadingRecordingStartedSignal().wait(timeout: .milliseconds(200)))
    }

    /// 本文でない表示の行が、ほかの表示の行の一部に重なる時は比べない (どちらの表示から残ったかを見分けられないため)。
    /// 同じ行がほかの表示にもそのまま出る時と、どの表示にも重ならない行は比べる。
    @Test func ほかの表示の行に重なる行は比べない() {
        // 「設定」は通知の文の一部なので比べない。通知の文と、ほかの表示にもそのまま出る「時計」は比べる
        #expect(
            sampleReadingScenarioComparison(
                bodyBlocks: [(pageIndex: 0, text: "会議の記録は長いほど読まれない。")],
                openedPageIndices: [0],
                briefPageIndices: [],
                nonBodyLineGroups: [
                    SampleReadingNonBodyLineGroup(name: "ホーム画面", lines: ["設定", "時計"], isExcludedByDoquizStateInApp: false),
                    SampleReadingNonBodyLineGroup(
                        name: "おやすみモードの通知", lines: ["通知は消音されています。設定から変更できます。"], isExcludedByDoquizStateInApp: false
                    ),
                    SampleReadingNonBodyLineGroup(name: "本の一覧", lines: ["時計"], isExcludedByDoquizStateInApp: false),
                ],
                // 本文のブロックも残し、合わない所を本文でない表示の行だけにする
                capturedPageTexts: ["会議の記録は長いほど読まれない。\n通知は消音されています。設定から変更できます。\n時計"],
                excludedScreens: []
            ).mismatches == [
                .nonBodyLineRemained(groupName: "ホーム画面", line: "時計", capturedPageNumbers: [1], isExcludedByDoquizStateInApp: false),
                .nonBodyLineRemained(
                    groupName: "おやすみモードの通知", line: "通知は消音されています。設定から変更できます。", capturedPageNumbers: [1],
                    isExcludedByDoquizStateInApp: false
                ),
                .nonBodyLineRemained(groupName: "本の一覧", line: "時計", capturedPageNumbers: [1], isExcludedByDoquizStateInApp: false),
            ]
        )
    }
}
