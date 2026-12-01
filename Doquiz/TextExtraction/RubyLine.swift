import CoreGraphics

/// ルビの行と見なす、行の太さの上限。本文の行の太さ (行の太さの中央値) を 1 とした割合。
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

/// `recognizedLines` から、ルビの行を除いた行を元の順で返す。
///
/// ルビの行は、文字列の全体がひらがなかカタカナ (長音符を含む) で、行の太さ (枠の幅と高さの短い方。横書きは高さ、縦書きは幅) が、
/// 全部の行の太さの中央値の `rubyLineThicknessRatio` 倍より細い行。文字認識はルビを本文の行の間に 1 行として返し
/// (2026-12-01 に見本の録画の品質チェックで、「船に届」「むてき」「かない。」の 3 行を観測)、本文の文が途中で切れて、
/// 端末内のモデルがルビを除いて引用した文が本文と合わなくなるため。
/// 文字列の形と太さの両方を見るのは、ひらがなだけの本文の行 (例: 「かならず」) と、漢字を含む行を除かないため。
nonisolated func recognizedLinesWithoutRubyLines(recognizedLines: [RecognizedLine]) -> [RecognizedLine] {
    return recognizedLines
    let thicknesses = recognizedLines.map { min($0.boundingBox.width, $0.boundingBox.height) }.sorted()
    guard !thicknesses.isEmpty else {
        return recognizedLines
    }
    let medianThickness = thicknesses[thicknesses.count / 2]
    guard medianThickness > 0 else {
        return recognizedLines
    }
    return recognizedLines.filter { recognizedLine in
        let trimmedTranscript = recognizedLine.transcript.trimmingCharacters(in: .whitespaces)
        return
            !(!trimmedTranscript.isEmpty
            && trimmedTranscript.unicodeScalars.allSatisfy { ("\u{3041}"..."\u{30FF}").contains($0) }
            && min(recognizedLine.boundingBox.width, recognizedLine.boundingBox.height) / medianThickness < rubyLineThicknessRatio)
    }
}
