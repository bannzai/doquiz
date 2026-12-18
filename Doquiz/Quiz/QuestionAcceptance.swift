/// 四択の問いの選択肢の数。問いの種類の定義 (`QuestionKind.comprehension` は四択) による。
let comprehensionChoiceCount = 4

/// モデルが返した問いを、利用者に出さずに捨てた理由。
///
/// 品質チェックの報告 (`DoquizQualityCheck`) に、問いが検査のどの条件で落ちたかを出すために、捨てた理由を見分ける。
nonisolated enum QuestionRejectionReason: String, Codable, Equatable {
    /// 種類が、本の出題の設定で選ばれた種類に無い。
    case kindNotSelected
    /// 根拠の引用が空 (空白と改行だけを含む)。
    case evidenceQuoteEmpty
    /// 根拠の引用が、モデルに渡した本文のどちらにも含まれない。
    case evidenceQuoteNotInReadingText
    /// 四択・要約の正誤で、選択肢の中に模範の答えが無い。
    case modelAnswerNotInChoices
    /// 四択で、選択肢が互いに違う `comprehensionChoiceCount` 個になっていない。
    case choicesNotDistinct
    /// 問いの文か模範の答えが空 (空白と改行だけを含む)。
    case questionTextOrModelAnswerEmpty
    /// 要約の正誤で、問いの文が疑問文 (`isInterrogativeSentence`)。
    case summaryIsInterrogative
    /// 要約の正誤で、問いの文が答えを書くよう頼む文 (`isAnswerRequestSentence`)。
    case summaryIsAnswerRequest
    /// 穴埋めで、問いの文の空欄 (`fillInTheBlankBlankCount`) が 1 つでない。
    case fillInTheBlankBlankCountNotOne
    /// 穴埋めで、空欄を模範の答えで埋めた文が、モデルに渡した本文のどちらにも含まれない。
    case fillInTheBlankFilledTextNotInReadingText
    /// 穴埋めで、模範の答えが文の区切り (「。」「．」・改行) か語の区切り (「、」「，」) を含むか、問いの文に空欄と記号のほかの字が無い (空欄が言葉 1 つでなく、句・文の全部・複数の文になっている)。
    case fillInTheBlankAnswerNotOneWord
    /// 穴埋めで、模範の答えが形容詞・動詞などの活用する言葉の形 (`isInflectedWord`)。
    case fillInTheBlankAnswerInflected
    /// 穴埋めで、模範の答えが文の要点を表さない小さな言葉 (`isMinorWord`)。
    case fillInTheBlankAnswerMinor
    /// 四択・要約の正誤・記述で、問いの文が回りくどい (`isVerboseQuestionText`)。
    case questionTextVerbose
    /// 四択・記述で、問いの文が問いの形 (`isQuestionSentence`) でない (本文の文をそのまま写した平叙文など)。
    case questionTextNotQuestion
    /// 穴埋めでない問いの文に、全角の空欄「＿」がある。
    case questionTextHasBlankOutsideFillInTheBlank
    /// 四択・記述で、模範の答えが本文の長い続きをそのまま写している (`isCopiedFromReadingText`)。
    case modelAnswerCopiedFromReadingText
    /// 要約の正誤で、問いの文のほとんどが本文の続きの写し (`isSummaryCopiedFromReadingText`)。
    case summaryCopiedFromReadingText
    /// 四択で、正解の選択肢だけがほかの選択肢より目立って長い (`isCorrectChoiceStandingOut`)。
    case correctChoiceStandsOut
    /// 四択・穴埋め・記述で、模範の答えが問いの文に書いてある (`isModelAnswerInQuestionText`)。
    case modelAnswerInQuestionText
}

