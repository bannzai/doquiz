/// 要約の正誤の問いの選択肢。画面に出す順。模範の答えはこのどちらかで、候補が `decidesSummaryStatementTruth` の時はアプリが付け (`SummaryStatementTruth.modelAnswer`)、ほかの候補ではモデルが返す。
nonisolated let summaryTrueFalseChoices = ["正しい", "誤り"]

/// 要約の正誤の問い 1 問で、本文と合っている文を出すか、本文と食い違う文を出すか。アプリが問いを作る前に決め、模範の答えもアプリが付ける
/// (候補が `decidesSummaryStatementTruth` の時だけ。ほかの候補はモデルが文と答えを決める)。
///
/// アプリが決めるのは、モデルに文と答えを任せると、答えがほとんど「正しい」になったため (PCC で 209 問中 209 問。issue https://github.com/bannzai/doquiz/issues/242 )。
nonisolated enum SummaryStatementTruth: CaseIterable {
    /// 本文と合っている文。答えは「正しい」
    case matching
    /// 本文と食い違う文。答えは「誤り」
    case contradicting

    /// この文の模範の答え (`summaryTrueFalseChoices` のどちらか)。
    var modelAnswer: String {
        switch self {
        case .matching:
            summaryTrueFalseChoices[0]
        case .contradicting:
            summaryTrueFalseChoices[1]
        }
    }
}

/// 要約の正誤の問い 1 問ごとに、本文と合っている文と食い違う文のどちらを出すかを、同じ確からしさで選んで返す。
///
/// 冪等ではない: 呼ぶたびに乱数で選ぶ。番号の順や交互で決めない (問いの種類を決まった順に繰り返すため、要約の正誤がいつも同じ番号に来て、毎回同じ答えになるため)。
nonisolated func randomSummaryStatementTruth() -> SummaryStatementTruth {
    Bool.random() ? .matching : .contradicting
}

/// 種類 `questionKind` の問いを、候補 `questionPromptCandidate` で作る時に、アプリが決める要約の文の向きを返す。
/// 要約の正誤で、候補が `decidesSummaryStatementTruth` の時だけ `chooseSummaryStatementTruth` で選び、ほかの時は nil (モデルが答えを決める) を返す。
func plannedSummaryStatementTruth(
    questionKind: QuestionKind,
    questionPromptCandidate: QuestionPromptCandidate,
    chooseSummaryStatementTruth: () -> SummaryStatementTruth
) -> SummaryStatementTruth? {
    questionKind == .summaryTrueFalse && questionPromptCandidate.decidesSummaryStatementTruth ? chooseSummaryStatementTruth() : nil
}

/// 端末内のモデルに渡す、出題への希望の文 (`Book.questionGuidance`) の文字数の上限。
///
/// 出題への希望は利用者が自由に書く文で長さに上限が無く、そのまま渡すと、モデルが一度に受け取れる量から本文に使える分が減る。
/// 「用語の定義を中心に」のような短い文を書く欄として、数文が入る長さで切る (担当 (agent) が決めた)。
let questionGuidanceCharacterLimit = 200

/// 開発者メニューで選んだ、問いを作るモデルへの指示の文の候補 (`QuestionPromptCandidate` の生の値) を保存する、UserDefaults のキー。
let developerMenuQuestionPromptCandidateKey = "developerMenuQuestionPromptCandidate"

/// 開発者メニューで選んだ、答えを判定するモデルへの指示の文の候補 (`JudgementPromptCandidate` の生の値) を保存する、UserDefaults のキー。
let developerMenuJudgementPromptCandidateKey = "developerMenuJudgementPromptCandidate"

/// 問いを作る時と答えを判定する時に使う、指示の文の候補を返す。
///
/// `storedQuestionPromptCandidate` と `storedJudgementPromptCandidate` は開発者メニューで選んで保存した値 (選んでいない時は nil)。
/// `hasDeveloperMenu` が false の時 (配るビルド) は、保存した値を見ずに配るビルドの候補を返す
/// (開発者メニューのあるビルドで候補を選んだ端末に、配るビルドを上書きで入れた時に、コードに書いた 1 通りの文だけを使うため)。
/// 開発者メニューのあるビルドで選んでいない値も、配るビルドの候補にする (配るビルドと同じ文で確かめるのを既定にするため)。
func promptCandidateSelection(
    storedQuestionPromptCandidate: QuestionPromptCandidate?,
    storedJudgementPromptCandidate: JudgementPromptCandidate?,
    hasDeveloperMenu: Bool
) -> (question: QuestionPromptCandidate, judgement: JudgementPromptCandidate) {
    guard hasDeveloperMenu else {
        return (question: releasedQuestionPromptCandidate, judgement: releasedJudgementPromptCandidate)
    }
    return (
        question: storedQuestionPromptCandidate ?? releasedQuestionPromptCandidate,
        judgement: storedJudgementPromptCandidate ?? releasedJudgementPromptCandidate
    )
}

