import CoreGraphics
import Foundation

/// ルビの行と見なす、行の太さの上限。後ろの本文の行 (後ろで最も近い、仮名だけでない行) の太さを 1 とした割合。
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

/// ルビの行と見なす、後ろの本文の行との隙間 (太さの向きの距離。重なる時は負) の上限。ルビの行の太さを 1 とした割合。
///
/// 2026-12-01 に見本の録画の通しのテスト (CI の run https://github.com/bannzai/doquiz/actions/runs/46615959783 ) で文字認識の枠を測った値の間に置いた。
/// ルビの行 (太さ 33〜39 画素) と後ろの本文の行の隙間は -16〜12 画素 (太さの 0.36 倍以下)、見本の本の本文の行どうしの隙間は 53 画素以上 (ルビの太さの 1.36 倍以上)。
/// 見本の本の行間は文字の大きさの 0.8 倍 (`SampleReadingBook.swift` の `lineSpacing`) で、ルビの太さの 1.6 倍ほどになる。
nonisolated let rubyLineGapRatio: CGFloat = 0.5

/// ルビの行が後ろの本文の行の範囲 (行の向きの範囲) からはみ出してよい長さの上限。ルビの行の太さを 1 とした割合。
///
/// ルビは振った語より長い時に語の両端からはみ出すため、ルビの 1 文字ぶん (太さと同じ長さ) まで許す値として担当 (agent) が決めた。
/// 上と同じ測定では、はみ出しは最大 5 画素 (縦書きの「ていねい」。太さ 37 画素) だった。
nonisolated let rubyLineOverhangRatio: CGFloat = 1

/// ルビとして書かれる文字 (ひらがなとカタカナと長音符) の範囲。カタカナのブロック (U+30A0〜U+30FF) のうち、
/// 区切りの記号の「゠」(U+30A0) と中黒「・」(U+30FB) を外す。「・・・」のような記号だけの本文の行をルビとして除かないため。
private nonisolated let kanaScalarRanges: [ClosedRange<Unicode.Scalar>] = ["\u{3041}"..."\u{309F}", "\u{30A1}"..."\u{30FA}", "\u{30FC}"..."\u{30FF}"]

/// 長音符「ー」の読み違いと見なす漢数字「一」の直前に来るカタカナの範囲 (長音符はカタカナの後ろに書かれるため)。
private nonisolated let katakanaScalarRange: ClosedRange<Unicode.Scalar> = "\u{30A1}"..."\u{30FA}"

/// `recognizedLine` の文字列が、空白を除いて 1 文字以上あり、すべて `kanaScalarRanges` の文字か、カタカナの直後の漢数字「一」(長音符の読み違い) かを返す。
///
/// 途中の空白も除くのは、文字認識が同じ行の離れた 2 つのルビ (例: 「しおみ」と「みさき」) を 1 行で返しうるため。
/// 「一」をカタカナの直後に限るのは、「一つ」のような漢数字で始まる本文の行を仮名だけの行と見なさないため。
private nonisolated func isKanaOnlyLine(recognizedLine: RecognizedLine) -> Bool {
    let scalars = Array(recognizedLine.transcript.unicodeScalars.filter { !CharacterSet.whitespaces.contains($0) })
    return !scalars.isEmpty
        && scalars.indices.allSatisfy { index in
            kanaScalarRanges.contains { $0.contains(scalars[index]) }
                || (scalars[index] == "一" && index > 0 && katakanaScalarRange.contains(scalars[index - 1]))
        }
}

/// ページの書字の向きを決める時に数える行の、枠の長い辺と短い辺の比の下限。
///
/// 1 文字の行 (1 文字のルビ・1 文字の本文の行) の枠は幅と高さがほぼ同じで、どちらに長いかは書字の向きを表さないため、数えない。
/// 2 文字以上の行は書字の向きに文字の数だけ長くなり、比がおよそ 2 以上になるため 2 にした。見本の録画の測定では、2 文字の行の「た。」の比が 1.36 で、
/// 「むてき」のような 3 文字以上の行は 3 以上だった。
nonisolated let writingDirectionAspectRatio: CGFloat = 2