/// 端末内のモデルが返した内容から作った `question` を、利用者に出してよい時は nil を、出さない時は捨てた理由を返す。
///
/// `selectedQuestionKinds` は本の出題の設定で選ばれた問いの種類。`currentReadingText` と `previousReadingText` は、
/// この問いを作る時にモデルに渡した本文 (`planQuestions` が返した 2 つ)。次の条件を上から順に確かめ、最初に当たった理由を返す。
///
/// - 種類が `selectedQuestionKinds` に無い (`kindNotSelected`)
/// - 根拠の引用が空 (`evidenceQuoteEmpty`) か、渡した本文のどちらにも含まれない (`evidenceQuoteNotInReadingText`)。回答の後に見せる引用が、本文に無い文になるのを防ぐ。
///   比べ方は `isEvidenceQuoteInReadingText`。両端の囲み (「」・『』) を除くと空になる引用も空として扱う。
///   2 つの本文は別々に比べ、今回の本文の末尾と前の本文の先頭にまたがる引用は含まれないものとする
/// - 問いの文か模範の答えが空 (`questionTextOrModelAnswerEmpty`)
/// - 四択・要約の正誤・記述で、問いの文が回りくどい (`questionTextVerbose`。基準は `isVerboseQuestionText`。穴埋めは本文の 1 文を写す形と決まっているため確かめない)
/// - 穴埋めでない問いの文に全角の空欄「＿」がある (`questionTextHasBlankOutsideFillInTheBlank`)。穴埋めでない問いでは、空欄に何を入れるかを答える形にならず、
///   読み手が何を聞かれているか分からないため (2026-12-10 の品質チェックで「なぜ大森教授は私に、＿＿について失礼な事を云ったのか。」を観測した)。
///   半角の「__」は見ない (プログラミングの本の「__init__」のような識別子の問いを捨てないため。PR https://github.com/bannzai/doquiz/pull/184 のレビューで指摘された)
/// - 四択・記述で、仮名を含む (`containsKana`) 問いの文が問いの形でない (`questionTextNotQuestion`。基準は `isQuestionSentence`。2026-12-10 の品質チェックで、端末内のモデルが
///   「罪人は蜘蛛の糸を細く光っている糸で登る。」のような本文の言い換えの平叙文を四択の問いの文に返し、何を聞かれているか読み手に分からないことを観測した。
///   owner の指摘「質問文が回りくどすぎる」(issue https://github.com/bannzai/doquiz/issues/183 の作業中のセッション)。
///   問いの形の文末は日本語の文末だけを並べているため、仮名を含まない問いの文 (英語の本から作った「Explain why …」など) には当てない)
/// - 要約の正誤で、問いの文が疑問文 (`summaryIsInterrogative`。要約の正誤は「正しい」「誤り」で答えるため、問いの文は正しいか誤りかを判断できる平叙文にする。
///   owner が 2026-12-02 に実機で「…について書かれた文は何ですか？」を「正しい」「誤り」で答える問いを観測した。issue https://github.com/bannzai/doquiz/issues/146 )
/// - 要約の正誤で、問いの文が答えを書くよう頼む文 (`summaryIsAnswerRequest`。基準は `isAnswerRequestSentence`。疑問文と同じく「正しい」「誤り」で答えられないため。
///   owner が 2026-12-12 に実機で「本文の内容から、オフの状態をつくるための具体的な方法をすべて挙げてください。」を「正しい」「誤り」で答える問いを観測した。
///   issue https://github.com/bannzai/doquiz/issues/185 )
/// - 穴埋めで、問いの文の空欄が 1 つでない (`fillInTheBlankBlankCountNotOne`)。空欄の無い問いの文は、穴埋めとして答えられないため
/// - 穴埋めで、空欄を模範の答えで埋めた文が渡した本文のどちらにも含まれない (`fillInTheBlankFilledTextNotInReadingText`。
///   穴埋めは本文の 1 文の言葉を空欄にした問いのため、埋め戻した文は本文にある。比べ方は根拠の引用と同じ `isEvidenceQuoteInReadingText`)
/// - 穴埋めで、模範の答えが文の区切り (「。」「．」・改行) か語の区切り (「、」「，」) を含むか、問いの文に空欄と記号のほかの字が無い (`fillInTheBlankAnswerNotOneWord`。
///   空欄が言葉 1 つでなく、句・文の全部・複数の文になっているため。語の区切りは、2026-12-13 の品質チェック (issue https://github.com/bannzai/doquiz/issues/186 ) で
///   「妙な、凝った、ひねたもの」のような句を答えにした穴埋めを、読んだ agent が「1 語で入らない」としたため。半角の「,」は「1,000」のような数の答えがあるため見ない)
/// - 穴埋めで、模範の答えが形容詞・動詞などの活用する言葉の形 (`fillInTheBlankAnswerInflected`。基準は `isInflectedWord`。「庭を眺めるのを＿＿とおもった」のように、
///   ほかの言葉を入れても文が成り立ち、答えが 1 つに決まらないため)
/// - 穴埋めで、模範の答えが 1 文字・ひらがなだけ・数 (`fillInTheBlankAnswerMinor`。基準は `isMinorWord`。「他」「なかった」「三里」のように、
///   文の要点でない言葉で、読んで分かったかを確かめられないため)
/// - 四択・要約の正誤で、選択肢の中に模範の答えが無い (`modelAnswerNotInChoices`)
/// - 四択で、選択肢が互いに違う `comprehensionChoiceCount` 個になっていない (`choicesNotDistinct`。同じ選択肢が 2 つあると、四択として成り立たないため)
/// - 四択で、正解の選択肢だけが目立って長い (`correctChoiceStandsOut`。基準は `isCorrectChoiceStandingOut`。本文を読まずに長い選択肢を選べば当たるため)
/// - 四択・記述で、模範の答えが本文の長い続きの写し (`modelAnswerCopiedFromReadingText`。基準は `isCopiedFromReadingText`。本文の文を覚えているかだけを確かめ、
///   要点をつかめたかを確かめないため)
/// - 要約の正誤で、問いの文のほとんどが本文の続きの写し (`summaryCopiedFromReadingText`。基準は `isSummaryCopiedFromReadingText`。要約でなく、本文の文を覚えているかだけを確かめるため)
/// - 四択・穴埋め・記述で、模範の答えが問いの文に書いてある (`modelAnswerInQuestionText`。基準は `isModelAnswerInQuestionText`。本文を読まずに答えられるため)
///
/// 最後の 4 つは、2026-12-13 の品質チェック (issue https://github.com/bannzai/doquiz/issues/186 ) で、本文から作った問いを agent が読んで付けた悪い問いの類型
/// (`documents/quality-check-macos.md` の「問いを読んで良し悪しを付ける」) のうち、規則で見分けられるもの。
func questionRejectionReason(
    question: Question,
    selectedQuestionKinds: [QuestionKind],
    currentReadingText: String,
    previousReadingText: String
) -> QuestionRejectionReason? {
    guard selectedQuestionKinds.contains(question.kind) else {
        return .kindNotSelected
    }
    guard !evidenceQuoteWithoutEnclosingBrackets(evidenceQuote: question.evidenceQuote.filter { !$0.isWhitespace }).isEmpty else {
        return .evidenceQuoteEmpty
    }
    guard
        isEvidenceQuoteInReadingText(evidenceQuote: question.evidenceQuote, readingText: currentReadingText)
            || isEvidenceQuoteInReadingText(evidenceQuote: question.evidenceQuote, readingText: previousReadingText)
    else {
        return .evidenceQuoteNotInReadingText
    }
    guard !question.text.allSatisfy(\.isWhitespace), !question.modelAnswer.allSatisfy(\.isWhitespace) else {
        return .questionTextOrModelAnswerEmpty
    }
    guard question.kind == .fillInTheBlank || !isVerboseQuestionText(text: question.text) else {
        return .questionTextVerbose
    }
    guard !isQuestionTextBlankOutsideFillInTheBlank(questionKind: question.kind, questionText: question.text) else {
        return .questionTextHasBlankOutsideFillInTheBlank
    }
    guard !isQuestionTextNotQuestion(questionKind: question.kind, questionText: question.text) else {
        return .questionTextNotQuestion
    }
    switch question.kind {
    case .comprehension:
        guard question.choices.contains(question.modelAnswer) else {
            return .modelAnswerNotInChoices
        }
        guard question.choices.count == comprehensionChoiceCount && Set(question.choices).count == comprehensionChoiceCount else {
            return .choicesNotDistinct
        }
        guard !isCorrectChoiceStandingOut(choices: question.choices, modelAnswer: question.modelAnswer) else {
            return .correctChoiceStandsOut
        }
        guard !isCopiedFromReadingText(text: question.modelAnswer, readingTexts: [currentReadingText, previousReadingText], characterCount: copiedModelAnswerCharacterCount) else {
            return .modelAnswerCopiedFromReadingText
        }
        return isModelAnswerInQuestionText(questionText: question.text, modelAnswer: question.modelAnswer) ? .modelAnswerInQuestionText : nil
    case .summaryTrueFalse:
        guard !isInterrogativeSentence(text: question.text) else {
            return .summaryIsInterrogative
        }
        guard !isAnswerRequestSentence(text: question.text) else {
            return .summaryIsAnswerRequest
        }
        guard !isSummaryCopiedFromReadingText(text: question.text, readingTexts: [currentReadingText, previousReadingText]) else {
            return .summaryCopiedFromReadingText
        }
        return question.choices.contains(question.modelAnswer) ? nil : .modelAnswerNotInChoices
    case .fillInTheBlank:
        guard fillInTheBlankBlankCount(text: question.text) == 1 else {
            return .fillInTheBlankBlankCountNotOne
        }
        guard
            [currentReadingText, previousReadingText].contains(where: {
                isEvidenceQuoteInReadingText(
                    evidenceQuote: question.text.replacing(fillInTheBlankBlankPattern(), with: question.modelAnswer),
                    readingText: $0
                )
            })
        else {
            return .fillInTheBlankFilledTextNotInReadingText
        }
        guard
            !isFillInTheBlankAnswerSeparated(modelAnswer: question.modelAnswer),
            question.text.replacing(fillInTheBlankBlankPattern(), with: "").contains(where: { $0.isLetter || $0.isNumber })
        else {
            return .fillInTheBlankAnswerNotOneWord
        }
        guard !isInflectedWord(text: question.modelAnswer) else {
            return .fillInTheBlankAnswerInflected
        }
        guard !isMinorWord(text: question.modelAnswer) else {
            return .fillInTheBlankAnswerMinor
        }
        return isModelAnswerInQuestionText(questionText: question.text, modelAnswer: question.modelAnswer) ? .modelAnswerInQuestionText : nil
    case .written:
        guard !isCopiedFromReadingText(text: question.modelAnswer, readingTexts: [currentReadingText, previousReadingText], characterCount: copiedModelAnswerCharacterCount) else {
            return .modelAnswerCopiedFromReadingText
        }
        return isModelAnswerInQuestionText(questionText: question.text, modelAnswer: question.modelAnswer) ? .modelAnswerInQuestionText : nil
    }
}