/// 問いを作るモデルへの指示の文 (指示と、種類ごとの依頼の文) の候補。
///
/// 配るビルドは `releasedQuestionPromptCandidate` だけを使い、開発用のビルドの開発者メニューと品質チェックの macOS アプリだけが候補を選ぶ
/// (`promptCandidateSelection`)。生の値は、開発者メニューで選んだ候補の保存 (`developerMenuQuestionPromptCandidateKey`) と品質チェックの引数に書くため、変えない。
/// 出力の形の説明 (`GeneratedQuestion` の `@Guide`) はコンパイル時に決まり、候補で変えられないため、候補が変えるのは文だけにする。
nonisolated enum QuestionPromptCandidate: String, CaseIterable, Codable {
    /// 2026-12-10 の main の文 (issue https://github.com/bannzai/doquiz/issues/183 の前)。直した文と比べる基準として、文を変えずに残す
    case original
    /// 問いの文を、聞きたいこと 1 つだけを書いた短い 1 文にするよう頼む (issue 183)
    case singleQuestion
    /// `singleQuestion` に、読み手が一度読んで分かる問いにするための指定を足す。2026-12-10 の品質チェックで `singleQuestion` の問いを読み、
    /// 四択と記述の問いの文が問いの形でない (本文の言い換えの平叙文)、本文の古い言い回し (「なり」「べからず」) をそのまま写す、
    /// 要約の正誤と選択肢と模範の答えが本文の長い文の写しになる、を見つけたため (owner の指摘「質問文が回りくどすぎる」。issue https://github.com/bannzai/doquiz/issues/183 )
    case readableQuestion
    /// `readableQuestion` に、本文から答えが 1 つに決まる問いにするための指定を足す。2026-12-13 の品質チェック (issue https://github.com/bannzai/doquiz/issues/186 ) で、
    /// 青空文庫と白書の本文から `readableQuestion` で作った問いを agent が読み、記述の模範の答えが本文の長い文の写し、本文に理由の無いことを「なぜ」で聞く問い、
    /// 正解だけが長く目立つ・正解が 2 つある四択、句や数・固有名を空欄にした穴埋めが多いと分かったため
    /// (悪い問いの割合と類型ごとの数は issue 186 の PR の本文)
    case answerableQuestion
    /// `answerableQuestion` の文で、要約の正誤だけ、本文と合っている文と食い違う文のどちらを出すかをアプリが決めて頼み、模範の答えもアプリが付ける
    /// (`SummaryStatementTruth`。アプリが決める理由も同じ型のコメント)
    case balancedSummaryAnswer

    /// 要約の正誤で、本文と合っている文と食い違う文のどちらを出すかをアプリが決めるか (`plannedSummaryStatementTruth`)。
    var decidesSummaryStatementTruth: Bool {
        self == .balancedSummaryAnswer
    }
}

/// 配るビルドが使う、問いを作るモデルへの指示の文の候補。
///
/// `balancedSummaryAnswer` にした理由: 要約の正誤の答えを「正しい」に偏らせないため (issue https://github.com/bannzai/doquiz/issues/242 。悪い問いの割合の比べは同じ issue の PR の本文)。
/// その元の `answerableQuestion` にした理由: 2026-12-14 の品質チェックで、同じ 234 回分の本文から作った、利用者に出る問いを agent が読み、悪い問いの割合が、
/// `QuestionRejectionReason` の検査と合わせて、直す前の `readableQuestion` より全体と四択・穴埋め・記述で下がったため。要約の正誤は、頼む文が
/// `readableQuestion` と同じで、下がっていない
/// (割合の表は issue https://github.com/bannzai/doquiz/issues/186 の PR の本文、読んだ結果は `QualityCheckReviews/`)。
nonisolated let releasedQuestionPromptCandidate = QuestionPromptCandidate.balancedSummaryAnswer

