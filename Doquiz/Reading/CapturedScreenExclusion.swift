import Foundation

/// 取り込んだ画面を、問いの材料 (ページ) にせずに除いた理由。
nonisolated enum CapturedScreenExclusionReason: String, Codable, CaseIterable {
    /// 画面に doquiz か、doquiz の上に出た iOS の表示 (画面共有の選択画面・案内など) が出ていた。
    /// 読書アプリの本文は doquiz が背面にある間にしか画面に出ないため、本文の抽出をせずに除く。
    case doquizShown
    /// 本文の文が少ない画面 (表紙・目次・索引・読書アプリの一覧や設定の画面など)。判定は `isBodyPageText`。
    case notBodyText
    /// 行の過半が直前のページと同じ画面。同じページに通知や読書アプリの操作の表示が重なった画面と、ページをめくる途中の画面が当たる。
    case samePageAsPreviousPage
}

/// 取り込んだ画面のうち、ページにせずに除いたもの 1 つ。品質チェックの報告に、何を除いたかを残すために使う。
nonisolated struct ExcludedCapturedScreen: Codable, Equatable {
    /// 画面から抽出した本文 (前後の空白と改行を除いたもの)。本文を抽出せずに除いた時 (`doquizShown`) は空。
    let text: String
    /// 除いた理由。
    let reason: CapturedScreenExclusionReason
}

/// doquiz が背面に移ってから、取り込んだ画面を読書アプリの画面として扱い始めるまでの時間。
///
/// 取り込みは受け取りが遅い間に届いた画像を最新の 1 枚だけ残し (`ScreenCapture.start()`)、ページを足す処理は 1 枚ごとに
/// `readingPauseAfterEachImage` (1 秒) 待つため、背面に移った直後に受け取る画像は、移る前 (doquiz が出ていた時) に取り込んだものでありうる。
/// その 1 秒に、アプリを切り替える動きの間を足して 2 秒にした。切り替える動きの長さは実機で計測していない。
let doquizScreenSettleDuration: TimeInterval = 2

/// doquiz の前面・背面が変わった時に、doquiz が背面に移った日時の新しい値を返す。
///
/// 背面は SwiftUI の `ScenePhase.background` (画面に出ていない状態)、前面は `active` と `inactive` (前面にあるが操作を止めている状態) を指す
/// (出典: https://developer.apple.com/documentation/swiftui/scenephase )。画面共有の選択画面や iOS の案内が doquiz の上に出ている間に
/// `inactive` のまま `background` にならないことと、読書アプリへ切り替えた時に `background` になる時刻は、実機で確かめていない。
///
/// - Parameters:
///   - isInBackground: doquiz が背面にあるか。前面に戻り始めた時 (inactive) は false
///   - previousBackgroundEnteredDateTime: これまでの背面に移った日時。前面にある間は nil
///   - currentDateTime: 今の日時
/// - Returns: 背面にない時は nil。背面にある時は、これまでの日時があればそれを保ち (背面にある間に何度変わっても、最初に移った日時を使うため)、無ければ今の日時
func nextDoquizBackgroundEnteredDateTime(isInBackground: Bool, previousBackgroundEnteredDateTime: Date?, currentDateTime: Date) -> Date? {
    guard isInBackground else {
        return nil
    }
    return previousBackgroundEnteredDateTime ?? currentDateTime
}

/// 取り込んだ画面に doquiz (か、doquiz の上に出た iOS の表示) が出ているとみなすかを返す。
///
/// - Parameters:
///   - usesFakeCapture: 開発者メニューで偽の取り込みに切り替えているか。偽の取り込みは doquiz の画面を映さず、doquiz が前面にある UI テストの間に画像を流すため、true の時は false を返す
///   - backgroundEnteredDateTime: doquiz が背面に移った日時。doquiz が前面にある間 (iOS の表示が上に出ている間を含む) は nil
///   - currentDateTime: 今の日時
/// - Returns: 偽の取り込みでない時に、前面にある間と、背面に移ってから `doquizScreenSettleDuration` が経つまでは true
func doquizIsShown(usesFakeCapture: Bool, backgroundEnteredDateTime: Date?, currentDateTime: Date) -> Bool {
    if usesFakeCapture {
        return false
    }
    guard let backgroundEnteredDateTime else {
        return true
    }
    return currentDateTime.timeIntervalSince(backgroundEnteredDateTime) < doquizScreenSettleDuration
}

/// 画面から抽出した本文 `pageText` を、ページにせずに除く理由を返す。ページにする時は nil。
///
/// `previousPageText` は直前に足したページの本文 (まだ無い時は nil)。行の過半が直前のページの行と同じ時は `samePageAsPreviousPage`、
/// 本文の文が少ない時 (`isBodyPageText` が false) は `notBodyText` を返す。直前のページと本文が同じ時は、除いた画面ではなく
/// 同じページとして扱うため、呼び出し側が先に見分ける。
nonisolated func capturedScreenExclusionReason(pageText: String, previousPageText: String?) -> CapturedScreenExclusionReason? {
    if let previousPageText, isSamePageAsPreviousPage(pageText: pageText, previousPageText: previousPageText) {
        return .samePageAsPreviousPage
    }
    return isBodyPageText(pageText: pageText) ? nil : .notBodyText
}