/// `text` (前後の空白と改行を除く) が、漢字を含み、「い」「な」か、う段の仮名 (「ます」を含む) で終わるかを返す (「重要な」「面白い」「読む」など、形容詞・動詞などの活用する言葉の形)。
///
/// 末尾の仮名をこの一覧にした理由: 2026-12-13 と 2026-12-14 の品質チェック (issue https://github.com/bannzai/doquiz/issues/186 ) で、この形の言葉を答えにした穴埋めは、
/// 読んだ agent が 34 問のうち 31 問を悪い問いとしたため (穴埋め全体では 241 問のうち 135 問)。
/// 「匂い」「戦い」のような名詞も当たって捨てる。漢字を含まない言葉 (「てまえどり」など) は、名詞との区別が付かないため当てない。
func isInflectedWord(text: String) -> Bool {
    text.wholeMatch(of: /\s*.*\p{Script=Han}.*[いなうくぐすつぬぶむる]\s*/) != nil
}

/// `text` (前後の空白と改行を除く) が、1 文字・ひらがなだけの言葉・算用数字を含む言葉・漢数字 (後ろに単位の字が 1 つ付くものを含む) のどれかかを返す
/// (「他」「ひっくり」「3,500」「三里」など、文の要点を表さない小さな言葉)。
///
/// この形にした理由: 2026-12-13 と 2026-12-14 の品質チェック (issue https://github.com/bannzai/doquiz/issues/186 ) で、活用する言葉を除いた穴埋め 282 問のうち、
/// この形の言葉を答えにした 48 問では 37 問を、ほかの 234 問では 110 問を、読んだ agent が悪い問いとしたため。数は、モデルに空欄にしないよう頼んでも空欄にすることがある (`makeQuestionKindRequest` の穴埋め)。
/// 単位の字は、長さ・時間・金額・個数に使うものを並べた。「貝」「夏」のような 1 文字の名詞と「3R」のような名前も当たって捨てる。
/// 算用数字を `\d` でなく `\p{Nd}` で見るのは、Swift の `\d` が漢数字にも当たり、「十字架」「三人称」まで捨てるため (2026-12-14 に実測)。
func isMinorWord(text: String) -> Bool {
    text.wholeMatch(of: /\s*(?:.|[\p{Script=Hiragana}ー]+|.*\p{Nd}.*|[一二三四五六七八九十百千万億〇零拾壱弐参]+[年月日時分秒人円本件個回度割倍歳里]?)\s*/) != nil
}