/// 候補 `questionPromptCandidate` の、問いを作るモデルへの指示の文を返す。どのモデル・入力でも同じ文を使う (入力とモデルの組み合わせを比べる時に、指示の違いを混ぜないため)。
func questionInstructions(questionPromptCandidate: QuestionPromptCandidate) -> String {
    switch questionPromptCandidate {
    case .original:
        """
        あなたは、読書の後に理解を確かめる問いを作る。
        問いは、渡された本文に書かれている内容だけから作る。
        evidenceQuote には、答えの根拠になる部分を、本文から一字も変えずに抜き出す。
        問いと答えは、本文と同じ言語で書く。
        """
    case .singleQuestion:
        questionInstructions(questionPromptCandidate: .original) + "\n読み手は本文を読み終えたばかりなので、問いの文に本文の説明や前置きを書き写さない。"
    case .readableQuestion:
        questionInstructions(questionPromptCandidate: .singleQuestion) + "\n" + """
            問いの文は、本文を読んだ人が何を聞かれているか一度読んで分かるように、主語や対象を省かずに書く。
            """
    case .answerableQuestion:
        questionInstructions(questionPromptCandidate: .readableQuestion)
    case .balancedSummaryAnswer:
        questionInstructions(questionPromptCandidate: .answerableQuestion)
    }
}

/// 種類 `questionKind` の問いの作り方を、候補 `questionPromptCandidate` の文でモデルに頼む文を返す。
///
/// `summaryStatementTruth` は、アプリが決めた要約の文の向き (`plannedSummaryStatementTruth`)。要約の正誤で nil でない時は、候補によらず
/// `makeSummaryStatementRequest` の文を返す。nil の時と、ほかの種類では使わない。
///
/// 文の中の `questionText`・`modelAnswer`・`wrongChoices`・`matchingStatement`・`contradictingStatement` は、モデルの出力の型 (`GeneratedQuestion`・`GeneratedChoiceQuestion`・`GeneratedContradictingSummary`) の値の名前。
/// `singleQuestion` は、`original` の文の後ろに問いの文の長さの指定を足す (穴埋めは本文の 1 文を写す形と決まっているため足さない。issue 183 の「手段を選ぶ時の制約」)。
/// `readableQuestion` は、`singleQuestion` の文の後ろに、四択と記述を疑問文にすることと、要約・選択肢・模範の答えに本文の文を写さないことの指定を足す (穴埋めは同じ理由で足さない)。
/// `answerableQuestion` は、`readableQuestion` の文に、種類ごとに、本文から答えが 1 つに決まる問いにするための指定を足す。
/// `balancedSummaryAnswer` は `answerableQuestion` と同じ文 (違うのは、要約の正誤で `summaryStatementTruth` を決めて渡すことだけ)。
/// 四択は理由を聞かないよう頼み、問いの言葉の例から「なぜ」を外す: 2026-12-13 の品質チェックで、読んだ agent が、理由を聞く四択 86 問のうち 83 問を悪い問いとしたため
/// (本文に理由が無く、模範の答えが本文の別の文になる。記述では、理由を聞く問いとほかの問いの悪い問いの割合がほぼ同じだったため外さない)。
/// 要約の正誤は `readableQuestion` の文のまま: 主語を本文のとおりに書くことなどの指定を足した文で作った問いは、悪い問いの割合が上がったため (同じ品質チェック)。
/// 記述の模範の答えを `copiedModelAnswerCharacterCount` 文字までと頼むのは、本文の長い続きを写した模範の答えを検査 (`modelAnswerCopiedFromReadingText`) が捨て、
/// 利用者に出る問いが減るのを防ぐため。
func makeQuestionKindRequest(
    questionKind: QuestionKind,
    questionPromptCandidate: QuestionPromptCandidate,
    // 既定で nil なのは、アプリが文の向きを決めるのは要約の正誤の一部の候補だけで、ほかの種類と候補では渡す値が無いため
    summaryStatementTruth: SummaryStatementTruth? = nil
) -> String {
    if questionKind == .summaryTrueFalse, let summaryStatementTruth {
        return makeSummaryStatementRequest(summaryStatementTruth: summaryStatementTruth)
    }
    return switch (questionPromptCandidate, questionKind) {
    case (.original, .comprehension):
        "本文の内容の理解を確かめる四択の問いを 1 問作る。modelAnswer に正しい選択肢を、wrongChoices に誤りの選択肢を 3 つ書く。"
            + "選択肢の先頭に「A.」「1)」のような記号を付けない。"
    case (.original, .summaryTrueFalse):
        "本文の内容を要約した平叙文を 1 つ questionText に書く。" + summarySentenceFormRequest + "要約は、本文と合っている文でも、合っていない文でもよい。"
            + "本文と合っていれば modelAnswer に「\(summaryTrueFalseChoices[0])」、合っていなければ「\(summaryTrueFalseChoices[1])」と書く。"
    case (.original, .fillInTheBlank):
        "本文の 1 文を選び、その中の大事な言葉 1 つを「＿＿」に置き換えた文を questionText に書く。置き換えた言葉を modelAnswer に書く。"
            + "置き換える前の文は本文のまま写し、言い換えない。疑問文にしない。"
    case (.original, .written):
        "本文の内容の理解を確かめる、文で答える問いを 1 問作る。答えの例を modelAnswer に書く。"
    case (.singleQuestion, .fillInTheBlank):
        makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .original)
    case (.singleQuestion, .summaryTrueFalse):
        makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .original) + summaryLengthRequest
    case (.singleQuestion, .comprehension), (.singleQuestion, .written):
        makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .original)
            + "questionText は、聞きたいこと 1 つだけを問う 1 文にし、\(verboseQuestionTextCharacterLimit) 文字までにする。"
            + "問いかけの後ろに、本文の説明や実験の手順を続けない。"
    case (.readableQuestion, .fillInTheBlank):
        makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .singleQuestion)
    case (.readableQuestion, .summaryTrueFalse):
        makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .singleQuestion)
            + summaryOwnWordsRequest
            + readableQuestionWordingRequest
    case (.readableQuestion, .comprehension):
        makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .singleQuestion)
            + readableComprehensionRequest(questionWords: "「何」「なぜ」「どのように」「どれ」")
    case (.readableQuestion, .written):
        makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .singleQuestion)
            + "questionText は「何」「なぜ」「どのように」のような問いの言葉を使い、「か。」で終わる疑問文にする。本文の文を言い換えただけの文にしない。"
            + "modelAnswer は、本文の文をそのまま写さず、問いに答える 1 文か 2 文にする。"
            + readableQuestionWordingRequest
    case (.answerableQuestion, .comprehension):
        makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .singleQuestion)
            + readableComprehensionRequest(questionWords: "「何」「誰」「どこ」「どのように」「どれ」")
            + "理由を聞く問いにしない。questionText に答えを書かない。"
            + "modelAnswer は問いへの答えになっている選択肢にし、本文から正しいと決まる選択肢を modelAnswer の 1 つだけにする。"
            + "wrongChoices は本文の内容と食い違う選択肢にし、modelAnswer と同じ意味の言い換えにしない。4 つの選択肢は同じ形で、同じくらいの長さにする。"
    case (.answerableQuestion, .written):
        makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .readableQuestion)
            + "本文に理由が書かれていないことを「なぜ」で聞かない。questionText に答えを書かない。"
            + "modelAnswer は、問いへの答えだけを、\(copiedModelAnswerCharacterCount) 文字までの自分の言葉で書く。"
    case (.answerableQuestion, .fillInTheBlank):
        makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .readableQuestion)
            + "空欄にする言葉は、その文の要点を表す 1 語にし、句や文にしない。同じ文のほかの所にも出てくる言葉と、数字・人名・地名は空欄にしない。"
    case (.answerableQuestion, .summaryTrueFalse):
        makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .readableQuestion)
    case (.balancedSummaryAnswer, _):
        makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .answerableQuestion)
    }
}