/// `recognizedLines` のページが横書きかを返す。枠の長い辺が短い辺の `writingDirectionAspectRatio` 倍以上ある行のうち、
/// 横に長い行の数が縦に長い行の数より多ければ横書き、少なければ縦書き。同じ数の時は、枠の長い辺が最も長い行の枠が横に長い (幅が高さ以上) かで決める。
///
/// 比べる本文の行の枠の形で決めないのは、1 文字の本文の行 (例: 縦書きの「霧」) の枠は幅と高さが同じで、向きを取り違えるため。
/// 最も長い行 1 つで決めないのは、縦書きのページに縦の本文の行より長い横向きの柱や見出しがあると、横書きと取り違えるため。
/// 本文の行も 2 文字以上のルビの行も書字の向きに長い枠になるため、行の数で決まる。行が無い時は横書きを返す (比べる行が無く、結果を使わないため)。
private nonisolated func isHorizontalPage(recognizedLines: [RecognizedLine]) -> Bool {
    let horizontalLineCount = recognizedLines.count { $0.boundingBox.width >= $0.boundingBox.height * writingDirectionAspectRatio }
    let verticalLineCount = recognizedLines.count { $0.boundingBox.height >= $0.boundingBox.width * writingDirectionAspectRatio }
    guard horizontalLineCount == verticalLineCount else {
        return horizontalLineCount > verticalLineCount
    }
    return recognizedLines.max { max($0.boundingBox.width, $0.boundingBox.height) < max($1.boundingBox.width, $1.boundingBox.height) }
        // 行が無い時は比べる行が無く、結果を使わないため、どちらでもよい値として横書きにする
        .map { $0.boundingBox.width >= $0.boundingBox.height } ?? true
}

/// `bodyLine` が横書きの行かを返す。`bodyLine` の枠の長い辺が短い辺の `writingDirectionAspectRatio` 倍以上ある時は、その枠が横に長いか。
/// そうでない時 (1 文字・2 文字の行で、枠の形が書字の向きを表さない時) は `isHorizontalPage` (ページが横書きか)。
///
/// 書字の向きに長い本文の行は、その形が書字の向きを表すため、ページの向きより先に見る。ページの向きは、柱や見出しが本文の行と違う向きに
/// 書かれたページで取り違えうるため、本文の行の形で決まらない時だけ使う。
private nonisolated func isHorizontalLine(bodyLine: RecognizedLine, isHorizontalPage: Bool) -> Bool {
    let bodyBox = bodyLine.boundingBox
    if bodyBox.width >= bodyBox.height * writingDirectionAspectRatio {
        return true
    }
    if bodyBox.height >= bodyBox.width * writingDirectionAspectRatio {
        return false
    }
    return isHorizontalPage
}

/// 2 つの区間の隙間を返す。重なる時は負で、重なりの長さを負にした値。
private nonisolated func intervalGap(lowerBound: CGFloat, upperBound: CGFloat, otherLowerBound: CGFloat, otherUpperBound: CGFloat) -> CGFloat {
    max(lowerBound - otherUpperBound, otherLowerBound - upperBound)
}