/// 模範の答えを本文の写しとする、本文と同じ字の続きの長さ (空白と改行を除いた字の数)。
///
/// 40 にした理由: 悪い問いの類型「本文をほぼ写しただけ」(`documents/quality-check-macos.md`) を、本文の長い文をおおむね 40 文字以上写したものとしていて、
/// 2026-12-13 の品質チェック (issue https://github.com/bannzai/doquiz/issues/186 ) で、模範の答えにこの長さの続きが本文と同じ四択と記述の問い 63 問のうち 61 問を、
/// 読んだ agent が悪い問いとしたため。
let copiedModelAnswerCharacterCount = 40

/// 要約の正誤の問いの文を本文の写しとする、本文と同じ字の続きが問いの文に占める割合 (百分率。空白と改行を除いた字の数で比べる)。
///
/// 要約は短い文が多く、写しでも続きの長さは 13〜30 字のため、`copiedModelAnswerCharacterCount` のような長さでなく割合で見る。
/// 80 にした理由: 2026-12-13 の品質チェック (issue https://github.com/bannzai/doquiz/issues/186 ) で、この割合以上の要約の正誤 17 問のうち 15 問を、読んだ agent が悪い問いとしたため
/// (割合を 70 に下げると、良い問いとしたものが 2 問から 8 問に増える)。
let copiedSummaryPercent = 80

/// 要約の正誤の問いの文 `text` の `copiedSummaryPercent` パーセント以上 (端数は切り上げ) が、`readingTexts` のどれか 1 つに、続けてそのまま出てくるかを返す。
func isSummaryCopiedFromReadingText(text: String, readingTexts: [String]) -> Bool {
    isCopiedFromReadingText(
        text: text,
        readingTexts: readingTexts,
        characterCount: (text.filter { !$0.isWhitespace }.count * copiedSummaryPercent + 99) / 100
    )
}

/// `text` (空白と改行を除く) の中に、`readingTexts` のどれか (空白と改行を除く) と同じ、`characterCount` 字 (1 以上) の続きがあるかを返す。
/// `text` がその字数より短い時は false。
func isCopiedFromReadingText(text: String, readingTexts: [String], characterCount: Int) -> Bool {
    let characters = Array(text.filter { !$0.isWhitespace })
    let comparedReadingTexts = readingTexts.map { $0.filter { !$0.isWhitespace } }
    guard characters.count >= characterCount else {
        return false
    }
    return (0...(characters.count - characterCount)).contains { start in
        comparedReadingTexts.contains { $0.contains(String(characters[start..<(start + characterCount)])) }
    }
}

/// 四択で、正解の選択肢だけが目立つとする長さの比。正解の選択肢がほかのどの選択肢よりこの倍以上長い (空白と改行を除いた字の数) 時に目立つとする。
///
/// 2 にした理由: 2026-12-13 の品質チェック (issue https://github.com/bannzai/doquiz/issues/186 ) で、正解の選択肢がほかの選択肢の 2 倍以上長い四択 10 問を、
/// 読んだ agent がすべて悪い問い (正解だけが目立つ・本文の写し) としたため。
let standingOutCorrectChoiceLengthRatio = 2

/// 四択で、正解の選択肢だけが目立つとする字の数の差の下限 (空白と改行を除いた字の数)。長さの比が `standingOutCorrectChoiceLengthRatio` 以上でも、差がこの字数より小さければ目立つとしない。
///
/// 差も見るのは、「蜘蛛・犬・猫・鳥」のように 1〜2 字の選択肢では、1 字の違いで比が 2 倍になるため。
/// 5 にした理由: 2026-12-13 と 2026-12-14 の品質チェック (issue https://github.com/bannzai/doquiz/issues/186 ) の 3 回の実行でモデルが返した四択のうち、比が 2 倍以上だった 103 問で、
/// 差が 5 字より小さいものは「石灯籠の傍で」と「市場で」のような 2 問だけで、この下限を足しても捨てる問いがほとんど変わらないため。
let standingOutCorrectChoiceLengthDifference = 5

/// 四択の選択肢 `choices` で、正解の選択肢 `modelAnswer` の字の数 (空白と改行を除く) が、ほかのどの選択肢と比べても `standingOutCorrectChoiceLengthRatio` 倍以上で、`standingOutCorrectChoiceLengthDifference` 字以上長いかを返す。
/// ほかの選択肢が無い時は false。
func isCorrectChoiceStandingOut(choices: [String], modelAnswer: String) -> Bool {
    choices.filter { $0 != modelAnswer }.map { $0.filter { !$0.isWhitespace }.count }.max().map {
        modelAnswer.filter { !$0.isWhitespace }.count >= max(standingOutCorrectChoiceLengthRatio * $0, $0 + standingOutCorrectChoiceLengthDifference)
    } ?? false
}