/// 要約の正誤の文の形の指定 (疑問文と、答えを書くよう頼む文にしない)。全部の候補と、アプリが文の向きを決める時の頼む文に入れる。
private let summarySentenceFormRequest =
    "疑問文にしない (「…か。」「…は何ですか？」で終えない)。答えを書くよう頼む文にしない (「…てください。」「…なさい。」で終えない)。"

/// `singleQuestion` から後の候補の、要約の正誤の文の長さの指定。
private let summaryLengthRequest = "要約は \(verboseQuestionTextSentenceLimit) 文まで、\(verboseQuestionTextCharacterLimit) 文字までにする。"

/// `readableQuestion` から後の候補の、要約の正誤の文を本文の写しにしない指定。
private let summaryOwnWordsRequest = "要約は、本文の文をそのまま写さず、自分の言葉でまとめた 1 文にする。"

/// アプリが決めた向き `summaryStatementTruth` の要約の文を、モデルに頼む文を返す。形・長さ・言葉づかいの指定は `answerableQuestion` の要約の正誤と同じにする。
///
/// 本文と合っている文は、出力の形を `GeneratedQuestion` のままにし (`answerableQuestion` で PCC が作った要約の正誤と同じ形で頼むため)、modelAnswer に「正しい」と書くよう頼む。
/// 食い違う文は `GeneratedContradictingSummary` で頼み、本文と合っている文を先に書かせてから大事な点を 1 つだけ変えさせる。
/// issue https://github.com/bannzai/doquiz/issues/186 で端末内のモデルで試した時に、この形で作った食い違う文は、読んだ agent が悪い問いとした割合が低かったため (16.7%・24.3%)。
/// 変える点の例を挙げ、本文を読まなくてもおかしいと分かる文にしないよう頼むのは、読まずに「誤り」と分かる問いにしないため。
func makeSummaryStatementRequest(summaryStatementTruth: SummaryStatementTruth) -> String {
    switch summaryStatementTruth {
    case .matching:
        "本文の内容を要約した、本文と合っている平叙文を 1 つ questionText に書く。" + summarySentenceFormRequest
            + "modelAnswer に「\(SummaryStatementTruth.matching.modelAnswer)」と書く。"
            + summaryLengthRequest + summaryOwnWordsRequest + readableQuestionWordingRequest
    case .contradicting:
        "本文の大事なことを 1 つ選び、本文と合っている要約の平叙文を matchingStatement に書く。"
            + "次に、matchingStatement の大事な点を 1 つだけ、本文と反対のことか本文と違うことに変えた平叙文を contradictingStatement に書く。"
            + "変える点は、した人・起きたこと・順番・原因・増えるか減るか、のような、本文を読んだ人なら違うと分かる点にする。本文を読まなくてもおかしいと分かる文にしない。"
            + "どちらの文も" + summarySentenceFormRequest + summaryLengthRequest + summaryOwnWordsRequest
            + "本文が古い言葉づかい (「なり」「べからず」「ございます」など) でも、2 つの文は今の話し言葉に近い言葉で書く。文に空欄「＿＿」を入れない。"
    }
}

