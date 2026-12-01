import CoreGraphics

/// ルビの行と見なす、行の太さの上限。前後の本文の行 (前後で最も近い、仮名だけでない行) の太さを 1 とした割合。
///
/// ルビの文字は本文の文字のおよそ半分の大きさで組まれるため、本文の行の太さより十分に細い行だけを拾う値として担当 (agent) が決めた
/// (issue https://github.com/bannzai/doquiz/issues/131 )。見本の録画の品質チェックで決め直してよい。
nonisolated let rubyLineThicknessRatio: CGFloat = 0.7

/// 文字認識で得た 1 行の文字列と、行を囲む枠 (画素の単位)。
nonisolated struct RecognizedLine {
    /// 行の文字列。
    let transcript: String
    /// 行を囲む枠。画像の画素の単位 (幅と高さを同じ尺度で比べるため)。
    let boundingBox: CGRect
}

/// ルビとして書かれる文字 (ひらがなとカタカナと長音符) の範囲。カタカナのブロック (U+30A0〜U+30FF) のうち、
/// 区切りの記号の「゠」(U+30A0) と中黒「・」(U+30FB) を外す。「・・・」のような記号だけの本文の行をルビとして除かないため。
private nonisolated let kanaScalarRanges: [ClosedRange<Unicode.Scalar>] = ["\u{3041}"..."\u{309F}", "\u{30A1}"..."\u{30FA}", "\u{30FC}"..."\u{30FF}"]

/// `recognizedLine` の文字列が、前後の空白を除いて 1 文字以上あり、すべて `kanaScalarRanges` の文字かを返す。
private nonisolated func isKanaOnlyLine(recognizedLine: RecognizedLine) -> Bool {
    let trimmedTranscript = recognizedLine.transcript.trimmingCharacters(in: .whitespaces)
    return !trimmedTranscript.isEmpty && trimmedTranscript.unicodeScalars.allSatisfy { scalar in kanaScalarRanges.contains { $0.contains(scalar) } }
}

/// `recognizedLine` の、本文の行 `bodyLine` の太さと同じ向きの長さを返す。`bodyLine` の枠が横に長い (横書き) なら高さ、縦に長い (縦書き) なら幅。
///
/// 仮名だけの行の枠の短い方を太さにしないのは、1〜2 文字の行 (例: 「し」) は枠の幅の方が短くなりうり、文字の大きさが本文と同じでも細い行に見えるため。
private nonisolated func lineThickness(recognizedLine: RecognizedLine, bodyLine: RecognizedLine) -> CGFloat {
    bodyLine.boundingBox.width >= bodyLine.boundingBox.height ? recognizedLine.boundingBox.height : recognizedLine.boundingBox.width
}

/// `recognizedLines` から、ルビの行を除いた行を元の順で返す。
///
/// ルビの行は、仮名だけの行 (`isKanaOnlyLine`) のうち、後ろに仮名だけでない行 (ルビを振った本文の行) があり、太さが、
/// 前と後ろで最も近い仮名だけでない行の太さのどちらと比べても `rubyLineThicknessRatio` 倍より細い行。文字認識はルビを本文の行の間に
/// 1 行として返し (太さは `lineThickness` で、本文の行と同じ向きで測る。2026-12-01 に見本の録画の品質チェックで、「船に届」「むてき」「かない。」の 3 行を観測)、本文の文が途中で切れて、
/// 端末内のモデルがルビを除いて引用した文が本文と合わなくなるため。
///
/// - 文字列の形と太さの両方を見るのは、ひらがなだけの本文の行 (例: 「かならず」) と、漢字を含む行を除かないため
/// - ページ全体の太さ (中央値・最小値) ではなく前後の行と比べるのは、ページ全体の値が、見出しの太い行 (中央値が見出しの太さになり、
///   仮名だけの本文の行を除いてしまう) や、章の番号のような細い行 (最小値がその太さになり、ルビを残してしまう。品質チェックで
///   「三の」の行のあるページで「ていねい」が残ったことを観測) に引きずられるため
/// - 後ろの本文の行を必ず要るとするのは、文字認識がルビを、ルビを振った本文の行の直前に返すため (同じ品質チェックで、横書き・縦書きの
///   ルビ 8 行がすべて、ルビを振った語を含む行の直前にあった)。後ろに本文の行が無い仮名だけの行は、前の行が見出しの太い行でも除かない
/// - 比べる行の太さが 0 の時は、その行より細い行が無いため除かない
nonisolated func recognizedLinesWithoutRubyLines(recognizedLines: [RecognizedLine]) -> [RecognizedLine] {
    recognizedLines.enumerated().filter { recognizedLineIndex, recognizedLine in
        guard isKanaOnlyLine(recognizedLine: recognizedLine),
            let nextBodyLine = recognizedLines[(recognizedLineIndex + 1)...].first(where: { !isKanaOnlyLine(recognizedLine: $0) })
        else {
            return true
        }
        return ![recognizedLines[..<recognizedLineIndex].last { !isKanaOnlyLine(recognizedLine: $0) }, nextBodyLine]
            .compactMap { $0 }
            .allSatisfy {
                lineThickness(recognizedLine: recognizedLine, bodyLine: $0)
                    < lineThickness(recognizedLine: $0, bodyLine: $0) * rubyLineThicknessRatio
            }
    }
    .map(\.element)
}