/// 模範の答え `modelAnswer` (空白と改行を除く) が、問いの文 `questionText` (空欄を除き、空白と改行を除いた文) に含まれるかを返す。
/// 1 字の模範の答えは false (1 字は、答えと関係なく問いの文に含まれることが多いため)。
func isModelAnswerInQuestionText(questionText: String, modelAnswer: String) -> Bool {
    let comparedModelAnswer = modelAnswer.filter { !$0.isWhitespace }
    return comparedModelAnswer.count >= 2
        && questionText.replacing(fillInTheBlankBlankPattern(), with: "").filter { !$0.isWhitespace }.contains(comparedModelAnswer)
}

/// 穴埋めの模範の答え `modelAnswer` が、文の区切り (「。」「．」・改行) か語の区切り (「、」「，」) を含むかを返す (空欄に入るのが 1 語でない印)。
func isFillInTheBlankAnswerSeparated(modelAnswer: String) -> Bool {
    modelAnswer.contains(where: { "。．\n、，".contains($0) })
}

/// 回りくどいとする問いの文の、文の数の下限。この数より多い文を持つ問いの文を回りくどいとする。
///
/// 2 にした理由は `documents/DIRECTION.md` の「決めたこと」の 2026-12-10 の行 (問いの文の基準。issue https://github.com/bannzai/doquiz/issues/183 )。
let verboseQuestionTextSentenceLimit = 2

/// 回りくどいとする問いの文の、文字の数 (空白と改行を除く) の下限。この数より多い文字を持つ問いの文を回りくどいとする。
///
/// 80 にした理由は `documents/DIRECTION.md` の「決めたこと」の 2026-12-10 の行 (問いの文の基準。issue https://github.com/bannzai/doquiz/issues/183 )。
let verboseQuestionTextCharacterLimit = 80

/// 問いの文 `text` が回りくどいか (文の数 `questionTextSentenceCount` が `verboseQuestionTextSentenceLimit` より多いか、
/// 仮名を含む (`containsKana`) 時に空白と改行を除いた文字の数が `verboseQuestionTextCharacterLimit` より多いか) を返す。
///
/// 文字の数は仮名を含む問いの文だけで見る。`verboseQuestionTextCharacterLimit` は日本語の問いの文の実測から決めた数で、
/// 英語の問いの文は普通の長さの 1 文 (16 語ほど) でも空白を除いて 80 文字を超えるため (`documents/DIRECTION.md` の 2026-12-10 の行)。
func isVerboseQuestionText(text: String) -> Bool {
    questionTextSentenceCount(text: text) > verboseQuestionTextSentenceLimit
        || (containsKana(text: text) && text.filter { !$0.isWhitespace }.count > verboseQuestionTextCharacterLimit)
}

/// `text` が平仮名か片仮名 (Unicode の U+3040〜U+30FF) を 1 字でも含むかを返す。日本語の問いの文で決めた基準 (文字の数・問いの形の文末) を当てるかの見分けに使う。
func containsKana(text: String) -> Bool {
    text.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) }
}

/// 問いの文 `text` の文の数を返す。文末の記号 (「。」「．」「？」「?」「！」「!」と、空白か文の終わりが続く半角の「.」) か改行で区切り、
/// 区切りの間に字か数字のある部分を 1 文と数える。半角の「.」は英語の問いの文の文末で、後ろに空白か文の終わりが続く時だけ区切る (「3.5」の小数点で区切らないため)。
/// 敬称と略語 (`englishAbbreviationPattern`) の「.」では区切らない (「What did Dr. Jekyll tell Mr. Utterson?」を 3 文と数えないため。PR https://github.com/bannzai/doquiz/pull/184 の代わりのレビューで指摘された)。
///
/// 括弧 (「」・『』・（）・()) の中の文末の記号では区切らない (「「しめた。しめた。」と笑った。」のように会話を引いた 1 文を、3 文と数えないため)。
func questionTextSentenceCount(text: String) -> Int {
    text.replacing(englishAbbreviationPattern()) { String($0.output.1) }.replacing(#/\.(?=\s|$)/#, with: "。").reduce(into: (sentences: [""], bracketDepth: 0)) { counting, character in
        if "「『（(".contains(character) {
            counting.bracketDepth += 1
        } else if "」』）)".contains(character) {
            counting.bracketDepth = max(0, counting.bracketDepth - 1)
        }
        if counting.bracketDepth == 0, "。．？?！!\n".contains(character) {
            counting.sentences.append("")
        } else {
            counting.sentences[counting.sentences.count - 1].append(character)
        }
    }
    .sentences
    .filter { $0.contains(where: { $0.isLetter || $0.isNumber }) }
    .count
}

/// 英語の文の途中に来る敬称と略語 (「Mr.」「Dr.」「e.g.」等) と、大文字を「.」でつないだ略語 (「U.S.」「U.K.」) の 1 つ。1 つ目の取り出しは、末尾の「.」を除いた語。
/// 大文字の略語は、CodeRabbit のレビュー (PR https://github.com/bannzai/doquiz/pull/184) で「What distinguishes the U.S. from the U.K. in this passage?」を 3 文と数えると指摘された形。
/// 大文字 1 字の後に「.」・空白・大文字が続く形は、空白で区切った名前のイニシャル (「J. K. Rowling」「George R. R. Martin」) として区切らない
/// (夜間のマージ後レビューで、「What did J. K. Rowling write?」を 3 文と数えて捨てると指摘された。issue https://github.com/bannzai/doquiz/issues/192 )。
/// 「plan B. Why?」のように大文字 1 字で終わる文の後の区切りも数えなくなるが、文の数を少なく数える側は回りくどい問いを残すだけで、正しい問いを捨てないため、こちらを選ぶ。
///
/// 定数ではなく関数にしているのは、`Regex` が `Sendable` でなく、大域の定数に置けないため。
func englishAbbreviationPattern() -> Regex<(Substring, Substring)> {
    #/\b(Mr|Mrs|Ms|Dr|Prof|St|Jr|Sr|vs|etc|e\.g|i\.e|(?:[A-Z]\.)+[A-Z]|[A-Z](?=\.\s+[A-Z]))\./#
}