/// `readableQuestion` と `answerableQuestion` の四択の依頼の文に足す、問いの文と選択肢の形の指定を返す。`questionWords` は、問いの文に使うよう頼む問いの言葉の例。
private func readableComprehensionRequest(questionWords: String) -> String {
    "questionText は\(questionWords)のような問いの言葉を使い、「か。」で終わる疑問文にする。本文の文を言い換えただけの文にしない。"
        + "選択肢は、それぞれ短い言葉か短い句にし、本文の文をそのまま写さない。"
        + readableQuestionWordingRequest
}

/// `readableQuestion` の、穴埋めでない種類の依頼の文の後ろに足す、言葉づかいの指定。
///
/// 指示の文 (`questionInstructions`) でなく種類ごとの依頼の文に置くのは、穴埋めは本文を写す形と決まっていて、指示の文に穴埋めの例外を書くと、
/// 2026-12-10 の品質チェックで、ほかの種類の問いの文にも空欄「＿＿」が入ったため。
private let readableQuestionWordingRequest =
    "本文が古い言葉づかい (「なり」「べからず」「ございます」など) でも、questionText・選択肢・modelAnswer は今の話し言葉に近い言葉で書く。"
    + "questionText に空欄「＿＿」を入れない。"

/// 問い 1 問を作る時に端末内のモデルに渡す依頼の文を返す。
///
/// `questionKind` は作る問いの種類、`currentReadingText` と `previousReadingText` は `planQuestions` が選んだ本文、
/// `questionGuidance` は本の出題への希望。`previousReadingText` が空なら前の読書の節を、`questionGuidance` が nil か空なら希望の行を入れない。
/// `questionGuidance` は先頭から `questionGuidanceCharacterLimit` 文字までを入れる。`questionPromptCandidate` と `summaryStatementTruth` は種類ごとの依頼の文の候補と、
/// アプリが決めた要約の文の向き (`makeQuestionKindRequest` に渡す)。
func makeQuestionPrompt(
    questionKind: QuestionKind,
    currentReadingText: String,
    previousReadingText: String,
    questionGuidance: String?,
    questionPromptCandidate: QuestionPromptCandidate,
    // 既定で nil の理由は `makeQuestionKindRequest` の同じ引数と同じ
    summaryStatementTruth: SummaryStatementTruth? = nil
) -> String {
    ([
        makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: questionPromptCandidate, summaryStatementTruth: summaryStatementTruth),
        questionGuidanceLine(questionGuidance: questionGuidance),
        previousReadingText.isEmpty ? nil : "前に読んだ本文:\n" + previousReadingText,
        "今回読んだ本文:\n" + currentReadingText,
    ] as [String?])
    .compactMap { $0 }
    .joined(separator: "\n\n")
}

/// 依頼の文に入れる、本の出題への希望 `questionGuidance` の行を返す。nil か空なら nil を返す。先頭から `questionGuidanceCharacterLimit` 文字までを入れる。
private func questionGuidanceLine(questionGuidance: String?) -> String? {
    questionGuidance.flatMap { (guidance: String) -> String? in
        guidance.isEmpty ? nil : "出題への希望: " + guidance.prefix(questionGuidanceCharacterLimit)
    }
}

