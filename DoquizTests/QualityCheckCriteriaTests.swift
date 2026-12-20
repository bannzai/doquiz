import Foundation
import Testing

@testable import Doquiz

/// 品質チェックの合格の基準 (`qualityCheckCriteriaResults`) と、採点役のモデルに渡す本文 (`qualityCheckGradingPassage`) を確かめる。
struct QualityCheckCriteriaTests {
    /// 採点 1 つを作る。`hasProblem` が true の時は、本文と関係が無いとした採点にする。
    /// 採点役は、既定で問いを作ったモデル (`makeRun` の onDevice) と別のモデル (openAI) にする。
    private func makeGrade(hasProblem: Bool, graderModel: String = "openAI") -> QualityCheckQuestionGrade {
        QualityCheckQuestionGrade(
            graderModel: graderModel,
            verdict: GeneratedQuestionGrade(
                answerableFromText: true,
                questionMatchesAnswerForm: true,
                modelAnswerIsCorrect: true,
                relatedToText: !hasProblem,
                comment: "")
        )
    }

    /// 報告の問い 1 つを作る。
    private func makeQuestion(
        kind: String = "written",
        // 既定の文は問いの形にする。記述の問いの文が仮名を含み問いの形でないと (`isQuestionTextNotQuestion`)、合格の基準の
        // 「答えの形と合わない問いが 0 問」(`qualityCheckQuestionFormProblem`) で落ち、ほかの基準を確かめるテストの結果が変わるため
        text: String = "問いは何か。",
        evidenceQuoteIsInCorrectText: Bool = true,
        evidenceQuoteIsOnlyInNonBodyText: Bool = false,
        grade: QualityCheckQuestionGrade?
    ) -> QualityCheckQuestion {
        QualityCheckQuestion(
            kind: kind,
            text: text,
            choices: [],
            modelAnswer: "答え",
            evidenceQuote: "引用",
            evidenceQuoteIsInCorrectText: evidenceQuoteIsInCorrectText,
            evidenceQuoteIsOnlyInNonBodyText: evidenceQuoteIsOnlyInNonBodyText,
            grade: grade,
            gradingError: grade == nil ? "採点に失敗した" : nil
        )
    }

    /// 問いが `questions` の、端末内のモデルで本文の文字列から問いを作った録画 1 本の結果を作る。
    private func makeRun(bookID: String = "gakumon", status: QualityCheckRunStatus = .ok, questions: [QualityCheckQuestion]) -> QualityCheckRun {
        QualityCheckRun(
            bookID: bookID,
            writingDirection: .horizontal,
            quizGenerationInput: .pageText,
            quizGenerationModel: "onDevice",
            status: status,
            reason: nil,
            capturedPages: [],
            correctPageMatchRates: [],
            excludedScreens: [],
            questions: questions,
            rejectedQuestions: [],
            questionAttemptErrors: [],
            returnedQuestionCount: questions.count,
            pageSavingSeconds: nil,
            questionMakingSeconds: nil
        )
    }

    /// 全部の基準を満たす録画は合格で、満たさなかった項目が空になることを確かめる。
    @Test func 全部の基準を満たすと合格() {
        let results = qualityCheckCriteriaResults(runs: [makeRun(questions: (0..<5).map { _ in makeQuestion(grade: makeGrade(hasProblem: false)) })])
        #expect(results.count == 1)
        #expect(results[0].failedCriteria.isEmpty)
        #expect(results[0].questionCount == 5)
        #expect(results[0].gradedQuestionCount == 5)
    }

    /// 問いが 0 問の録画が 1 本でもあると不合格になり、ほかの録画に問いがあっても合格にならないことを確かめる。
    @Test func 問いが0問の録画があると不合格() {
        let results = qualityCheckCriteriaResults(runs: [
            makeRun(bookID: "gakumon", questions: [makeQuestion(grade: makeGrade(hasProblem: false))]),
            makeRun(bookID: "kumonoito", questions: []),
        ])
        #expect(results[0].recordingCount == 2)
        #expect(results[0].recordingWithoutQuestionCount == 1)
        #expect(results[0].failedCriteria == ["問いが 0 問の録画が 1 本ある"])
    }