/// 穴埋めの空欄 1 つ。依頼の文 (`makeQuestionKindRequest`) が空欄を「＿＿」で頼むため、全角の「＿」の続きを 1 つの空欄とする。
/// 半角の「_」も含めるのは、モデルが半角で返しても空欄の数を数えられるようにするため。半角は 2 字以上の続きだけにするのは、
/// 本文の「snake_case」のような識別子の「_」1 字を空欄と数えないため (PR https://github.com/bannzai/doquiz/pull/154 のレビューで指摘された)。
///
/// 定数ではなく関数にしているのは、`Regex` が `Sendable` でなく、大域の定数に置けないため。
func fillInTheBlankBlankPattern() -> Regex<Substring> {
    #/＿+|_{2,}/#
}

/// 穴埋めの問いの文 `text` の空欄 (`fillInTheBlankBlankPattern`) の数を返す。
func fillInTheBlankBlankCount(text: String) -> Int {
    text.matches(of: fillInTheBlankBlankPattern()).count
}

/// 疑問文と見なす文末。末尾の空白・改行・句点 (「。」「．」「.」)・閉じ括弧 (「」」「』」「）」「)」) を除いた文がこのどれかで終われば疑問文とする。
/// 閉じ括弧を除くのは、端末内のモデルが文の全体を「」で囲んで返すことがあるため (根拠の引用での観測。issue https://github.com/bannzai/doquiz/issues/131 )。
/// 「か」を含めるのは、端末内のモデルが要約の正誤に「…はどこに立っているか。」のような「か。」で終わる質問文を返すことを、2026-12-02 に品質チェックで観測したため
/// (issue https://github.com/bannzai/doquiz/issues/146 )。
private let interrogativeSentenceEndings = ["？", "?", "か"]

/// 「か」で終わっても疑問文と見なさない文末。「…かどうか」「…のどちらか」「…のいずれか」は、問いでなく平叙文の一部として使われるため。
/// 「らか」「やか」と残りの語は「か」で終わる形容の言葉 (明らか・穏やか・静か等) で、平叙文の文末に来るため
/// (「海は穏やか。」を疑問文として捨てないため。PR https://github.com/bannzai/doquiz/pull/154 のレビューで指摘された)。
/// 「のどか」「大まか」の行は、一覧に無いため「岬の村はのどか。」を疑問文として捨てると夜間のマージ後レビューで指摘された語と、同じく「らか」「やか」以外で終わる形容の言葉
/// (issue https://github.com/bannzai/doquiz/issues/164 )。
private let declarativeSentenceEndingsWithKa = [
    "かどうか", "どちらか", "いずれか", "らか", "やか",
    "静か", "確か", "豊か", "わずか", "僅か", "遥か", "はるか", "かすか", "微か", "ほのか", "仄か",
    "したたか", "にわか", "愚か", "おろか", "浅はか", "密か", "ひそか",
    "しずか", "たしか", "ゆたか", "厳か", "おごそか", "暖か", "温か", "あたたか", "定か", "さだか",
    "のどか", "大まか", "おおまか", "ふくよか", "疎か", "おろそか", "あさはか",
]

/// `declarativeSentenceEndingsWithKa` の「らか」に当たっても疑問文と見なす文末。「どこからか」「いつからか」「いくらか」は、疑問の言葉に「から」「いくら」が付いた問いの形のため
/// (PR https://github.com/bannzai/doquiz/pull/154 のレビューで指摘された)。
private let interrogativeSentenceEndingsWithRaka = ["からか", "いくらか"]

/// `declarativeSentenceEndingsWithKa` の「どちらか」「いずれか」に当たっても疑問文と見なす文末。「…はどちらか。」「正しいのはいずれか。」は、
/// 選ぶものを聞く問いの形のため (「猫か犬のどちらか。」のように「の」が前に付く形は平叙文のまま。PR https://github.com/bannzai/doquiz/pull/184 のレビューで指摘された)。
private let interrogativeSentenceEndingsWithWhich = ["はどちらか", "はいずれか"]

/// `text` が疑問文か (末尾が `interrogativeSentenceEndingsWithRaka` か `interrogativeSentenceEndingsWithWhich` のどれかか、
/// `interrogativeSentenceEndings` のどれかで `declarativeSentenceEndingsWithKa` のどれでもない) を返す。
func isInterrogativeSentence(text: String) -> Bool {
    let textWithoutTrailingPeriods = sentenceWithoutTrailingPeriods(text: text)
    return (interrogativeSentenceEndingsWithRaka + interrogativeSentenceEndingsWithWhich).contains { textWithoutTrailingPeriods.hasSuffix($0) }
        || (interrogativeSentenceEndings.contains { textWithoutTrailingPeriods.hasSuffix($0) }
            && !declarativeSentenceEndingsWithKa.contains { textWithoutTrailingPeriods.hasSuffix($0) })
}

/// `text` の末尾から、空白・改行・句点 (「。」「．」「.」)・閉じ括弧 (「」」「』」「）」「)」) を除いた文を返す (文末の言葉で文の形を見分けるため)。
private func sentenceWithoutTrailingPeriods(text: String) -> String {
    String(text.reversed().drop { $0.isWhitespace || "。．.」』）)".contains($0) }.reversed())
}

