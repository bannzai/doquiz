import CoreGraphics
import Testing

@testable import Doquiz

/// `recognizedLinesWithoutRubyLines` が、後ろに本文の行があり、前後の本文の行 (前後で最も近い仮名だけでない行) より細い仮名だけの行 (ルビ) だけを除くことを確かめる。
struct RubyLineTests {
    /// 横書きの本文の行 (太さ 40 画素) の間に、太さ 20 画素の仮名だけの行がある、見本の本の横書きの録画で観測した並び
    /// (2026-12-01 の品質チェックの OCR の本文。枠の大きさは、ルビの文字が本文の文字の半分の大きさで組まれることから決めた値)。
    private let horizontalRecognizedLines = [
        RecognizedLine(transcript: "霧の濃い日は、灯りだけでは船に届", boundingBox: CGRect(x: 60, y: 900, width: 1000, height: 40)),
        RecognizedLine(transcript: "むてき", boundingBox: CGRect(x: 700, y: 870, width: 60, height: 20)),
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
                RecognizedLine(transcript: "ムテキ", boundingBox: CGRect(x: 960, y: 700, width: 20, height: 60)),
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
                RecognizedLine(transcript: transcript, boundingBox: CGRect(x: 700, y: 870, width: 60, height: 20)),
                RecognizedLine(transcript: "かない。三枝は霧笛を三十秒おきに鳴", boundingBox: CGRect(x: 60, y: 820, width: 1000, height: 40)),
            ]).map(\.transcript).contains(transcript))
    }

    /// 太さがちょうど上限 (前後の本文の行の `rubyLineThicknessRatio` 倍) の仮名だけの行は除かず、それより細い行は除く (境界)。
    @Test(arguments: [(CGFloat(28), true), (CGFloat(27.9), false)])
    func 上限の太さの仮名だけの行は残る(thickness: CGFloat, isKept: Bool) {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "霧の濃い日は、灯りだけでは船に届", boundingBox: CGRect(x: 60, y: 900, width: 1000, height: 40)),
                RecognizedLine(transcript: "むてき", boundingBox: CGRect(x: 700, y: 870, width: 60, height: thickness)),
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

    /// 章の番号のような細い行がページにあっても、前後の本文の行より細い仮名だけの行は除かれる
    /// (品質チェックで観測した「三の」の行のあるページで、「ていねい」が残らないことの再現)。
    @Test func 細い見出しの行があるページでもルビの行は除かれる() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "三の", boundingBox: CGRect(x: 60, y: 950, width: 40, height: 16)),
                RecognizedLine(transcript: "祖父はそのたびに、音を鳴らし続けた時間と、船が港に着いた時刻を", boundingBox: CGRect(x: 60, y: 900, width: 1000, height: 40)),
                RecognizedLine(transcript: "ていねい", boundingBox: CGRect(x: 60, y: 870, width: 80, height: 20)),
                RecognizedLine(transcript: "丁寧に並べて書いていた。", boundingBox: CGRect(x: 60, y: 820, width: 400, height: 40)),
            ]).map(\.transcript) == ["三の", "祖父はそのたびに、音を鳴らし続けた時間と、船が港に着いた時刻を", "丁寧に並べて書いていた。"]
        )
    }

    /// 隣り合う 2 つのルビの行は、仮名だけの行を飛ばした前後の本文の行と比べて、どちらも除かれる。
    @Test func 続けて並んだルビの行はどちらも除かれる() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "潮見町の灯台は、港の東の岬に立っ", boundingBox: CGRect(x: 60, y: 900, width: 1000, height: 40)),
                RecognizedLine(transcript: "しおみ", boundingBox: CGRect(x: 60, y: 870, width: 60, height: 20)),
                RecognizedLine(transcript: "みさき", boundingBox: CGRect(x: 700, y: 870, width: 60, height: 20)),
                RecognizedLine(transcript: "ている。", boundingBox: CGRect(x: 60, y: 820, width: 120, height: 40)),
            ]).map(\.transcript) == ["潮見町の灯台は、港の東の岬に立っ", "ている。"]
        )
    }

    /// ページの最初の行のルビ (前に本文の行が無い) は、後ろの本文の行とだけ比べて除かれる (境界)。
    @Test func ページの最初のルビの行は後ろの行と比べて除かれる() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "しおみ", boundingBox: CGRect(x: 60, y: 950, width: 60, height: 20)),
                RecognizedLine(transcript: "潮見町の灯台は、港の東の岬に立っ", boundingBox: CGRect(x: 60, y: 900, width: 1000, height: 40)),
            ]).map(\.transcript) == ["潮見町の灯台は、港の東の岬に立っ"]
        )
    }

    /// 前後の本文の行の片方より細くても、もう片方 (細い見出しの行など) より細くない仮名だけの行は除かない (境界)。
    @Test func 前後の片方より細くない仮名だけの行は残る() {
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
                RecognizedLine(transcript: transcript, boundingBox: CGRect(x: 700, y: 870, width: 60, height: 20)),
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
                RecognizedLine(transcript: transcript, boundingBox: CGRect(x: 700, y: 870, width: 60, height: 20)),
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
}