/// `pageText` の長い行 (空白を除いて `bodySentenceLineMinimumCharacterCount` 文字以上の行) の過半 (半分より多く) が、
/// `previousPageText` のどれかの行と同じかを返す。行は前後の空白を除いて比べる。長い行が 1 つも無い時は false。
///
/// 本文が続いた画面 (`isContinuedPageText`) は、同じページとみなさない (false)。ページをめくる途中で本文の前の部分だけを
/// 先にページにした時に、後から取り込んだ本文の全部をページとして残すため (直前のページと重なる本文は 2 つのページに入る)。
///
/// 長い行だけを比べるのは、「「はい」」「「うん」」のような短い台詞の行が別のページにもそのまま出て、会話の多い次のページを同じページとみなさないため。
/// 過半にしたのは、通知や読書アプリの操作の表示が本文の数行に重なっても、重なっていない本文の行が過半に残るためと、
/// 続けて読み進める (スクロールする) 読書アプリで、新しい行が半分以上ある画面を前のページと同じとみなさないため。
/// 通知が重なった画面が先にページになった時は、その後の通知の無い画面がこの判定で除かれ、通知の文がページに残る (通知が出た 1 秒の間にページをめくった時)。
nonisolated func isSamePageAsPreviousPage(pageText: String, previousPageText: String) -> Bool {
    let previousLines = Set(capturedScreenLines(pageText: previousPageText))
    let longLines = capturedScreenLines(pageText: pageText).filter {
        nonWhitespaceCharacterCount(text: $0) >= bodySentenceLineMinimumCharacterCount
    }
    return !isContinuedPageText(pageText: pageText, previousPageText: previousPageText) && !longLines.isEmpty
        && longLines.filter { previousLines.contains($0) }.count * 2 > longLines.count
}

/// `pageText` が、直前のページ `previousPageText` の行をそのままの順で先頭に持ち、その後ろに本文の文が続いた画面かを返す。
///
/// 続いた行だけを 1 つの本文とみなして、本文のページの判定 (`isBodyPageText`) が true の時に true。句読点の無い折り返しの行や短い台詞の行が続いても、
/// 続いた行の全体で本文のページとみなせれば本文が続いた画面にする。
/// 後ろに続く時だけにするのは、通知と読書アプリの上の帯は本文の前 (画面の上) に出るため。続いた行に本文のページの判定を当てるのは、
/// 下の帯 (本の名前など) が本文の後ろに出た画面を、本文が続いた画面にしないため。続いた行に句読点も鉤括弧も無い時は、本文の折り返しの行でも
/// 下の帯と見分けられず本文が続いた画面にならない (縦書きの見本で 1 行だけが続いた時など)。下の帯の文に句読点がある時 (「位置No. 123」の「.」等) は本文が続いた画面になり、帯の文がページに残る。
/// 直前のページの末尾に下の帯がある読書アプリでは、本文が増えた画面でも帯が先頭の行の並びを崩すため本文が続いた画面にならず、増えた本文が残らない
/// (先頭の一致を緩めると、上の帯の下に句読点のある通知が足された画面と見分けられないため、緩めない)。
nonisolated func isContinuedPageText(pageText: String, previousPageText: String) -> Bool {
    let previousLines = capturedScreenLines(pageText: previousPageText)
    let lines = capturedScreenLines(pageText: pageText)
    guard lines.starts(with: previousLines) else {
        return false
    }
    return isBodyPageText(pageText: lines.dropFirst(previousLines.count).joined(separator: "\n"))
}

/// `pageText` を行に分け、前後の空白を除いて空の行を捨てて返す。
nonisolated func capturedScreenLines(pageText: String) -> [String] {
    pageText.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
}

/// 本文の文の行とみなす行の、空白を除いた文字数の下限。
///
/// 6 文字にしたのは、表紙の本の名前・目次の「はじめに」・読書アプリのボタンの文のような短い行を本文の文の行に数えないためで、
/// 本文の行は電子書籍のアプリの初期の文字の大きさで iPhone の 1 行に 15 文字ほど入る (見本の読書の画面の 20pt の録画で実測。
/// `DoquizTests/SampleReadingRecordings/`)。段落の最後の短い行は数えなくても、同じページの長い行で足りる。
/// 句読点か鉤括弧のある行 (会話の「はい」のような短い台詞) は、この文字数に満たなくても本文の文の行に数える (`isBodySentenceLine`)。
nonisolated let bodySentenceLineMinimumCharacterCount = 6

/// 本文のページとみなすのに要る、本文の文の行にある句読点 (`bodySentencePunctuations`) と鉤括弧 (`bodySentenceQuotationMarks`) の数の下限。
///
/// 1 にしたのは、章の終わりのページのように文が 1 つだけの本文のページと、「」の台詞だけが並ぶ句読点の無い会話のページも残すため
/// (本文のページを誤って除く方が、関係の無い画面を残すより害が大きい)。
/// 表紙・見出し・目次・読書アプリの一覧や設定の画面・ボタンは句読点も鉤括弧も無い短い行が並ぶため、1 つでも見分けられる。句読点のある帯の文のような画面は残る。
nonisolated let bodyPageMinimumPunctuationCount = 1