/// `text` の先頭の空白・改行と、末尾の空白・改行・句点 (「。」「．」「.」)・感嘆符 (「！」「!」) を除いた文を返す。閉じ括弧は残す
/// (`isAnswerRequestSentence` が、文の全体を囲む括弧と、括弧で引いた言葉で終わる文を見分けるため)。
private func sentenceWithoutTrailingPeriodsKeepingBrackets(text: String) -> String {
    String(text.drop(while: \.isWhitespace).reversed().drop { $0.isWhitespace || "。．.！!".contains($0) }.reversed())
}

/// 疑問文でなくても問いの形と見なす、答えを求める文末。「…を説明しなさい」「…を書いてください」「…を選べ」の形の問いを、問いの形でないとして捨てないため。
/// 「ください」は、偽の問いを返すエンジン (`PageQuotingQuizEngine`) の「…を書いてください」の形も含む。
/// 漢字の「下さい」・「…を挙げよ」・「…は何でしょう」は、PR https://github.com/bannzai/doquiz/pull/184 の代わりのレビューで、問いなのに捨てられると指摘された形。
/// 「書け」「示せ」「答えろ」「述べろ」「挙げろ」は命令形の動詞を語ごと並べる (「け」「せ」「ろ」の 1 字では平叙文の文末と見分けられないため)。
private let questionRequestEndings = ["なさい", "ください", "下さい", "せよ", "えよ", "げよ", "べよ", "べ", "でしょう", "書け", "示せ", "答えろ", "述べろ", "挙げろ"]

/// 要約の正誤の問いの文で、答えを書くよう頼む文と見なす文末。`questionRequestEndings` から、正しいか誤りかを判断できる平叙文の終わりにもなる 2 つを除く。
/// 「でしょう」は「主人公は町を出たのでしょう。」のような推量の平叙文の終わりになり、1 字の「べ」は「灯台で過ごす静かな夕べ。」「琴の調べ。」のような体言止めの終わりになるため
/// (基準は `documents/DIRECTION.md` の「決めたこと」の 2026-12-13 の行。issue https://github.com/bannzai/doquiz/issues/185 )。
private let summaryAnswerRequestEndings = questionRequestEndings.filter { !["でしょう", "べ"].contains($0) }

/// `text` が答えを書くよう頼む文か (両端の空白・改行と末尾の句点・感嘆符を除き、文の全体を囲む「」か『』の 1 組 (`sentenceWithoutEnclosingBracketPair`) を除いた文が `summaryAnswerRequestEndings` のどれかで終わるか) を返す。
/// 要約の正誤の問いの文から、「正しい」「誤り」で答えられない文を見分けるのに使う。
///
/// 文の全体を囲む括弧だけを除くのは、端末内のモデルが文の全体を「」で囲んで返すことがあるため (issue https://github.com/bannzai/doquiz/issues/131 )。
/// 文の途中で開いた括弧の閉じ括弧は除かない (「先生の口癖は「よく考えなさい」。」のように、頼む言葉を引いて終わる平叙文を捨てないため)。
/// `summaryGreetingEndings` で終わる文は、頼む文末で終わっても頼む文と見なさない。
func isAnswerRequestSentence(text: String) -> Bool {
    let sentence = sentenceWithoutTrailingPeriodsKeepingBrackets(
        text: sentenceWithoutEnclosingBracketPair(text: sentenceWithoutTrailingPeriodsKeepingBrackets(text: text))
    )
    return summaryAnswerRequestEndings.contains(where: sentence.hasSuffix) && !summaryGreetingEndings.contains(where: sentence.hasSuffix)
}

/// 頼む文末「なさい」で終わるが、答えを書くよう頼む言葉ではない挨拶の言葉。「母が最後にかけた言葉はおやすみなさい。」のように、
/// これらで終わる文は正しいか誤りかを判断できる平叙文になるため、頼む文と見なさない。ひらがなと、よく使う漢字の書き方 (お休みなさい・御免なさい・お帰りなさい) の両方を持つ
/// (PR https://github.com/bannzai/doquiz/pull/188 の観点レビューで指摘された。基準は `documents/DIRECTION.md` の「決めたこと」の 2026-12-13 の行)。
private let summaryGreetingEndings = ["おやすみなさい", "ごめんなさい", "おかえりなさい", "お休みなさい", "御免なさい", "お帰りなさい"]

/// `text` の先頭の開き括弧 (`evidenceQuoteEnclosingBrackets` のどれか) に対応する閉じ括弧が末尾の字の時は、その 1 組を除いた文を、そうでない時はそのまま返す。
/// 先頭と末尾の字が括弧かだけで決めないのは、「「蜘蛛の糸」の御釈迦様の口癖は「よく考えなさい」」のように、先頭の括弧が文の途中で閉じ、
/// 末尾の括弧が別の引用を閉じる文を、全体を囲む括弧と見なさないため (PR https://github.com/bannzai/doquiz/pull/188 の観点レビューで指摘された)。
private func sentenceWithoutEnclosingBracketPair(text: String) -> String {
    guard let bracket = evidenceQuoteEnclosingBrackets.first(where: { $0.opening == text.first }) else {
        return text
    }
    var depth = 0
    for index in text.indices {
        if text[index] == bracket.opening {
            depth += 1
        } else if text[index] == bracket.closing {
            depth -= 1
        }
        if depth == 0 {
            return text.index(after: index) == text.endIndex ? String(text.dropFirst().dropLast()) : text
        }
    }
    return text
}