/// 問い 1 問をページの画像から作る時に、画像の前に置いてモデルに渡す依頼の文を返す。
///
/// `questionKind` は作る問いの種類、`questionGuidance` は本の出題への希望 (nil か空なら希望の行を入れない。先頭から `questionGuidanceCharacterLimit` 文字までを入れる)。
/// 依頼の文は本文の文字列の入力 (`makeQuestionPrompt`) と同じ「本文」の言葉を使い、画像に写っている文を本文として扱うよう頼む。
/// `questionPromptCandidate` と `summaryStatementTruth` は種類ごとの依頼の文の候補と、アプリが決めた要約の文の向き (`makeQuestionKindRequest` に渡す)。
func makePageImageQuestionPrompt(
    questionKind: QuestionKind,
    questionGuidance: String?,
    questionPromptCandidate: QuestionPromptCandidate,
    // 既定で nil の理由は `makeQuestionKindRequest` の同じ引数と同じ
    summaryStatementTruth: SummaryStatementTruth? = nil
) -> String {
    ([
        makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: questionPromptCandidate, summaryStatementTruth: summaryStatementTruth),
        questionGuidanceLine(questionGuidance: questionGuidance),
        "今回読んだページの画像を添える。画像に写っている文を本文として扱う。",
    ] as [String?])
    .compactMap { $0 }
    .joined(separator: "\n\n")
}

/// 穴埋めと記述の答えを判定するモデルへの指示の文と、判定を頼む文・出力の形の候補。
///
/// 配るビルドは `releasedJudgementPromptCandidate` だけを使い、開発用のビルドの開発者メニューと品質チェックの macOS アプリだけが候補を選ぶ
/// (`promptCandidateSelection`)。生の値は、開発者メニューで選んだ候補の保存 (`developerMenuJudgementPromptCandidateKey`) と品質チェックの引数に書くため、変えない。
nonisolated enum JudgementPromptCandidate: String, CaseIterable, Codable {
    /// 2026-12-10 の main の文 (issue https://github.com/bannzai/doquiz/issues/182 の前)。直した文と比べる基準として、文を変えずに残す
    case original
    /// 逆の意味・否定・一部だけ・関係の無い答え・意味の無い文字・問いの写しを false にするよう、指示の文に並べる
    case listedMismatches
    /// `listedMismatches` の指示の文で、模範の答えの要点と利用者の答えの要点を書かせてから判定させる (`GeneratedJudgement`)
    case pointsBeforeVerdict
    /// `pointsBeforeVerdict` から、判定を頼む文に問いの文を入れない形 (長い問いの文が答えと語を共有し、判定を引っ張るかを確かめるため)
    case pointsBeforeVerdictWithoutQuestionText
    /// `original` の指示の文のまま、模範の答えと逆・否定のことを述べているかを先に答えさせ、逆か否定なら合っていないとする (`GeneratedContradictionJudgement`)。
    /// 品質チェックで、指示の文に合っていない場合を並べた候補 (`listedMismatches` 系) は、言い換えを合っていないとする回数が `original` より増え、
    /// 端末内のモデルの安全の検査 (「May contain unsafe content」) で判定を返せない見本も出たため、`original` の文を変えずに逆か否定かだけを足す
    case contradictionCheck
    /// `listedMismatches` の指示の文に、同じ意味として合っているとする言い換えの例 (数字の書き方・「ほど」と「くらい」・丁寧な言い方と普通の言い方・同じ意味の別の語) を足す。
    /// 例の語は、判定の見本 (`judgementSamples`) の答えに無い語にする (見本の答えを書き写すと、見本での回数が実際より良く出るため)。
    /// 品質チェックで、`listedMismatches` は逆の意味を合っているとする回数を `original` より減らしたが、
    /// 「四十冊ほど」に対する「40冊くらい」のような言い換えを合っていないとする回数が増えたため
    case listedMismatchesWithSameMeaningExamples
    /// `listedMismatchesWithSameMeaningExamples` の指示の文で、`pointsBeforeVerdict` と同じく要点を書かせてから判定させる (`GeneratedJudgement`)。
    /// 品質チェックで、owner の画像の問いの逆の答えを毎回合っていないとしたのは `pointsBeforeVerdict` だけで、
    /// 言い換えを合っていないとする回数と安全の検査の失敗を減らしたのは言い換えの例を足した文だったため、2 つを合わせる
    case pointsBeforeVerdictWithSameMeaningExamples
    /// 要点を書かせてから判定する (`GeneratedParaphraseAwareJudgement`)。指示の文は、合っていない場合を「逆・否定」「関係が無い」「空」に絞り、
    /// 同じ内容とする言い換えの例 (表記・活用・丁寧さ、同じ意味の語や言い回し、数字の書き方) を並べる。例の語は、判定の見本の答えと模範の答えに無い語にする
    /// (`listedMismatchesWithSameMeaningExamples` と同じ理由)。
    /// 品質チェックで、`pointsBeforeVerdictWithSameMeaningExamples` は「要点を全部」の指示で、
    /// 「人の仕事の欠点に気づきやすく、自分が一番賢いと思い込みやすい」のような記述の言い換えを合っていないとし続けることがあったため
    case pointsBeforeVerdictWithParaphraseExamples

    /// 判定のモデルを呼ぶ前に、答えの形だけで合っていないと決める検査 (`answerFormMismatch`) を使うか。
    /// `original` は main の判定と比べる基準のため使わない。
    var checksAnswerFormBeforeModel: Bool {
        self != .original
    }
}