/// 本文の文の句読点として数える文字。日本語の句読点と、英語の本の句読点。
nonisolated let bodySentencePunctuations: Set<Character> = ["。", "、", "．", "，", "！", "？", ".", ",", "!", "?"]

/// 画面から抽出した本文 `pageText` が、本の本文のページかを返す。
///
/// 本文の文の行 (`isBodySentenceLine`) に句読点と鉤括弧が合わせて `bodyPageMinimumPunctuationCount` 個以上あり、
/// 本文の文の行の文字数が、全部の行の文字数の半分以上の時に true を返す。
/// 表紙 (本の名前と著者の名前の短い行)・目次と索引 (行の終わりがページの番号の行)・読書アプリの一覧や設定の画面 (短い項目の行) は、
/// 句読点も鉤括弧も無いか、本文の文の行が半分に満たないため false になる。
/// 読書アプリの名前や見た目に依らず、文字の並びだけで決める (取り込みは読書アプリを限定しないため。`documents/DIRECTION.md`「必要な機能」)。
nonisolated func isBodyPageText(pageText: String) -> Bool {
    let lines = capturedScreenLines(pageText: pageText)
    let bodySentenceLines = lines.filter(isBodySentenceLine)
    return bodySentenceLines.joined().filter(isSentenceMark).count
        >= bodyPageMinimumPunctuationCount
        && nonWhitespaceCharacterCount(text: bodySentenceLines.joined()) * 2 >= nonWhitespaceCharacterCount(text: lines.joined())
}

/// `line` が本文の文の行かを返す。目次と索引の項目の行 (`isEntryLine`) でなく、空白を除いて `bodySentenceLineMinimumCharacterCount` 文字以上か、
/// 句読点 (`bodySentencePunctuations`) か鉤括弧 (`bodySentenceQuotationMarks`) を含む時に true。
///
/// 句読点か鉤括弧のある短い行を数えるのは、会話の多い本文のページ (「「はい」」「「うん」」のような短い台詞の行が並ぶページ) を除かないため。
nonisolated func isBodySentenceLine(line: String) -> Bool {
    !isEntryLine(line: line)
        && (nonWhitespaceCharacterCount(text: line) >= bodySentenceLineMinimumCharacterCount
            || line.contains(where: isSentenceMark))
}

/// `character` が本文の文の印 (句読点 `bodySentencePunctuations` か鉤括弧 `bodySentenceQuotationMarks`) かを返す。
nonisolated func isSentenceMark(character: Character) -> Bool {
    bodySentencePunctuations.contains(character) || bodySentenceQuotationMarks.contains(character)
}

/// 本文の会話の台詞を囲む鉤括弧として数える文字。日本語の本の鉤括弧と二重鉤括弧。
nonisolated let bodySentenceQuotationMarks: Set<Character> = ["「", "」", "『", "』"]

/// `line` が目次か索引の項目の行 (項目の後ろに、点線か空白を挟んでページの番号が続く行) かを返す。
///
/// 例: 「第1章 習慣のループ……15」「おやすみモード 12, 45」「第一章 灯台 一五」「Introduction ..... 3」。番号は算用数字と漢数字で、索引の「12, 45」のように並ぶ番号も含む。
/// 番号の前に点線か空白が要るのは、本文の行が「…は1999」のように数字で折り返す時を項目の行にしないため。
/// 空白だけを挟んで番号が 1 つで終わる時は、英字の小文字を含む行を項目の行にしない。英語の本の本文は単語の間で折り返すため、
/// 「in 1999」「on April 3」のように空白と数字 1 つで終わる行がある (英語の目次と索引は、点線で区切るか、大文字の見出しの語が並ぶことが多い)。
/// 番号が区切りを挟んで並ぶ時 (「iPhone 3, 18」「cue, 23, 45」) と、番号の直前に読点か「,」がある時 (「routine, 7」) は、小文字を含んでも索引の項目の行とする。
/// 本文の「on April 3, 1999」のような日付で終わる行も項目の行になるが、その 1 行が本文の文の行に数えられないだけで、同じページのほかの行で本文のページとみなされる。
nonisolated func isEntryLine(line: String) -> Bool {
    guard
        let match = line.firstMatch(
            of: #/(?:(?<dotLeader>[…‥・\.．]{2,})\s*|(?<comma>[,，、])?\s+)[0-9０-９〇一二三四五六七八九十百千]+(?<moreNumbers>(?:[,，、\s]+[0-9０-９〇一二三四五六七八九十百千]+)+)?$/#
        )
    else {
        return false
    }
    return match.output.dotLeader != nil || match.output.comma != nil || match.output.moreNumbers != nil
        || line.firstMatch(of: #/[a-z]/#) == nil
}

/// `text` から空白と改行を除いた文字数を返す。
nonisolated func nonWhitespaceCharacterCount(text: String) -> Int {
    text.filter { !$0.isWhitespace }.count
}