/// 「か」も「？」も付けずに問いの形と見なす、疑問の言葉の文末。四択の「この文章の内容と合うものはどれ。」のような、疑問の言葉で終わる問いを捨てないため
/// (夜間のマージ後レビューで指摘された。issue https://github.com/bannzai/doquiz/issues/192 )。
/// 問いの形の判定 (`isQuestionSentence`) だけが読み、要約の正誤の疑問文の判定 (`isInterrogativeSentence`) と答えを頼む文の判定 (`isAnswerRequestSentence`) は読まない
/// (「…はなだれ。」「…はいくら。」のような、正しいか誤りかを判断できる平叙文を捨てないため)。
/// 「あいつ」「ぶどう」のように同じ字で終わる言葉の平叙文も問いの形になるが、四択・記述では問いを捨てない側に倒す (`isQuestionSentence` の理由と同じ)。
private let questionWordEndings = ["どれ", "どちら", "何", "なに", "なぜ", "何故", "誰", "だれ", "どこ", "いつ", "どう", "いくつ", "いくら"]

/// `text` が問いの形か (末尾の空白・句点・閉じ括弧を除いた文が、`interrogativeSentenceEndings` のどれかで終わり「かどうか」で終わらないか、
/// `questionRequestEndings` か `questionWordEndings` のどれかで終わるか) を返す。
///
/// 疑問文の見分け (`isInterrogativeSentence`) の `declarativeSentenceEndingsWithKa` は使わない。あの一覧は要約の正誤から疑問文を捨てるためのもので、
/// 広すぎても平叙文を残す側に倒れるだけだが、問いの形の判定に使うと「…をどう生かすか。」「この記述は正確か。」「糸と梯子のどちらか。」のような
/// 本物の問いを捨てる (PR https://github.com/bannzai/doquiz/pull/184 の代わりのレビューで指摘された)。問いを捨てると読書の問いが 0 問になり得るため、
/// 「海は穏やか。」のような形容の言葉で終わる平叙文が四択・記述の問いの文に残る方を選ぶ。
func isQuestionSentence(text: String) -> Bool {
    let textWithoutTrailingPeriods = sentenceWithoutTrailingPeriods(text: text)
    return (interrogativeSentenceEndings.contains { textWithoutTrailingPeriods.hasSuffix($0) } && !textWithoutTrailingPeriods.hasSuffix("かどうか"))
        || (questionRequestEndings + questionWordEndings).contains { textWithoutTrailingPeriods.hasSuffix($0) }
}

/// 種類が `questionKind` の問いの文 `questionText` が、四択・記述で仮名を含み (`containsKana`)、問いの形でない (`isQuestionSentence`) かを返す。
/// 問いを捨てる検査 (`questionRejectionReason` の `questionTextNotQuestion`) と品質チェックの形の判定 (`qualityCheckQuestionFormProblem`) が同じ判定を使うため。
func isQuestionTextNotQuestion(questionKind: QuestionKind, questionText: String) -> Bool {
    [.comprehension, .written].contains(questionKind) && containsKana(text: questionText) && !isQuestionSentence(text: questionText)
}

/// 種類が `questionKind` の問いの文 `questionText` が、穴埋めでないのに全角の空欄「＿」を含むかを返す。
/// 問いを捨てる検査 (`questionRejectionReason` の `questionTextHasBlankOutsideFillInTheBlank`) と品質チェックの形の判定 (`qualityCheckQuestionFormProblem`) が同じ判定を使うため。
func isQuestionTextBlankOutsideFillInTheBlank(questionKind: QuestionKind, questionText: String) -> Bool {
    questionKind != .fillInTheBlank && questionText.contains("＿")
}

/// 根拠の引用を囲んだと見なす括弧の組 (開き, 閉じ)。端末内のモデルが引用の全体を「」で囲んで返すことを、2026-12-01 に品質チェックで観測したため
/// (issue https://github.com/bannzai/doquiz/issues/131 )。『』は、本文の中の「」を含む引用を囲む時に使われる括弧のため。
private let evidenceQuoteEnclosingBrackets: [(opening: Character, closing: Character)] = [("「", "」"), ("『", "』")]

/// 空白と改行を除いた `evidenceQuote` が `evidenceQuoteEnclosingBrackets` の 1 組で囲まれている時は囲みを除いた文字列を、そうでない時はそのまま返す。
private func evidenceQuoteWithoutEnclosingBrackets(evidenceQuote: String) -> String {
    guard let first = evidenceQuote.first, let last = evidenceQuote.last, evidenceQuote.count >= 2,
        evidenceQuoteEnclosingBrackets.contains(where: { $0.opening == first && $0.closing == last })
    else {
        return evidenceQuote
    }
    return String(evidenceQuote.dropFirst().dropLast())
}

/// 根拠の引用 `evidenceQuote` が本文 `readingText` に含まれるかを返す。
///
/// - 空白と改行は除いて比べる (ページの本文は画面の行ごとに改行が入っていて、モデルは行をつないだ文を引用として返しうるため)
/// - 引用がそのままで含まれない時は、両端の囲み (`evidenceQuoteEnclosingBrackets`) を除いた引用でも比べる (本文自体の括弧を含む引用はそのままで合うため)
func isEvidenceQuoteInReadingText(evidenceQuote: String, readingText: String) -> Bool {
    let comparedEvidenceQuote = evidenceQuote.filter { !$0.isWhitespace }
    let comparedReadingText = readingText.filter { !$0.isWhitespace }
    return [comparedEvidenceQuote, evidenceQuoteWithoutEnclosingBrackets(evidenceQuote: comparedEvidenceQuote)]
        .filter { !$0.isEmpty }
        .contains { comparedReadingText.contains($0) }
}