/// 配るビルドが使う、答えを判定するモデルへの指示の文の候補。
///
/// 選んだ理由は、品質チェックの判定の見本 (`judgementSamples`) での期待どおりの回数 (数は issue https://github.com/bannzai/doquiz/issues/182 の PR の本文)。
nonisolated let releasedJudgementPromptCandidate = JudgementPromptCandidate.pointsBeforeVerdictWithParaphraseExamples

/// 候補 `judgementPromptCandidate` の、答えを判定するモデルへの指示の文を返す。どのモデルでも同じ文を使う。
func judgementInstructions(judgementPromptCandidate: JudgementPromptCandidate) -> String {
    switch judgementPromptCandidate {
    case .original, .contradictionCheck:
        """
        あなたは、読書の理解を確かめる問いへの答えを判定する。
        利用者の答えが模範の答えと同じ意味なら true、違う意味なら false を返す。
        表記や言い回しの違いは、同じ意味として扱う。
        """
    case .listedMismatches, .pointsBeforeVerdict, .pointsBeforeVerdictWithoutQuestionText:
        """
        あなたは、読書の理解を確かめる問いへの利用者の答えを判定する。
        利用者の答えが、模範の答えの要点を全部、同じ向きで述べている時だけ true を返す。
        次のどれかに当たる時は false を返す。
        - 模範の答えと逆のことや、否定したことを述べている (例: 「残りやすい」に対して「残りにくい」「残らない」、「増える」に対して「減る」)
        - 模範の答えの要点の一部しか述べていない
        - 問いと関係の無いことを述べている
        - 空か、意味の無い文字の並び
        - 問いの文をそのまま写しただけで、答えを述べていない
        表記や言い回しが違っても、要点と向きが同じなら true を返す。
        """
    case .pointsBeforeVerdictWithParaphraseExamples:
        """
        あなたは、読書の理解を確かめる問いへの利用者の答えを判定する。
        利用者の答えが、模範の答えと同じ内容を述べていれば true を返す。言葉や表記が違うだけなら true を返す。
        次のような違いは、同じ内容として true を返す。
        - 表記・活用・丁寧さの違い (例: 「きれい」と「綺麗」と「キレイ」、「読みました」と「読んだ」、「話しました」と「はなした」)
        - 同じ意味の別の語や言い回し (例: 「重さ」と「重量」、「始める」と「開始する」、「誤解する」と「思い違いをする」)
        - 数字の書き方の違い (例: 「三十人」と「30人」)
        次のどれかに当たる時は false を返す。
        - 模範の答えと逆のことや、否定したことを述べている (例: 「増える」に対して「減る」「増えない」、「速い」に対して「遅い」、「AのほうがB」に対して「AではないほうがB」)
        - 問いと関係の無いことを述べている
        - 空か、意味の無い文字の並び
        """
    case .listedMismatchesWithSameMeaningExamples, .pointsBeforeVerdictWithSameMeaningExamples:
        judgementInstructions(judgementPromptCandidate: .listedMismatches) + "\n" + """
            次のような違いは、同じ意味として true を返す。
            - 数字の書き方の違い (例: 「三十人」と「30人」)
            - 「ほど」「くらい」「程度」「約」のような、おおよその量を表す語の違い
            - 丁寧な言い方と普通の言い方、ひらがなと漢字の違い (例: 「話しました」と「はなした」)
            - 同じ意味の別の語 (例: 「重さ」と「重量」、「書く力」と「文章の力」)
            """
    }
}

