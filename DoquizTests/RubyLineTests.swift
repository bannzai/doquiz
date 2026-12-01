import CoreGraphics
import Testing

@testable import Doquiz

/// `recognizedLinesWithoutRubyLines` が、後ろの本文の行 (後ろで最も近い仮名だけでない行) より細く、その行に接してその行の範囲に収まる仮名だけの行 (ルビ) だけを除くことを確かめる。
struct RubyLineTests {
    /// 横書きの本文の行 (太さ 40 画素) の間に、太さ 20 画素の仮名だけの行がある、見本の本の横書きの録画で観測した並び
    /// (2026-12-01 の品質チェックの OCR の本文。枠の大きさは、ルビの文字が本文の文字の半分の大きさで組まれることから決めた値。
    /// ルビの行と後ろの本文の行の隙間 4 画素は、見本の録画で測った隙間 (太さ 33〜39 画素に対して -16〜12 画素) を太さ 20 画素に縮めた値)。
    private let horizontalRecognizedLines = [
        RecognizedLine(transcript: "霧の濃い日は、灯りだけでは船に届", boundingBox: CGRect(x: 60, y: 900, width: 1000, height: 40)),
        RecognizedLine(transcript: "むてき", boundingBox: CGRect(x: 700, y: 864, width: 60, height: 20)),
        RecognizedLine(transcript: "かない。三枝は霧笛を三十秒おきに鳴", boundingBox: CGRect(x: 60, y: 820, width: 1000, height: 40)),
        RecognizedLine(transcript: "た。", boundingBox: CGRect(x: 60, y: 740, width: 80, height: 40)),
    ]