/// `recognizedLine` が、後ろの本文の行 `bodyLine` に振ったルビの行かを返す。`isHorizontalLine` は `bodyLine` が横書きの行か。
///
/// 次の 3 つをすべて満たす時にルビの行と見なす。
/// - 太さ (横書きなら高さ、縦書きなら幅) が `bodyLine` の太さの `rubyLineThicknessRatio` 倍より細い。比べる行の太さが 0 の時は、その行より細い行が無いため満たさない
/// - `bodyLine` との太さの向きの隙間が、自分の太さの `rubyLineGapRatio` 倍以下 (本文の行に接している)
/// - 行の向きの範囲が、`bodyLine` の範囲から両端で自分の太さの `rubyLineOverhangRatio` 倍までしかはみ出さない (振った語の上にある)
private nonisolated func isRubyLine(recognizedLine: RecognizedLine, bodyLine: RecognizedLine, isHorizontalLine: Bool) -> Bool {
    let rubyBox = recognizedLine.boundingBox
    let bodyBox = bodyLine.boundingBox
    let rubyThickness = isHorizontalLine ? rubyBox.height : rubyBox.width
    return rubyThickness < (isHorizontalLine ? bodyBox.height : bodyBox.width) * rubyLineThicknessRatio
        && (isHorizontalLine
            ? intervalGap(lowerBound: rubyBox.minY, upperBound: rubyBox.maxY, otherLowerBound: bodyBox.minY, otherUpperBound: bodyBox.maxY)
            : intervalGap(lowerBound: rubyBox.minX, upperBound: rubyBox.maxX, otherLowerBound: bodyBox.minX, otherUpperBound: bodyBox.maxX))
            <= rubyThickness * rubyLineGapRatio
        && (isHorizontalLine
            ? rubyBox.minX >= bodyBox.minX - rubyThickness * rubyLineOverhangRatio && rubyBox.maxX <= bodyBox.maxX + rubyThickness * rubyLineOverhangRatio
            : rubyBox.minY >= bodyBox.minY - rubyThickness * rubyLineOverhangRatio && rubyBox.maxY <= bodyBox.maxY + rubyThickness * rubyLineOverhangRatio)
}

/// `recognizedLines` から、ルビの行を除いた行を元の順で返す。
///
/// ルビの行は、仮名だけの行 (`isKanaOnlyLine`) のうち、後ろで最も近い仮名だけでない行 (ルビを振った本文の行) に対して
/// `isRubyLine` を満たす行。文字認識はルビを本文の行の間に 1 行として返し (2026-12-01 に見本の録画の品質チェックで、「船に届」「むてき」「かない。」の 3 行を観測)、
/// 本文の文が途中で切れて、端末内のモデルがルビを除いて引用した文が本文と合わなくなるため。
///
/// - 文字列の形と太さを見るのは、ひらがなだけの本文の行 (例: 「かならず」) と、漢字を含む行を除かないため
/// - 太さに加えて枠の位置 (本文の行との隙間と、行の向きの範囲) を見るのは、太さの比だけでは、見出しの直前の仮名だけの本文の行 (太さの比がルビと同じ 0.5 になる) と
///   ルビを見分けられないため (issue https://github.com/bannzai/doquiz/issues/141 )
/// - 後ろの本文の行とだけ比べるのは、文字認識がルビを、ルビを振った本文の行の直前に返すため (同じ品質チェックで、横書き・縦書きの
///   ルビ 8 行がすべて、ルビを振った語を含む行の直前にあった)。前の行 (柱や章の番号の細い行) と比べると、それより細くないルビが残る。
///   後ろに本文の行が無い仮名だけの行は除かない
nonisolated func recognizedLinesWithoutRubyLines(recognizedLines: [RecognizedLine]) -> [RecognizedLine] {
    let isHorizontal = isHorizontalPage(recognizedLines: recognizedLines)
    return recognizedLines.enumerated().filter { recognizedLineIndex, recognizedLine in
        guard isKanaOnlyLine(recognizedLine: recognizedLine),
            let nextBodyLine = recognizedLines[(recognizedLineIndex + 1)...].first(where: { !isKanaOnlyLine(recognizedLine: $0) })
        else {
            return true
        }
        return !isRubyLine(
            recognizedLine: recognizedLine,
            bodyLine: nextBodyLine,
            isHorizontalLine: isHorizontalLine(bodyLine: nextBodyLine, isHorizontalPage: isHorizontal)
        )
    }
    .map(\.element)
}