/// 答え `answerText` の形だけで、`question` に合っていないと決められるかを返す。決められない時は false (モデルで判定する)。
///
/// 空白を除いて模範の答えと同じ答えは、どの形でも決めない (句読点だけの「？」・数字だけの「111」が模範の答えの時に、合っている答えを合っていないとしないため)。
/// 合っていないと決めるのは次の 3 つ。どれも模範の答えと同じ意味になり得ず、端末内のモデルは品質チェックで合っていると判定することがあったため、モデルに頼らずに決める
/// (数は issue https://github.com/bannzai/doquiz/issues/182 の Pull Request の本文)。
/// - 空白を除くと、空か、2 文字以上の文の区切りの記号 (`sentencePunctuationCharacters`) だけ (「。。。」「？？？」)。ほかの記号 (「+」「○」「×」「%」「#」) と
///   1 文字の区切りの記号 (「.」「。」) は、模範の答えの「プラス」「正しい」「％」「ドット」「句点」と同じ意味になり得るため、モデルで判定する
///   (PR https://github.com/bannzai/doquiz/pull/184 の Codex のレビュー・代わりのレビュー・Fable のレビューで指摘された)。
///   2 文字以上でも「...」(模範の答え「スプレッド構文」) のように同じ意味になり得る答えは残り、合っていないとされる
/// - 空白を除くと、数字でも大文字でもない同じ 1 文字が 3 回以上並んでいるだけ (`isSingleCharacterRepetition`。「あああああ」「ｗｗｗｗｗ」)。
///   数字を除くのは、「111」「000」のような数の答えがあり得るため。大文字を除くのは、「DDD」「AAA」「III」のような略語の答えがあり得るため
///   (Fable のレビューで指摘された。小文字の「www」は略語でも合っていないとされる)。模範の答えも同じ 1 文字の 3 回以上の並び (「ははは」) の時は決めない
///   (「ハハハ」のような表記の違いを、モデルに渡す前に合っていないとしないため。PR https://github.com/bannzai/doquiz/pull/184 の代わりのレビューで指摘された)
/// - 空白を除くと、問いの文と同じ (問いの文をそのまま写した答え)
func answerFormMismatch(question: Question, answerText: String) -> Bool {
    let comparedAnswerText = answerText.filter { !$0.isWhitespace }
    let comparedModelAnswerText = question.modelAnswer.filter { !$0.isWhitespace }
    return comparedAnswerText != comparedModelAnswerText
        && (comparedAnswerText.isEmpty || (comparedAnswerText.count >= 2 && comparedAnswerText.allSatisfy { sentencePunctuationCharacters.contains($0) })
            || (isSingleCharacterRepetition(text: comparedAnswerText) && !comparedAnswerText.allSatisfy { $0.isNumber || $0.isUppercase }
                && !isSingleCharacterRepetition(text: comparedModelAnswerText))
            || comparedAnswerText == question.text.filter { !$0.isWhitespace })
}

/// 答えの形の検査 (`answerFormMismatch`) で、これだけでできた答えを意味の無い答えとする、文の区切りと括弧の記号。
/// 品質チェックの判定の見本の「。。。」「？？？」の形の、文の区切りと括弧の記号を並べる (1 文字の答えは模範の答えと同じ意味になり得るため、形で決めるのは 2 文字以上の時だけ)。
private let sentencePunctuationCharacters: Set<Character> = ["。", "、", "．", "，", ".", ",", "・", "…", "‥", "？", "?", "！", "!", "「", "」", "『", "』", "（", "）", "(", ")"]

/// `text` が同じ 1 文字の 3 回以上の並びかを返す。3 回にしたのは、2 文字の答え (「いい」) と 1 文字の模範の答え (「猫」) を並びと見なさないため。
private func isSingleCharacterRepetition(text: String) -> Bool {
    text.count >= 3 && Set(text).count == 1
}

/// 穴埋めか記述の `question` への答え `answerText` の判定を、候補 `judgementPromptCandidate` の形でモデルに頼む文を返す。
///
/// 問いの文 (候補が `pointsBeforeVerdictWithoutQuestionText` の時は入れない)・模範の答え・根拠の引用・利用者の答えを、この順に 1 行ずつ入れる。
func makeJudgementPrompt(question: Question, answerText: String, judgementPromptCandidate: JudgementPromptCandidate) -> String {
    ([
        judgementPromptCandidate == .pointsBeforeVerdictWithoutQuestionText ? nil : "問い: \(question.text)",
        "模範の答え: \(question.modelAnswer)",
        "根拠の本文: \(question.evidenceQuote)",
        "利用者の答え: \(answerText)",
    ] as [String?])
    .compactMap { $0 }
    .joined(separator: "\n")
}
