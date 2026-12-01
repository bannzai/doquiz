import CoreGraphics

/// ルビの行と見なす、行の太さの上限。本文の行の太さ (仮名だけでない行のうち最も細い行の太さ) を 1 とした割合。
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

/// `recognizedLine` の文字列が、前後の空白を除いて 1 文字以上あり、すべてひらがなかカタカナ (長音符を含む) かを返す。
private nonisolated func isKanaOnlyLine(recognizedLine: RecognizedLine) -> Bool {
    let trimmedTranscript = recognizedLine.transcript.trimmingCharacters(in: .whitespaces)
    return !trimmedTranscript.isEmpty && trimmedTranscript.unicodeScalars.allSatisfy { ("\u{3041}"..."\u{30FF}").contains($0) }
}

/// `recognizedLine` の太さ (枠の幅と高さの短い方。横書きは高さ、縦書きは幅) を返す。
private nonisolated func lineThickness(recognizedLine: RecognizedLine) -> CGFloat {
    min(recognizedLine.boundingBox.width, recognizedLine.boundingBox.height)
}

/// `recognizedLines` から、ルビの行を除いた行を元の順で返す。
///
/// ルビの行は、仮名だけの行 (`isKanaOnlyLine`) で、太さが、仮名だけでない行のうち最も細い行の太さの `rubyLineThicknessRatio` 倍より細い行。
/// 文字認識はルビを本文の行の間に 1 行として返し (2026-12-01 に見本の録画の品質チェックで、「船に届」「むてき」「かない。」の 3 行を観測)、
/// 本文の文が途中で切れて、端末内のモデルがルビを除いて引用した文が本文と合わなくなるため。
///
/// - 文字列の形と太さの両方を見るのは、ひらがなだけの本文の行 (例: 「かならず」) と、漢字を含む行を除かないため
/// - 本文の行の太さを、仮名だけでない行の最も細い太さにするのは、見出しのような太い行が本文の行より多いページで、
///   仮名だけの本文の行を見出しと比べて除かないため (ルビは仮名だけのため、比べる側に入らない)
/// - 仮名だけでない行が無い時と、その太さが 0 の時は、比べる本文の行が無いため何も除かない
nonisolated func recognizedLinesWithoutRubyLines(recognizedLines: [RecognizedLine]) -> [RecognizedLine] {
    return recognizedLines
    guard
        let bodyLineThickness = recognizedLines.filter({ !isKanaOnlyLine(recognizedLine: $0) }).map({ lineThickness(recognizedLine: $0) }).min(),
        bodyLineThickness > 0
    else {
        return recognizedLines
    }
    return recognizedLines.filter {
        !(isKanaOnlyLine(recognizedLine: $0) && lineThickness(recognizedLine: $0) < bodyLineThickness * rubyLineThicknessRatio)
    }
}