    /// 横書きで本文の行より細い仮名だけの行は除かれ、ほかの行は元の順で残る (観測した並びで再現)。
    @Test func 横書きの細い仮名だけの行は除かれる() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: horizontalRecognizedLines).map(\.transcript)
                == ["霧の濃い日は、灯りだけでは船に届", "かない。三枝は霧笛を三十秒おきに鳴", "た。"]
        )
    }

    /// 縦書きの行 (幅が太さ) でも、本文の行より細い仮名だけの行は除かれる。
    @Test func 縦書きの細い仮名だけの行は除かれる() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "霧の濃い日は、灯りだけでは船に届", boundingBox: CGRect(x: 1000, y: 100, width: 40, height: 1000)),
                RecognizedLine(transcript: "ムテキ", boundingBox: CGRect(x: 944, y: 700, width: 20, height: 60)),
                RecognizedLine(transcript: "かない。三枝は霧笛を三十秒おきに鳴", boundingBox: CGRect(x: 900, y: 100, width: 40, height: 1000)),
            ]).map(\.transcript)
                == ["霧の濃い日は、灯りだけでは船に届", "かない。三枝は霧笛を三十秒おきに鳴"]
        )
    }

    /// 本文の行と同じ太さの仮名だけの行 (ひらがなだけの本文の行) は除かない。
    @Test func 本文と同じ太さの仮名だけの行は残る() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "霧の濃い日は", boundingBox: CGRect(x: 60, y: 900, width: 240, height: 40)),
                RecognizedLine(transcript: "かならず", boundingBox: CGRect(x: 60, y: 840, width: 160, height: 40)),
                RecognizedLine(transcript: "灯台に行く。", boundingBox: CGRect(x: 60, y: 780, width: 240, height: 40)),
            ]).map(\.transcript) == ["霧の濃い日は", "かならず", "灯台に行く。"])
    }

    /// 細い行でも、漢字・句読点を含む行は除かない (境界)。
    @Test(arguments: ["霧笛", "むてき。"])
    func 仮名だけでない細い行は残る(transcript: String) {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "霧の濃い日は、灯りだけでは船に届", boundingBox: CGRect(x: 60, y: 900, width: 1000, height: 40)),
                RecognizedLine(transcript: transcript, boundingBox: CGRect(x: 700, y: 864, width: 60, height: 20)),
                RecognizedLine(transcript: "かない。三枝は霧笛を三十秒おきに鳴", boundingBox: CGRect(x: 60, y: 820, width: 1000, height: 40)),
            ]).map(\.transcript).contains(transcript))
    }

    /// 太さがちょうど上限 (後ろの本文の行の `rubyLineThicknessRatio` 倍) の仮名だけの行は除かず、それより細い行は除く (境界)。
    @Test(arguments: [(CGFloat(28), true), (CGFloat(27.9), false)])
    func 上限の太さの仮名だけの行は残る(thickness: CGFloat, isKept: Bool) {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "霧の濃い日は、灯りだけでは船に届", boundingBox: CGRect(x: 60, y: 900, width: 1000, height: 40)),
                RecognizedLine(transcript: "むてき", boundingBox: CGRect(x: 700, y: 864, width: 60, height: thickness)),
                RecognizedLine(transcript: "かない。三枝は霧笛を三十秒おきに鳴", boundingBox: CGRect(x: 60, y: 820, width: 1000, height: 40)),
            ]).map(\.transcript).contains("むてき") == isKept)
    }

    /// 行が無い時と 1 行だけの時は、そのまま返す (境界)。
    @Test func 行が無い時と1行だけの時はそのまま返す() {
        #expect(recognizedLinesWithoutRubyLines(recognizedLines: []).isEmpty)
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [RecognizedLine(transcript: "むてき", boundingBox: CGRect(x: 0, y: 0, width: 60, height: 20))])
                .map(\.transcript) == ["むてき"]
        )
    }

    /// 見出しのような太い行が本文の行より多いページでも、本文と同じ太さの仮名だけの行は除かない (観点レビューの指摘の再現)。
    @Test func 見出しの太い行が多いページの仮名だけの本文の行は残る() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "第一章", boundingBox: CGRect(x: 60, y: 900, width: 240, height: 80)),
                RecognizedLine(transcript: "霧の岬", boundingBox: CGRect(x: 60, y: 800, width: 240, height: 80)),
                RecognizedLine(transcript: "灯台に行く。", boundingBox: CGRect(x: 60, y: 700, width: 240, height: 40)),
                RecognizedLine(transcript: "ありがとう", boundingBox: CGRect(x: 60, y: 640, width: 200, height: 40)),
            ]).map(\.transcript) == ["第一章", "霧の岬", "灯台に行く。", "ありがとう"]
        )
    }

    /// 仮名だけでない行が無いページ (比べる本文の行が無い) では、細い仮名だけの行も除かない (境界)。
    @Test func 仮名だけでない行が無い時は何も除かない() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "ありがとう", boundingBox: CGRect(x: 60, y: 900, width: 200, height: 40)),
                RecognizedLine(transcript: "むてき", boundingBox: CGRect(x: 60, y: 870, width: 60, height: 20)),
            ]).map(\.transcript) == ["ありがとう", "むてき"]
        )
    }

    /// 文字列が空か空白だけの細い行は、仮名だけの行と見なさず除かない (境界)。
    @Test(arguments: ["", " "])
    func 空の細い行は残る(transcript: String) {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "霧の濃い日は、灯りだけでは船に届", boundingBox: CGRect(x: 60, y: 900, width: 1000, height: 40)),
                RecognizedLine(transcript: transcript, boundingBox: CGRect(x: 700, y: 870, width: 60, height: 20)),
            ]).count == 2
        )
    }

    /// 後ろの仮名だけでない行の太さが 0 の時は、細い仮名だけの行も除かない (境界)。
    @Test func 本文の行の太さが0の時は何も除かない() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "むてき", boundingBox: CGRect(x: 700, y: 870, width: 60, height: 20)),
                RecognizedLine(transcript: "霧笛", boundingBox: CGRect(x: 60, y: 840, width: 100, height: 0)),
            ]).map(\.transcript) == ["むてき", "霧笛"]
        )
    }

    /// 章の番号のような細い行がページにあっても、後ろの本文の行より細い仮名だけの行は除かれる
    /// (品質チェックで観測した「三の」の行のあるページで、「ていねい」が残らないことの再現)。
    @Test func 細い見出しの行があるページでもルビの行は除かれる() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "三の", boundingBox: CGRect(x: 60, y: 950, width: 40, height: 16)),
                RecognizedLine(transcript: "祖父はそのたびに、音を鳴らし続けた時間と、船が港に着いた時刻を", boundingBox: CGRect(x: 60, y: 900, width: 1000, height: 40)),
                RecognizedLine(transcript: "ていねい", boundingBox: CGRect(x: 60, y: 864, width: 80, height: 20)),
                RecognizedLine(transcript: "丁寧に並べて書いていた。", boundingBox: CGRect(x: 60, y: 820, width: 400, height: 40)),
            ]).map(\.transcript) == ["三の", "祖父はそのたびに、音を鳴らし続けた時間と、船が港に着いた時刻を", "丁寧に並べて書いていた。"]
        )
    }

    /// 同じ本文の行に振った 2 つのルビの行は、仮名だけの行を飛ばした後ろの本文の行と比べて、どちらも除かれる
    /// (見本の録画で、「しおみ」「みさぎ」の 2 行が続いて「潮見町の灯台は、港の東の岬に立っ」の直前にあったことを観測した並び)。
    @Test func 続けて並んだルビの行はどちらも除かれる() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "しおみ", boundingBox: CGRect(x: 60, y: 944, width: 60, height: 20)),
                RecognizedLine(transcript: "みさき", boundingBox: CGRect(x: 700, y: 944, width: 60, height: 20)),
                RecognizedLine(transcript: "潮見町の灯台は、港の東の岬に立っ", boundingBox: CGRect(x: 60, y: 900, width: 1000, height: 40)),
                RecognizedLine(transcript: "ている。", boundingBox: CGRect(x: 60, y: 820, width: 120, height: 40)),
            ]).map(\.transcript) == ["潮見町の灯台は、港の東の岬に立っ", "ている。"]
        )
    }

    /// ページの最初の行のルビ (前に本文の行が無い) も除かれる (境界)。
    @Test func ページの最初のルビの行は除かれる() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "しおみ", boundingBox: CGRect(x: 60, y: 944, width: 60, height: 20)),
                RecognizedLine(transcript: "潮見町の灯台は、港の東の岬に立っ", boundingBox: CGRect(x: 60, y: 900, width: 1000, height: 40)),
            ]).map(\.transcript) == ["潮見町の灯台は、港の東の岬に立っ"]
        )
    }

    /// 前の本文の行より細くても、後ろの本文の行 (細い見出しの行など) より十分に細くない仮名だけの行は除かない (境界)。
    @Test func 後ろの行より十分に細くない仮名だけの行は残る() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "霧の濃い日は、灯りだけでは船に届", boundingBox: CGRect(x: 60, y: 900, width: 1000, height: 40)),
                RecognizedLine(transcript: "むてき", boundingBox: CGRect(x: 700, y: 870, width: 60, height: 20)),
                RecognizedLine(transcript: "三の", boundingBox: CGRect(x: 60, y: 840, width: 40, height: 20)),
            ]).map(\.transcript) == ["霧の濃い日は、灯りだけでは船に届", "むてき", "三の"]
        )
    }

    /// 中黒「・」と「゠」だけの細い行は、仮名だけの行と見なさず除かない (カタカナのブロックの記号の境界)。
    @Test(arguments: ["・・・・・・", "゠"])
    func 記号だけの細い行は残る(transcript: String) {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "霧の濃い日は、灯りだけでは船に届", boundingBox: CGRect(x: 60, y: 900, width: 1000, height: 40)),
                RecognizedLine(transcript: transcript, boundingBox: CGRect(x: 700, y: 864, width: 60, height: 20)),
                RecognizedLine(transcript: "かない。三枝は霧笛を三十秒おきに鳴", boundingBox: CGRect(x: 60, y: 820, width: 1000, height: 40)),
            ]).map(\.transcript).contains(transcript)
        )
    }

    /// 長音符「ー」と、カタカナのブロックの端の文字 (「ァ」「ヺ」「ヿ」) と、ひらがなのブロックの端の文字 (「ぁ」「ゟ」) だけの細い行は、ルビとして除く (境界)。
    @Test(arguments: ["ページー", "ァヺヿ", "ぁゟ"])
    func 仮名の範囲の端の文字だけの細い行は除かれる(transcript: String) {
        #expect(
            !recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "霧の濃い日は、灯りだけでは船に届", boundingBox: CGRect(x: 60, y: 900, width: 1000, height: 40)),
                RecognizedLine(transcript: transcript, boundingBox: CGRect(x: 700, y: 864, width: 60, height: 20)),
                RecognizedLine(transcript: "かない。三枝は霧笛を三十秒おきに鳴", boundingBox: CGRect(x: 60, y: 820, width: 1000, height: 40)),
            ]).map(\.transcript).contains(transcript)
        )
    }

    /// 見出しの直後で後ろに本文の行が無い仮名だけの本文の行は、見出しより細くても除かない (観点レビューの指摘の再現)。
    @Test func 見出しの後で後ろに本文の行が無い仮名だけの行は残る() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "霧の岬", boundingBox: CGRect(x: 60, y: 900, width: 240, height: 80)),
                RecognizedLine(transcript: "ありがとう", boundingBox: CGRect(x: 60, y: 800, width: 200, height: 40)),
            ]).map(\.transcript) == ["霧の岬", "ありがとう"]
        )
    }

    /// ページの最後の細い仮名だけの行 (後ろに本文の行が無い) は、前の本文の行より細くても除かない (境界)。
    @Test func ページの最後の細い仮名だけの行は残る() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "霧の濃い日は、灯りだけでは船に届", boundingBox: CGRect(x: 60, y: 900, width: 1000, height: 40)),
                RecognizedLine(transcript: "むてき", boundingBox: CGRect(x: 700, y: 870, width: 60, height: 20)),
            ]).map(\.transcript) == ["霧の濃い日は、灯りだけでは船に届", "むてき"]
        )
    }

    /// 横書きの、本文と同じ大きさの 1 文字の仮名だけの行 (枠の幅が本文の行の高さより狭い) は、高さで比べて除かない (代わりのレビューの指摘の再現)。
    @Test func 本文と同じ大きさの1文字の仮名だけの行は残る() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "霧の濃い日は、灯りだけでは船に届", boundingBox: CGRect(x: 60, y: 900, width: 1000, height: 40)),
                RecognizedLine(transcript: "り", boundingBox: CGRect(x: 60, y: 840, width: 20, height: 40)),
                RecognizedLine(transcript: "かない。三枝は霧笛を三十秒おきに鳴", boundingBox: CGRect(x: 60, y: 780, width: 1000, height: 40)),
            ]).map(\.transcript) == ["霧の濃い日は、灯りだけでは船に届", "り", "かない。三枝は霧笛を三十秒おきに鳴"]
        )
    }

    /// 縦書きの、本文と同じ大きさの 1 文字の仮名だけの行 (枠の高さが本文の行の幅より低い) は、幅で比べて除かない。
    @Test func 縦書きの本文と同じ大きさの1文字の仮名だけの行は残る() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "霧の濃い日は、灯りだけでは船に届", boundingBox: CGRect(x: 1000, y: 100, width: 40, height: 1000)),
                RecognizedLine(transcript: "り", boundingBox: CGRect(x: 940, y: 100, width: 40, height: 20)),
                RecognizedLine(transcript: "かない。三枝は霧笛を三十秒おきに鳴", boundingBox: CGRect(x: 880, y: 100, width: 40, height: 1000)),
            ]).map(\.transcript) == ["霧の濃い日は、灯りだけでは船に届", "り", "かない。三枝は霧笛を三十秒おきに鳴"]
        )
    }
    /// 後ろの見出しの行より細くても、見出しと行の間 (見本の本の行間と同じ、文字の 0.8 倍) を空けて並ぶ仮名だけの本文の行は除かない
    /// (issue https://github.com/bannzai/doquiz/issues/141 の入力 1。太さの比 0.5 は本物のルビと同じで、太さだけでは見分けられない)。
    @Test func 見出しの直前の仮名だけの本文の行は残る() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "ありがとう", boundingBox: CGRect(x: 60, y: 800, width: 200, height: 40)),
                RecognizedLine(transcript: "第二章", boundingBox: CGRect(x: 60, y: 688, width: 240, height: 80)),
            ]).map(\.transcript) == ["ありがとう", "第二章"]
        )
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "霧の岬", boundingBox: CGRect(x: 60, y: 880, width: 240, height: 80)),
                RecognizedLine(transcript: "ありがとう", boundingBox: CGRect(x: 60, y: 808, width: 200, height: 40)),
                RecognizedLine(transcript: "第二章", boundingBox: CGRect(x: 60, y: 696, width: 240, height: 80)),
            ]).map(\.transcript) == ["霧の岬", "ありがとう", "第二章"]
        )
    }

    /// ルビより細い柱や章の番号の行の直後でも、後ろの本文の行に接したルビの行は除かれる (issue https://github.com/bannzai/doquiz/issues/141 の入力 2)。
    @Test func 細い柱の直後のルビの行は除かれる() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "三の", boundingBox: CGRect(x: 60, y: 950, width: 40, height: 16)),
                RecognizedLine(transcript: "ていねい", boundingBox: CGRect(x: 60, y: 862, width: 80, height: 20)),
                RecognizedLine(transcript: "丁寧に並べて書いていた。", boundingBox: CGRect(x: 60, y: 820, width: 400, height: 40)),
            ]).map(\.transcript) == ["三の", "丁寧に並べて書いていた。"]
        )
    }

    /// 途中に空白があるルビの行と、長音符「ー」を漢数字「一」と読み違えたルビの行も除かれる (issue https://github.com/bannzai/doquiz/issues/141 の入力 3。
    /// 文字認識がこう返すかは未確認)。
    @Test(arguments: ["しおみ みさき", "コ一ヒ一"])
    func 空白や読み違いを含むルビの行は除かれる(transcript: String) {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: transcript, boundingBox: CGRect(x: 60, y: 862, width: 300, height: 20)),
                RecognizedLine(transcript: "潮見町の灯台は、港の東の岬に立つ珈琲の店", boundingBox: CGRect(x: 60, y: 820, width: 1000, height: 40)),
            ]).map(\.transcript) == ["潮見町の灯台は、港の東の岬に立つ珈琲の店"]
        )
    }

    /// 仮名を含まない「一」だけの細い行 (章の番号など) は、ルビの読み違いと見なさず除かない (入力 3 の「一」の境界)。
    @Test func 一だけの細い行は残る() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "一", boundingBox: CGRect(x: 60, y: 862, width: 20, height: 20)),
                RecognizedLine(transcript: "潮見町の灯台は、港の東の岬に立っ", boundingBox: CGRect(x: 60, y: 820, width: 1000, height: 40)),
            ]).map(\.transcript) == ["一", "潮見町の灯台は、港の東の岬に立っ"]
        )
    }

    /// 縦書きのページで、ルビを振った本文の行が 1 文字 (「霧」。幅と高さが同じ) でも、幅で比べてルビの行が除かれる
    /// (issue https://github.com/bannzai/doquiz/issues/141 の入力 4)。
    @Test func 縦書きの1文字の本文の行に振ったルビの行は除かれる() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "霧の濃い日は、灯りだけでは船に届", boundingBox: CGRect(x: 1000, y: 100, width: 40, height: 1000)),
                RecognizedLine(transcript: "むてき", boundingBox: CGRect(x: 942, y: 1040, width: 20, height: 60)),
                RecognizedLine(transcript: "霧", boundingBox: CGRect(x: 900, y: 1060, width: 40, height: 40)),
            ]).map(\.transcript) == ["霧の濃い日は、灯りだけでは船に届", "霧"]
        )
    }

    /// ルビの行と後ろの本文の行の隙間が、ルビの行の太さの `rubyLineGapRatio` 倍ちょうどなら除き、それより広ければ除かない (境界)。
    @Test(arguments: [(CGFloat(870), false), (CGFloat(870.1), true)])
    func 本文の行から離れた仮名だけの行は残る(rubyLineMinY: CGFloat, isKept: Bool) {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "むてき", boundingBox: CGRect(x: 700, y: rubyLineMinY, width: 60, height: 20)),
                RecognizedLine(transcript: "かない。三枝は霧笛を三十秒おきに鳴", boundingBox: CGRect(x: 60, y: 820, width: 1000, height: 40)),
            ]).map(\.transcript).contains("むてき") == isKept
        )
    }

    /// ルビの行が後ろの本文の行の範囲から、ルビの行の太さの `rubyLineOverhangRatio` 倍ちょうどはみ出すなら除き、それより多くはみ出せば除かない (境界)。
    @Test(arguments: [(CGFloat(40), false), (CGFloat(39.9), true)])
    func 本文の行の範囲からはみ出す仮名だけの行は残る(rubyLineMinX: CGFloat, isKept: Bool) {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "ありがとう", boundingBox: CGRect(x: rubyLineMinX, y: 864, width: 100, height: 20)),
                RecognizedLine(transcript: "た。", boundingBox: CGRect(x: 60, y: 820, width: 80, height: 40)),
                RecognizedLine(transcript: "霧の濃い日は、灯りだけでは船に届", boundingBox: CGRect(x: 60, y: 740, width: 1000, height: 40)),
            ]).map(\.transcript).contains("ありがとう") == isKept
        )
    }

    /// ルビの行が後ろの本文の行の右端から、ルビの行の太さの `rubyLineOverhangRatio` 倍ちょうどはみ出すなら除き、それより多くはみ出せば除かない (境界)。
    @Test(arguments: [(CGFloat(60), false), (CGFloat(60.1), true)])
    func 本文の行の右端からはみ出す仮名だけの行は残る(rubyLineMinX: CGFloat, isKept: Bool) {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "ありがとう", boundingBox: CGRect(x: rubyLineMinX, y: 864, width: 100, height: 20)),
                RecognizedLine(transcript: "た。", boundingBox: CGRect(x: 60, y: 820, width: 80, height: 40)),
                RecognizedLine(transcript: "霧の濃い日は、灯りだけでは船に届", boundingBox: CGRect(x: 60, y: 740, width: 1000, height: 40)),
            ]).map(\.transcript).contains("ありがとう") == isKept
        )
    }

    /// 縦書きのページで、ルビの行と後ろの本文の行の左右の隙間が上限ちょうどなら除き、それより広ければ除かない (境界)。
    @Test(arguments: [(CGFloat(950), false), (CGFloat(950.1), true)])
    func 縦書きの本文の行から離れた仮名だけの行は残る(rubyLineMinX: CGFloat, isKept: Bool) {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "むてき", boundingBox: CGRect(x: rubyLineMinX, y: 700, width: 20, height: 60)),
                RecognizedLine(transcript: "かない。三枝は霧笛を三十秒おきに鳴", boundingBox: CGRect(x: 900, y: 100, width: 40, height: 1000)),
            ]).map(\.transcript).contains("むてき") == isKept
        )
    }

    /// 縦書きのページで、ルビの行が後ろの本文の行の上下の範囲から上限ちょうどはみ出すなら除き、それより多くはみ出せば除かない (境界)。
    @Test(arguments: [(CGFloat(80), false), (CGFloat(79.9), true), (CGFloat(1060), false), (CGFloat(1060.1), true)])
    func 縦書きの本文の行の範囲からはみ出す仮名だけの行は残る(rubyLineMinY: CGFloat, isKept: Bool) {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "むてき", boundingBox: CGRect(x: 944, y: rubyLineMinY, width: 20, height: 60)),
                RecognizedLine(transcript: "かない。三枝は霧笛を三十秒おきに鳴", boundingBox: CGRect(x: 900, y: 100, width: 40, height: 1000)),
            ]).map(\.transcript).contains("むてき") == isKept
        )
    }

    /// カタカナの直後でない「一」(ひらがなや漢字の直後) を含む細い行は、長音符の読み違いと見なさず除かない (入力 3 の「一」の境界)。
    @Test(arguments: ["ひと一", "霧一"])
    func カタカナの直後でない一を含む細い行は残る(transcript: String) {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: transcript, boundingBox: CGRect(x: 60, y: 862, width: 60, height: 20)),
                RecognizedLine(transcript: "潮見町の灯台は、港の東の岬に立っ", boundingBox: CGRect(x: 60, y: 820, width: 1000, height: 40)),
            ]).map(\.transcript).contains(transcript)
        )
    }

    /// 縦書きのページに、縦の本文の行より長い横向きの柱があっても、ページを縦書きと見なし、本文と同じ幅の仮名だけの本文の行を除かない (観点レビューの指摘の再現)。
    @Test func 長い横の柱がある縦書きのページの仮名だけの本文の行は残る() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "霧の岬 第一章", boundingBox: CGRect(x: 100, y: 1200, width: 900, height: 20)),
                RecognizedLine(transcript: "はい", boundingBox: CGRect(x: 940, y: 100, width: 40, height: 80)),
                RecognizedLine(transcript: "と答えた。", boundingBox: CGRect(x: 880, y: 100, width: 40, height: 400)),
            ]).map(\.transcript) == ["霧の岬 第一章", "はい", "と答えた。"]
        )
    }

    /// 横書きの本文の行より、わずかに縦長の 1 文字のルビの行が多いページでも、ページを横書きと見なしてルビの行を除く (Codex のレビューの指摘の再現)。
    @Test func 一文字のルビの行が多い横書きのページのルビの行は除かれる() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "ひ", boundingBox: CGRect(x: 60, y: 944, width: 18, height: 20)),
                RecognizedLine(transcript: "き", boundingBox: CGRect(x: 200, y: 944, width: 18, height: 20)),
                RecognizedLine(transcript: "潮見町の灯台は、港の東の岬に立っ", boundingBox: CGRect(x: 60, y: 900, width: 1000, height: 40)),
            ]).map(\.transcript) == ["潮見町の灯台は、港の東の岬に立っ"]
        )
    }

    /// 縦書きのページに横向きの柱と見出しが縦の本文の行と同じ数あっても、書字の向きに長い本文の行の形で縦書きと見なし、
    /// 本文と同じ幅の仮名だけの本文の行を除かない (観点レビューの 2 回目の指摘の再現)。
    @Test func 横の柱が2行ある縦書きのページの仮名だけの本文の行は残る() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "霧の岬 第一章", boundingBox: CGRect(x: 100, y: 1200, width: 900, height: 20)),
                RecognizedLine(transcript: "第一章 霧笛", boundingBox: CGRect(x: 100, y: 0, width: 300, height: 20)),
                RecognizedLine(transcript: "はい", boundingBox: CGRect(x: 940, y: 100, width: 40, height: 80)),
                RecognizedLine(transcript: "と答えた。", boundingBox: CGRect(x: 880, y: 100, width: 40, height: 400)),
            ]).map(\.transcript) == ["霧の岬 第一章", "第一章 霧笛", "はい", "と答えた。"]
        )
    }

    /// 本文の行の形で向きが決まらず (1 文字の本文の行)、横に長い行と縦に長い行が同じ数の時は、枠の長い辺が最も長い行の形で向きを決める (境界)。
    /// 最も長い行が縦に長ければ縦書きと見なして、縦のルビの行を除き、横に長ければ横書きと見なして、本文の行より太い縦の行を除かない。
    @Test(arguments: [(CGFloat(50), false), (CGFloat(300), true)])
    func 向きの数が同じ時は最も長い行の形で決める(headingWidth: CGFloat, isKept: Bool) {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "第一章", boundingBox: CGRect(x: 100, y: 1200, width: headingWidth, height: 20)),
                RecognizedLine(transcript: "むてき", boundingBox: CGRect(x: 942, y: 1040, width: 20, height: 60)),
                RecognizedLine(transcript: "霧", boundingBox: CGRect(x: 900, y: 1060, width: 40, height: 40)),
            ]).map(\.transcript).contains("むてき") == isKept
        )
    }

    /// 本文の行の枠の長い辺が短い辺の `writingDirectionAspectRatio` 倍ちょうどなら、その形で横書きと見なしてルビの行を除き、
    /// 少し下回れば縦書きのページの向きを使い、本文の行より太い横の仮名だけの行を除かない (境界)。
    @Test(arguments: [(CGFloat(80), false), (CGFloat(79.9), true)])
    func 本文の行の形で向きを決める比の境界(bodyLineWidth: CGFloat, isKept: Bool) {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "霧の濃い日は、灯りだけでは船に届", boundingBox: CGRect(x: 1000, y: 100, width: 40, height: 1000)),
                RecognizedLine(transcript: "かない。三枝は霧笛を三十秒おきに鳴", boundingBox: CGRect(x: 940, y: 100, width: 40, height: 1000)),
                RecognizedLine(transcript: "ありがとう", boundingBox: CGRect(x: 60, y: 864, width: 60, height: 20)),
                RecognizedLine(transcript: "た。", boundingBox: CGRect(x: 60, y: 820, width: bodyLineWidth, height: 40)),
            ]).map(\.transcript).contains("ありがとう") == isKept
        )
    }

    /// ページの向きを決める時に、枠の長い辺が短い辺の `writingDirectionAspectRatio` 倍ちょうどの行は数え、少し下回る行は数えない (境界)。
    /// 横の見出し 2 行を数えると横書きになって縦のルビの行を除かず、数えなければ縦書きになって除く。
    @Test(arguments: [(CGFloat(40), true), (CGFloat(39.9), false)])
    func ページの向きに数える行の比の境界(headingWidth: CGFloat, isKept: Bool) {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "第一章", boundingBox: CGRect(x: 100, y: 1200, width: headingWidth, height: 20)),
                RecognizedLine(transcript: "霧笛", boundingBox: CGRect(x: 200, y: 1200, width: headingWidth, height: 20)),
                RecognizedLine(transcript: "むてき", boundingBox: CGRect(x: 942, y: 1040, width: 20, height: 60)),
                RecognizedLine(transcript: "霧", boundingBox: CGRect(x: 900, y: 1060, width: 40, height: 40)),
            ]).map(\.transcript).contains("むてき") == isKept
        )
    }
}
