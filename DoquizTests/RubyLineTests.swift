import CoreGraphics
import Testing

@testable import Doquiz

/// `recognizedLinesWithoutRubyLines` が、本文の行 (仮名だけでない行のうち最も細い行) より細い仮名だけの行 (ルビ) だけを除くことを確かめる。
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

    /// 太さがちょうど上限 (本文の行の `rubyLineThicknessRatio` 倍) の仮名だけの行は除かず、それより細い行は除く (境界)。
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

    /// 仮名だけでない行の太さが 0 の時は、比べる本文の行が無いものとして何も除かない (境界)。
    @Test func 本文の行の太さが0の時は何も除かない() {
        #expect(
            recognizedLinesWithoutRubyLines(recognizedLines: [
                RecognizedLine(transcript: "霧笛", boundingBox: CGRect(x: 60, y: 900, width: 100, height: 0)),
                RecognizedLine(transcript: "むてき", boundingBox: CGRect(x: 700, y: 870, width: 60, height: 20)),
            ]).map(\.transcript) == ["霧笛", "むてき"]
        )
    }
}