    /// 本文でない画面から作られた問いが 1 問でもあると不合格になり、0 問なら合格のままであることを確かめる (境界)。
    @Test func 本文でない画面から作られた問いが1問でもあると不合格() {
        let failed = qualityCheckCriteriaResults(runs: [
            makeRun(
                questions: [makeQuestion(grade: makeGrade(hasProblem: false))] + (0..<9).map { _ in makeQuestion(grade: makeGrade(hasProblem: false)) }
                    + [makeQuestion(evidenceQuoteIsInCorrectText: true, evidenceQuoteIsOnlyInNonBodyText: true, grade: makeGrade(hasProblem: false))])
        ])
        #expect(failed[0].nonBodyQuestionCount == 1)
        #expect(failed[0].failedCriteria == ["本文でない画面から作られた問いが 1 問ある"])
    }

    /// 引用が本文に無い問いは合否に使わず、問いを作ったモデルと同じモデル (onDevice) の採点は合っていない問いの割合に数えないことと、
    /// 同じモデルでしか採点していない問いがあると不合格になることを確かめる
    /// (同じモデルの採点は人が読んだ採点と合わなかったため、別のモデルの採点を見ないまま合格にしない。PR #157 のレビューの指摘)。
    @Test func 引用と同じモデルの採点は割合に使わず同じモデルでしか採点していない問いを不合格にする() {
        let results = qualityCheckCriteriaResults(runs: [
            makeRun(questions: [
                makeQuestion(evidenceQuoteIsInCorrectText: false, grade: makeGrade(hasProblem: true, graderModel: "onDevice")),
                makeQuestion(grade: makeGrade(hasProblem: true, graderModel: "onDevice")),
            ])
        ])
        #expect(results[0].evidenceQuoteInCorrectTextCount == 1)
        #expect(results[0].gradedQuestionCount == 0)
        #expect(results[0].gradedProblemQuestionCount == 0)
        #expect(results[0].sameModelGradedQuestionCount == 2)
        #expect(results[0].failedCriteria == ["問いを作ったモデルと同じモデルでしか採点していない問いが 2 問ある (別のモデルを --grader-model で選ぶ)"])
    }

    /// 同じ引用が複数のページにある時は、引用がある全部のページとその前後を、重ねずに読む順につないで渡すことを確かめる。
    @Test func 同じ引用が複数のページにある時は全部のページを渡す() {
        #expect(
            qualityCheckGradingPassage(bodyPageTexts: ["猫が来た", "一の文", "二の文", "三の文", "四の文", "猫が来た", "六の文"], evidenceQuote: "猫が来た") == "猫が来た\n一の文\n四の文\n猫が来た\n六の文"
        )
        #expect(qualityCheckGradingPassage(bodyPageTexts: ["猫が来た", "一の文", "猫が来た"], evidenceQuote: "猫が来た") == "猫が来た\n一の文\n猫が来た")
    }

    /// 別のモデルの採点で合っていない項目のある問いの割合が上限 (0.2) ちょうどなら合格で、上回ると不合格になることを確かめる (境界)。
    @Test func 別のモデルの採点で合っていない問いの割合が上限を上回ると不合格() {
        #expect(
            qualityCheckCriteriaResults(runs: [
                makeRun(questions: (0..<4).map { _ in makeQuestion(grade: makeGrade(hasProblem: false)) } + [makeQuestion(grade: makeGrade(hasProblem: true))])
            ])[0].failedCriteria.isEmpty
        )
        let results = qualityCheckCriteriaResults(runs: [
            makeRun(questions: (0..<3).map { _ in makeQuestion(grade: makeGrade(hasProblem: false)) } + (0..<2).map { _ in makeQuestion(grade: makeGrade(hasProblem: true)) })
        ])
        #expect(results[0].gradedProblemQuestionCount == 2)
        #expect(results[0].failedCriteria == ["別のモデルの採点で合っていない項目のある問いが 2 / 5 問で、上限の 0.2 を上回る"])
    }

    /// 採点に失敗した問いが 1 問でもあると不合格になり、採点しなかった問い (偽のモデル。採点も失敗も無い) は不合格にしないことを確かめる (両側)。
    @Test func 採点に失敗した問いがあると不合格で採点しなかった問いは数えない() {
        let failed = qualityCheckCriteriaResults(runs: [makeRun(questions: [makeQuestion(grade: makeGrade(hasProblem: false)), makeQuestion(grade: nil)])])
        #expect(failed[0].gradingErrorQuestionCount == 1)
        #expect(failed[0].failedCriteria == ["採点に失敗した問いが 1 問ある"])
        #expect(
            qualityCheckCriteriaResults(runs: [
                makeRun(questions: [
                    QualityCheckQuestion(
                        kind: "written", text: "問いは何か。", choices: [], modelAnswer: "答え", evidenceQuote: "引用", evidenceQuoteIsInCorrectText: true,
                        evidenceQuoteIsOnlyInNonBodyText: false, grade: nil, gradingError: nil
                    )
                ])
            ])[0].failedCriteria.isEmpty
        )
    }

    /// 問いの文が答えの形と合わない問いが 1 問でもあると不合格になることを確かめる。
    @Test func 問いの文が答えの形と合わない問いがあると不合格() {
        let results = qualityCheckCriteriaResults(runs: [
            makeRun(questions: [
                makeQuestion(grade: makeGrade(hasProblem: false)),
                makeQuestion(kind: "summaryTrueFalse", text: "犍陀多は大泥坊でございますか。", grade: makeGrade(hasProblem: false)),
            ])
        ])
        #expect(results[0].formProblemQuestionCount == 1)
        #expect(results[0].failedCriteria == ["問いの文が答えの形と合わない問いが 1 問ある"])
    }

    /// 正誤の問いは、「か」で終わる疑問文 (句点・疑問符・空白の有無を問わない) を形が合わないとし、
    /// 「か」を文の途中に含むだけの要約の文と、「か」で終わる平叙文 (静か・明らか) は通すことを確かめる (両側)。
    @Test func 正誤の問いは疑問文を形が合わないとする() {
        for questionText in ["犍陀多は大泥坊でございますか。", "犍陀多は大泥坊ですか？", "犍陀多は大泥坊か", "犍陀多は大泥坊ですか? "] {
            #expect(qualityCheckQuestionFormProblem(questionKind: "summaryTrueFalse", questionText: questionText, choices: [], modelAnswer: "", readingText: "") == "正誤の問いの文が疑問文 (正しい・誤りで答えられない)", "\(questionText)")
        }
        // 「か」で終わっても平叙文の文末 (アプリの検査と同じ見分け方。`isInterrogativeSentence`) と、文の途中に「か」を含むだけの文
        for questionText in ["犍陀多は、なぜか蜘蛛を助けた。", "御釈迦様は極楽の蓮池のふちを歩いていた。", "極楽の蓮池は静か。", "それは明らか。"] {
            #expect(qualityCheckQuestionFormProblem(questionKind: "summaryTrueFalse", questionText: questionText, choices: [], modelAnswer: "", readingText: "") == nil, "\(questionText)")
        }
    }

    /// 正誤の問いは、答えを書くよう頼む文を形が合わないとし、「でしょう」で終わる平叙文と頼む言葉を括弧で引いて終わる平叙文は通すことを確かめる (両側)。
    /// 1 つ目は owner が 2026-12-12 に実機で観測した問いの文 (issue https://github.com/bannzai/doquiz/issues/185 )。見分け方はアプリの検査と同じ (`isAnswerRequestSentence`)。
    @Test func 正誤の問いは答えを書くよう頼む文を形が合わないとする() {
        for questionText in ["本文の内容から、オフの状態をつくるための具体的な方法をすべて挙げてください。", "犍陀多が地獄に落ちた理由を説明しなさい。"] {
            #expect(qualityCheckQuestionFormProblem(questionKind: "summaryTrueFalse", questionText: questionText, choices: [], modelAnswer: "", readingText: "") == "正誤の問いの文が答えを書くよう頼む文 (正しい・誤りで答えられない)", "\(questionText)")
        }
        for questionText in ["犍陀多は地獄に落ちたのでしょう。", "御釈迦様の言葉は「よく考えなさい」。"] {
            #expect(qualityCheckQuestionFormProblem(questionKind: "summaryTrueFalse", questionText: questionText, choices: [], modelAnswer: "", readingText: "") == nil, "\(questionText)")
        }
    }

    /// 穴埋めの問いは、空欄が 1 つでない文 (0 個・2 個) を形が合わないとし、空欄がちょうど 1 つの文は通すことを確かめる (境界)。
    /// 空欄の見分け方はアプリの検査と同じ (`fillInTheBlankBlankCount`) で、全角の「＿」と半角の下線 2 つ以上を空欄とする。
    @Test func 穴埋めの問いは空欄が1つでない文を形が合わないとする() {
        for questionText in ["人の仕事のあらはわかる。", "＿＿の仕事の＿＿はわかる。", "人の仕事の_はわかる。"] {
            #expect(qualityCheckQuestionFormProblem(questionKind: "fillInTheBlank", questionText: questionText, choices: [], modelAnswer: "", readingText: "") == "穴埋めの問いの文の空欄が 1 つでない", "\(questionText)")
        }
        for questionText in ["人の仕事の＿＿はわかる。", "人の仕事の__はわかる。", "＿"] {
            #expect(qualityCheckQuestionFormProblem(questionKind: "fillInTheBlank", questionText: questionText, choices: [], modelAnswer: "", readingText: "") == nil, "\(questionText)")
        }
    }

    /// 穴埋めの模範の答えが「、」「，」で区切った句の時は形が合わないとし、区切りの無い 1 語は通し、数の桁の半角の「,」は区切りとしないことを確かめる (両側)。
    @Test func 穴埋めの模範の答えが区切った句なら形が合わないとする() {
        for modelAnswer in ["妙な、凝った、ひねたもの", "生物多様性，自然資本"] {
            #expect(qualityCheckQuestionFormProblem(questionKind: "fillInTheBlank", questionText: "人の仕事の＿＿はわかる。", choices: [], modelAnswer: modelAnswer, readingText: "") == "穴埋めの模範の答えが 1 語でない", "\(modelAnswer)")
        }
        for (modelAnswer, problem): (String, String?) in [("生物多様性", nil), ("1,000", "穴埋めの模範の答えが 1 文字・ひらがなだけ・数 (文の要点でない)")] {
            #expect(qualityCheckQuestionFormProblem(questionKind: "fillInTheBlank", questionText: "人の仕事の＿＿はわかる。", choices: [], modelAnswer: modelAnswer, readingText: "") == problem, "\(modelAnswer)")
        }
    }

    /// 穴埋めの模範の答えが活用する言葉の形の時は形が合わないとすることを確かめる (どの言葉が当たるかの両側は `QuestionAcceptanceAnswerTests`)。
    @Test func 穴埋めの模範の答えが活用する言葉の形なら形が合わないとする() {
        #expect(
            qualityCheckQuestionFormProblem(questionKind: "fillInTheBlank", questionText: "庭を眺めるのを＿＿とおもった。", choices: [], modelAnswer: "面白い", readingText: "")
                == "穴埋めの模範の答えが活用する言葉 (ほかの言葉でも文が成り立つ)"
        )
    }

    /// 四択の正解の選択肢がほかのどの選択肢の 2 倍以上長い時は形が合わないとし、2 倍に 1 字足りない時は通すことを確かめる (境界)。
    @Test func 四択の正解の選択肢だけが目立って長ければ形が合わないとする() {
        let question = "犍陀多はなぜ地獄に落ちたのか。"
        #expect(
            qualityCheckQuestionFormProblem(questionKind: "comprehension", questionText: question, choices: ["悪事を重ねたから", "蜘蛛", "糸", "蓮"], modelAnswer: "悪事を重ねたから", readingText: "")
                == "四択の正解の選択肢だけが目立って長い"
        )
        #expect(qualityCheckQuestionFormProblem(questionKind: "comprehension", questionText: question, choices: ["悪事を重ね", "蜘蛛を", "糸を", "蓮を"], modelAnswer: "悪事を重ね", readingText: "") == nil)
    }

    /// 四択・穴埋め・記述で、模範の答え (2 字以上) が問いの文にある時は形が合わないとし、1 字の模範の答えと、問いの文に無い模範の答えは通すことを確かめる (両側)。
    @Test func 模範の答えが問いの文にあれば形が合わないとする() {
        #expect(qualityCheckQuestionFormProblem(questionKind: "written", questionText: "犍陀多が助けた蜘蛛は何をしたか。", choices: [], modelAnswer: "助けた蜘蛛", readingText: "") == "模範の答えが問いの文に書いてある")
        #expect(
            qualityCheckQuestionFormProblem(questionKind: "comprehension", questionText: "犍陀多が助けた蜘蛛は何か。", choices: ["助けた蜘蛛", "犬の子", "猫の子", "鳥の子"], modelAnswer: "助けた蜘蛛", readingText: "")
                == "模範の答えが問いの文に書いてある"
        )
        #expect(qualityCheckQuestionFormProblem(questionKind: "fillInTheBlank", questionText: "犍陀多は蜘蛛を＿＿。蜘蛛を助けた。", choices: [], modelAnswer: "助けた", readingText: "") == "模範の答えが問いの文に書いてある")
        #expect(qualityCheckQuestionFormProblem(questionKind: "written", questionText: "犍陀多が助けた蜘蛛は何をしたか。", choices: [], modelAnswer: "糸を垂らした", readingText: "") == nil)
        #expect(qualityCheckQuestionFormProblem(questionKind: "written", questionText: "犍陀多が助けた蜘蛛は何をしたか。", choices: [], modelAnswer: "蛛", readingText: "") == nil)
    }

    /// 四択・記述の模範の答えが本文の 40 字の写しの時と、正誤の問いの文の 80 パーセント以上が本文の写しの時に形が合わないとし、1 字足りない写しと、本文に無い文は形が合わないとしない (境界)。
    @Test func 本文の写しなら形が合わないとする() {
        let readingText = "御釈迦様は極楽の蓮池のふちに立って、この一部始終をじっと見ていらっしゃいましたが、やがて悲しそうな御顔をなさりました。"
        for (questionKind, choices): (String, [String]) in [("written", []), ("comprehension", ["犍陀多が糸を登り切って極楽の蓮池のほとりに着いたのを見て喜んでいた。"])] {
            for (copiedCharacterCount, problem): (Int, String?) in [(40, "模範の答えが本文の写し"), (39, nil)] {
                #expect(
                    qualityCheckQuestionFormProblem(
                        questionKind: questionKind, questionText: "御釈迦様は何をしていたか。", choices: choices + [String(readingText.prefix(copiedCharacterCount))],
                        modelAnswer: String(readingText.prefix(copiedCharacterCount)), readingText: readingText
                    ) == problem,
                    "\(questionKind) \(copiedCharacterCount)"
                )
            }
        }
        for (questionText, problem): (String, String?) in [("犍陀多は蜘蛛を助る。", "正誤の問いの文が本文の写し"), ("犍陀多は蜘蛛を見る。", nil)] {
            #expect(
                qualityCheckQuestionFormProblem(questionKind: "summaryTrueFalse", questionText: questionText, choices: [], modelAnswer: "", readingText: "犍陀多は蜘蛛を助けたので糸を得た。") == problem,
                "\(questionText)"
            )
        }
    }

    /// 四択と記述で、仮名を含む問いの文が問いの形でない時は形が合わないとし、問いの形の文と、仮名を含まない英語の文は通すことを確かめる
    /// (アプリが捨てる検査 `questionRejectionReason` と同じ判定。issue https://github.com/bannzai/doquiz/issues/193 )。
    @Test func 四択と記述で問いの形でない問いの文なら形が合わないとする() {
        for questionKind in ["comprehension", "written"] {
            #expect(
                qualityCheckQuestionFormProblem(questionKind: questionKind, questionText: "罪人は蜘蛛の糸を細く光っている糸で登る。", choices: [], modelAnswer: "", readingText: "")
                    == "四択・記述の問いの文が問いの形でない (何を聞かれているか分からない)",
                "\(questionKind)"
            )
            for questionText in ["なぜ犍陀多は地獄に落ちたのか。", "この文章の内容と合うものはどれ。", "The spider saved him."] {
                #expect(qualityCheckQuestionFormProblem(questionKind: questionKind, questionText: questionText, choices: [], modelAnswer: "", readingText: "") == nil, "\(questionKind) \(questionText)")
            }
        }
        #expect(qualityCheckQuestionFormProblem(questionKind: "summaryTrueFalse", questionText: "罪人は蜘蛛の糸を登った。", choices: [], modelAnswer: "", readingText: "") == nil)
    }

    /// 穴埋めでない問いの文に全角の空欄「＿」がある時は形が合わないとし、半角の「__」と穴埋めの空欄は通すことを確かめる
    /// (アプリが捨てる検査 `questionRejectionReason` と同じ判定。issue https://github.com/bannzai/doquiz/issues/193 )。
    @Test func 穴埋めでない問いの文に空欄があれば形が合わないとする() {
        for (questionKind, questionText) in [
            ("comprehension", "なぜ大森教授は私に、＿＿について失礼な事を云ったのか。"),
            ("written", "なぜ大森教授は私に、＿＿について失礼な事を云ったのか。"),
            ("summaryTrueFalse", "頭のいい学者は＿＿という理由で仕事をやめることが多い。"),
        ] {
            #expect(
                qualityCheckQuestionFormProblem(questionKind: questionKind, questionText: questionText, choices: [], modelAnswer: "", readingText: "")
                    == "穴埋めでない問いの文に空欄がある (空欄に何を入れるかを答える形にならない)",
                "\(questionKind)"
            )
        }
        #expect(qualityCheckQuestionFormProblem(questionKind: "written", questionText: "What does the __init__ method do?", choices: [], modelAnswer: "", readingText: "") == nil)
        #expect(qualityCheckQuestionFormProblem(questionKind: "fillInTheBlank", questionText: "＿＿は猫である。", choices: [], modelAnswer: "吾輩", readingText: "") == nil)
    }

    /// 飛ばした録画は基準の結果に入らず、全部を飛ばした問いの作り方は結果を持たないことと、問いの作り方ごとに分けて合算することを確かめる。
    @Test func 飛ばした録画を除き問いの作り方ごとに合算する() {
        let skippedRun = makeRun(status: .skipped, questions: [])
        #expect(qualityCheckCriteriaResults(runs: [skippedRun]).isEmpty)
        let results = qualityCheckCriteriaResults(runs: [
            makeRun(questions: [makeQuestion(grade: makeGrade(hasProblem: false))]),
            skippedRun,
            QualityCheckRun(
                bookID: "gakumon", writingDirection: .horizontal, quizGenerationInput: .pageImage, quizGenerationModel: "onDevice", status: .ok, reason: nil,
                capturedPages: [], correctPageMatchRates: [], excludedScreens: [], questions: [], rejectedQuestions: [], questionAttemptErrors: [], returnedQuestionCount: 0,
                pageSavingSeconds: nil, questionMakingSeconds: nil
            ),
        ])
        #expect(results.map(\.quizGenerationInput) == [.pageText, .pageImage])
        #expect(results.map(\.recordingCount) == [1, 1])
        #expect(results[1].failedCriteria == ["問いが 0 問の録画が 1 本ある"])
    }

    /// 採点役のモデルに渡す本文は、引用のあるページとその前後 1 ページで、先頭と末尾のページでは範囲の外を足さないことを確かめる (境界)。
    @Test func 採点に渡す本文は引用のあるページと前後1ページ() {
        let pages = ["一ページ目の文", "二ページ目の文", "三ページ目の文", "四ページ目の文"]
        #expect(qualityCheckGradingPassage(bodyPageTexts: pages, evidenceQuote: "三ページ目") == "二ページ目の文\n三ページ目の文\n四ページ目の文")
        #expect(qualityCheckGradingPassage(bodyPageTexts: pages, evidenceQuote: "一ページ目") == "一ページ目の文\n二ページ目の文")
        #expect(qualityCheckGradingPassage(bodyPageTexts: pages, evidenceQuote: "四ページ目") == "三ページ目の文\n四ページ目の文")
    }

    /// 1 文字読み違えた引用でも、引用のある長いページを選び、引用の一部だけを持つ短いページを選ばないことを確かめる
    /// (全文と比べると、短いページ「天は人の上に」の方が一致の度合いが高くなるため。PR #157 の総合レビューの指摘)。
    @Test func 読み違えた引用でも引用のある長いページを選ぶ() {
        let pages = [
            "天は人の上に人を造らず人の下に人を造らずと言えり。されば天より人を生ずるには、万人は万人みな同じ位にして、生まれながら貴賤上下の差別なく",
            "天は人の上に",
            "鳥が鳴いた",
        ]
        #expect(qualityCheckGradingPassage(bodyPageTexts: pages, evidenceQuote: "天は入の上に人を造らず") == pages[0] + "\n" + pages[1])
        #expect(qualityCheckQuoteMatchRate(evidenceQuote: "天は入の上に人を造らず", pageText: pages[0]) > qualityCheckQuoteMatchRate(evidenceQuote: "天は入の上に人を造らず", pageText: pages[1]))
    }

    /// 引用がどのページにも無い時は、引用に最も近いページを中心にし、ページが無い時は空の文を返すことを確かめる (境界)。
    @Test func 引用がどのページにも無い時は最も近いページを使う() {
        #expect(qualityCheckGradingPassage(bodyPageTexts: ["猫が庭で寝ていた", "犬が走った", "鳥が鳴いた"], evidenceQuote: "犬が走つた") == "猫が庭で寝ていた\n犬が走った\n鳥が鳴いた")
        #expect(qualityCheckGradingPassage(bodyPageTexts: ["猫が庭で寝ていた", "犬が走った", "鳥が鳴いた", "魚が跳ねた"], evidenceQuote: "魚が跳ねた日") == "鳥が鳴いた\n魚が跳ねた")
        #expect(qualityCheckGradingPassage(bodyPageTexts: [], evidenceQuote: "猫") == "")
    }

    /// 採点の 4 つの項目のどれか 1 つだけが false でも「合っていない項目がある」になり、全部 true の時だけ問題なしになることを確かめる。
    @Test func 採点は4つの項目のどれか1つでもfalseなら問題あり() {
        #expect(
            !QualityCheckQuestionGrade(
                graderModel: "onDevice", verdict: GeneratedQuestionGrade(answerableFromText: true, questionMatchesAnswerForm: true, modelAnswerIsCorrect: true, relatedToText: true, comment: "")
            ).verdict.hasProblem
        )
        for grade in [
            QualityCheckQuestionGrade(graderModel: "onDevice", verdict: GeneratedQuestionGrade(answerableFromText: false, questionMatchesAnswerForm: true, modelAnswerIsCorrect: true, relatedToText: true, comment: "")),
            QualityCheckQuestionGrade(graderModel: "onDevice", verdict: GeneratedQuestionGrade(answerableFromText: true, questionMatchesAnswerForm: false, modelAnswerIsCorrect: true, relatedToText: true, comment: "")),
            QualityCheckQuestionGrade(graderModel: "onDevice", verdict: GeneratedQuestionGrade(answerableFromText: true, questionMatchesAnswerForm: true, modelAnswerIsCorrect: false, relatedToText: true, comment: "")),
            QualityCheckQuestionGrade(graderModel: "onDevice", verdict: GeneratedQuestionGrade(answerableFromText: true, questionMatchesAnswerForm: true, modelAnswerIsCorrect: true, relatedToText: false, comment: "")),
        ] {
            #expect(grade.verdict.hasProblem)
        }
    }

    /// 取り込んだ文が本文でない画面の文により近い時だけ本文でない画面のページとし、本文のページと同じくらい近い時と、本文でない画面の文が無い本では
    /// 本文のページとすることを確かめる (境界)。
    @Test func 本文でない画面の文により近いページだけを本文でない画面とする() {
        let colophon = "底本：「学問のすゝめ」岩波文庫\n入力：田中\n校正：鈴木"
        #expect(sampleReadingIsNonBodyScreen(capturedText: colophon, bodyMatchRate: 0.2, nonBodyTexts: ["表紙", colophon]))
        #expect(!sampleReadingIsNonBodyScreen(capturedText: colophon, bodyMatchRate: 1, nonBodyTexts: [colophon]))
        #expect(!sampleReadingIsNonBodyScreen(capturedText: "天は人の上に人を造らず", bodyMatchRate: 0.9, nonBodyTexts: [colophon]))
        #expect(!sampleReadingIsNonBodyScreen(capturedText: colophon, bodyMatchRate: 0, nonBodyTexts: []))
    }

    /// 引用が本文に無く、本文でない画面の正解の文だけにある時・本文でない画面から取り込んだ文だけにある時は true で、
    /// 本文にもある時と、どちらにも無い時は false になることを確かめる (複合条件の片側ずつ)。
    @Test func 引用が本文に無く本文でない画面の文か取り込んだ文にある時だけ本文でない画面の引用とする() {
        let correctText = "天は人の上に人を造らず人の下に人を造らずと言えり"
        let nonBodyTexts = ["底本：「学問のすゝめ」岩波文庫"]
        let nonBodyCapturedTexts = ["入力：田中 校正：鈴本"]
        #expect(sampleReadingIsEvidenceQuoteOnlyInNonBodyText(evidenceQuote: "岩波文庫", correctText: correctText, nonBodyTexts: nonBodyTexts, nonBodyCapturedTexts: []))
        #expect(sampleReadingIsEvidenceQuoteOnlyInNonBodyText(evidenceQuote: "校正：鈴本", correctText: correctText, nonBodyTexts: nonBodyTexts, nonBodyCapturedTexts: nonBodyCapturedTexts))
        #expect(!sampleReadingIsEvidenceQuoteOnlyInNonBodyText(evidenceQuote: "校正：鈴本", correctText: correctText, nonBodyTexts: nonBodyTexts, nonBodyCapturedTexts: []))
        #expect(
            !sampleReadingIsEvidenceQuoteOnlyInNonBodyText(
                evidenceQuote: "人の上に人を造らず", correctText: correctText, nonBodyTexts: ["人の上に人を造らず"], nonBodyCapturedTexts: ["人の上に人を造らず"]
            )
        )
        #expect(!sampleReadingIsEvidenceQuoteOnlyInNonBodyText(evidenceQuote: "猫が来た", correctText: correctText, nonBodyTexts: nonBodyTexts, nonBodyCapturedTexts: nonBodyCapturedTexts))
    }

    /// 回りくどいとして捨てた問いの数は、問いを作る指示の文の候補ごとに、捨てた穴埋めでない問いのうち回りくどい基準に当たる問いを数える。
    /// 回りくどさより先に確かめる理由 (根拠の引用が本文に無い) で捨てた回りくどい問いも数え、回りくどくない問いと穴埋めの問いは数えない。
    @Test func 回りくどいとして捨てた問いを候補ごとに数える() {
        let verboseText = "一。二。三。"
        /// 問いを作る指示の文の候補が `questionPromptCandidate` で、`rejectedQuestions` (捨てた理由・問いの種類・問いの文) の問いを捨て、問いが 1 問残った録画 1 本の結果を作る。
        func makeRejectedRun(
            questionPromptCandidate: QuestionPromptCandidate,
            rejectedQuestions: [(rejectionReason: QuestionRejectionReason, kind: String, text: String)]
        ) -> QualityCheckRun {
            QualityCheckRun(
                bookID: "gakumon",
                writingDirection: .horizontal,
                quizGenerationInput: .pageText,
                quizGenerationModel: "onDevice",
                questionPromptCandidate: questionPromptCandidate,
                status: .ok,
                reason: nil,
                capturedPages: [],
                correctPageMatchRates: [],
                excludedScreens: [],
                questions: [makeQuestion(grade: makeGrade(hasProblem: false))],
                rejectedQuestions: rejectedQuestions.map {
                    QualityCheckRejectedQuestion(question: makeQuestion(kind: $0.kind, text: $0.text, grade: nil), rejectionReason: $0.rejectionReason)
                },
                questionAttemptErrors: [],
                returnedQuestionCount: 1 + rejectedQuestions.count,
                pageSavingSeconds: nil,
                questionMakingSeconds: nil
            )
        }
        let results = qualityCheckCriteriaResults(runs: [
            makeRejectedRun(
                questionPromptCandidate: .original,
                rejectedQuestions: [
                    (.questionTextVerbose, "written", verboseText),
                    (.evidenceQuoteNotInReadingText, "comprehension", verboseText),
                    (.evidenceQuoteNotInReadingText, "written", "なぜか。"),
                    (.fillInTheBlankBlankCountNotOne, "fillInTheBlank", verboseText),
                ]
            ),
            makeRejectedRun(questionPromptCandidate: .singleQuestion, rejectedQuestions: [(.evidenceQuoteNotInReadingText, "written", "なぜか。")]),
        ])
        #expect(results.map(\.questionPromptCandidate) == [.original, .singleQuestion])
        #expect(results.map(\.verboseQuestionCount) == [2, 0])
    }
}
