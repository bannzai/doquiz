import Foundation
import Testing

@testable import Doquiz

/// 品質チェックの報告の組み立て (`qualityCheckRun`・`skippedQualityCheckRun`・`qualityCheckReportJSON`・`qualityCheckReportText`) を確かめる。
struct QualityCheckReportTests {
    /// 足したページ 1 つ・問い 1 つを持ち、問いの段の失敗が `questionMakingError`、検査で捨てた問いが `rejectedQuestionChecks`、
    /// 問い 1 問の失敗が `questionAttemptErrors`、モデルが返した問いの数が `returnedQuestionCount` の、通しの結果を返す。
    /// `returnedQuestionCount` を渡さない時は、作った問いと捨てた問いの合計にする。除いた画面は `excludedScreens`。
    private func pipelineResult(
        questionMakingError: (any Error)?,
        // 既定は除いた画面が無いこと: 除いた画面を確かめないテストが、渡さずに済むようにするため。
        excludedScreens: [ExcludedCapturedScreen] = [],
        rejectedQuestionChecks: [(question: Question, rejectionReason: QuestionRejectionReason, evidenceQuoteIsInCorrectText: Bool, evidenceQuoteIsOnlyInNonBodyText: Bool)] = [],
        questionAttemptErrors: [any Error] = [],
        returnedQuestionCount: Int? = nil
    ) -> SampleReadingPipelineResult {
        SampleReadingPipelineResult(
            capturedPageMatches: [
                (CapturedPage(id: UUID(), capturedDateTime: .now, text: "一ページ目の本文", readingSession: nil), 0, 0.875, false)
            ],
            correctPageMatchRates: [0.875, 0],
            excludedScreens: excludedScreens,
            questionEvidenceChecks: questionMakingError == nil
                ? [
                    (
                        Question(
                            id: UUID(),
                            createdDateTime: .now,
                            kind: .comprehension,
                            text: "誰が来たか",
                            choices: ["猫", "犬"],
                            modelAnswer: "猫",
                            evidenceQuote: "猫が来た",
                            readingSession: nil
                        ),
                        true,
                        false
                    )
                ]
                : [],
            rejectedQuestionChecks: rejectedQuestionChecks,
            questionAttemptErrors: questionAttemptErrors,
            returnedQuestionCount: returnedQuestionCount ?? (questionMakingError == nil ? 1 : 0) + rejectedQuestionChecks.count,
            pageSavingDuration: .milliseconds(1500),
            questionMakingDuration: .seconds(2),
            questionMakingError: questionMakingError
        )
    }

    /// 問いを作れた結果は ok で、ページ・一致の度合い・問い・秒数を写し、正解のページの番号を 1 から数えることを確かめる。
    @Test func 問いを作れた結果はokでページと問いと秒数を写す() async {
        let run = await qualityCheckRun(bookID: "misaki", writingDirection: .vertical, quizGenerationInput: .pageImage, quizGenerationModelName: "onDevice", result: pipelineResult(questionMakingError: nil), gradeQuestion: { _ in nil })
        #expect(run.writingDirection == .vertical)
        #expect(run.quizGenerationInput == .pageImage)
        #expect(run.quizGenerationModel == "onDevice")
        #expect(run.status == .ok)
        #expect(run.reason == nil)
        #expect(run.capturedPages == [QualityCheckCapturedPage(text: "一ページ目の本文", closestCorrectPageNumber: 1, matchRate: 0.875, isNonBodyScreen: false)])
        #expect(run.correctPageMatchRates == [0.875, 0])
        #expect(run.excludedScreens.isEmpty)
        #expect(
            run.questions == [
                QualityCheckQuestion(kind: "comprehension", text: "誰が来たか", choices: ["猫", "犬"], modelAnswer: "猫", evidenceQuote: "猫が来た", evidenceQuoteIsInCorrectText: true, evidenceQuoteIsOnlyInNonBodyText: false, grade: nil, gradingError: nil)
            ]
        )
        #expect(run.rejectedQuestions.isEmpty)
        #expect(run.questionAttemptErrors.isEmpty)
        #expect(run.pageSavingSeconds == 1.5)
        #expect(run.questionMakingSeconds == 2)
    }

    /// 検査で捨てた問いの数・捨てた理由・根拠の引用が正解に含まれるかと、問い 1 問の失敗の説明を、作った順のまま写すことを確かめる。
    @Test func 検査で捨てた問いと問いの失敗を写す() async {
        let run = await qualityCheckRun(
            bookID: "misaki",
            writingDirection: .horizontal,
            quizGenerationInput: .pageText,
            quizGenerationModelName: "onDevice",
            result: pipelineResult(
                questionMakingError: nil,
                rejectedQuestionChecks: [
                    (makeRejectedQuestion(kind: .written, evidenceQuote: "本文に無い引用"), .evidenceQuoteNotInReadingText, false, false),
                    (makeRejectedQuestion(kind: .comprehension, evidenceQuote: "猫が来た"), .choicesNotDistinct, true, false),
                ],
                questionAttemptErrors: [QuizGenerationUnavailableError(reason: "一度に受け取れる量を超えた")]
            ),
            gradeQuestion: { _ in nil }
        )
        #expect(run.status == .ok)
        #expect(
            run.rejectedQuestions == [
                QualityCheckRejectedQuestion(
                    question: QualityCheckQuestion(kind: "written", text: "捨てた問いの文は何か。", choices: [], modelAnswer: "猫", evidenceQuote: "本文に無い引用", evidenceQuoteIsInCorrectText: false, evidenceQuoteIsOnlyInNonBodyText: false, grade: nil, gradingError: nil),
                    rejectionReason: .evidenceQuoteNotInReadingText
                ),
                QualityCheckRejectedQuestion(
                    question: QualityCheckQuestion(kind: "comprehension", text: "捨てた問いの文は何か。", choices: [], modelAnswer: "猫", evidenceQuote: "猫が来た", evidenceQuoteIsInCorrectText: true, evidenceQuoteIsOnlyInNonBodyText: false, grade: nil, gradingError: nil),
                    rejectionReason: .choicesNotDistinct
                ),
            ]
        )
        #expect(run.questionAttemptErrors.count == 1)
        #expect(run.questionAttemptErrors.first?.contains("一度に受け取れる量を超えた") == true)
    }

    /// 説明 (`String(describing:)` が返す文) に改行を含む error。報告のテキストが改行を空白に置き換えることを確かめるために使う。
    private struct MultilineDescriptionError: Error, CustomStringConvertible {
        /// `String(describing:)` が返す説明。行の間に改行を含む。
        let description = "失敗の\n説明"
    }

    /// 問いの段が失敗して作った問いが残らなくても、それまでにモデルが返した問いの数を報告の値と表に写すことを確かめる。
    @Test func 問いの段が失敗してもモデルが返した問いの数を写す() async {
        let run = await qualityCheckRun(
            bookID: "misaki",
            writingDirection: .horizontal,
            quizGenerationInput: .pageText,
            quizGenerationModelName: "onDevice",
            result: pipelineResult(questionMakingError: QuizGenerationUnavailableError(reason: "保存に失敗した"), returnedQuestionCount: 2),
            gradeQuestion: { _ in nil }
        )
        #expect(run.status == .failed)
        #expect(run.questions.isEmpty)
        #expect(run.returnedQuestionCount == 2)
        #expect(
            qualityCheckReportText(report: QualityCheckReport(startedDateTime: Date(timeIntervalSince1970: 0), commitHash: nil, runs: [run], criteriaResults: []))
                .split(separator: "\n").contains { $0.hasPrefix("| misaki | horizontal | pageText | onDevice | balancedSummaryAnswer | failed | 1 | 0 | 0 | 2 | 0 | 0 | 0 | 0 | 0 |") }
        )
    }

    /// 検査で捨てた、保存しない問いを作る。
    private func makeRejectedQuestion(kind: QuestionKind, evidenceQuote: String) -> Question {
        Question(id: UUID(), createdDateTime: .now, kind: kind, text: "捨てた問いの文は何か。", choices: [], modelAnswer: "猫", evidenceQuote: evidenceQuote, readingSession: nil)
    }

    /// 問いを作れなかった結果は failed で、失敗の説明を理由に入れ、抽出したページは残すことを確かめる。
    @Test func 問いを作れなかった結果はfailedで理由を持ちページを残す() async {
        let run = await qualityCheckRun(
            bookID: "misaki",
            writingDirection: .horizontal,
            quizGenerationInput: .pageText,
            quizGenerationModelName: "onDevice",
            result: pipelineResult(questionMakingError: QuizGenerationUnavailableError(reason: "端末内のモデルが使えない")),
            gradeQuestion: { _ in nil }
        )
        #expect(run.status == .failed)
        #expect(run.reason?.contains("端末内のモデルが使えない") == true)
        #expect(run.capturedPages.count == 1)
        #expect(run.questions.isEmpty)
    }

    /// 飛ばした組み合わせは skipped で、理由だけを持ち、ページ・問い・秒数を持たないことを確かめる。
    @Test func 飛ばした組み合わせはskippedで理由だけを持つ() {
        let run = skippedQualityCheckRun(bookID: "misaki", writingDirection: .horizontal, quizGenerationInput: .pageText, quizGenerationModelName: "openAI", reason: "API キーが保存されていない")
        #expect(run.status == .skipped)
        #expect(run.reason == "API キーが保存されていない")
        #expect(run.capturedPages.isEmpty)
        #expect(run.correctPageMatchRates.isEmpty)
        #expect(run.excludedScreens.isEmpty)
        #expect(run.questions.isEmpty)
        #expect(run.rejectedQuestions.isEmpty)
        #expect(run.questionAttemptErrors.isEmpty)
        #expect(run.returnedQuestionCount == 0)
        #expect(run.pageSavingSeconds == nil)
        #expect(run.questionMakingSeconds == nil)
    }

    /// JSON はキーを名前の順に並べ、日時を ISO 8601 で書き、読み戻すと同じ報告になることを確かめる (前の回と差分で比べるため)。
    @Test func 報告のJSONはキーを名前の順に並べ日時をISO8601で書く() throws {
        let report = QualityCheckReport(
            startedDateTime: Date(timeIntervalSince1970: 0),
            commitHash: "abc1234",
            runs: [skippedQualityCheckRun(bookID: "misaki", writingDirection: .horizontal, quizGenerationInput: .pageText, quizGenerationModelName: "gemini", reason: "API キーが保存されていない")],
            criteriaResults: []
        )
        let json = String(decoding: try qualityCheckReportJSON(report: report), as: UTF8.self)
        #expect(json.contains("\"startedDateTime\" : \"1970-01-01T00:00:00Z\""))
        let topLevelKeys = ["commitHash", "criteriaResults", "runs", "startedDateTime"].map { json.range(of: "\"\($0)\"")!.lowerBound }
        #expect(topLevelKeys == topLevelKeys.sorted())
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        #expect(try decoder.decode(QualityCheckReport.self, from: Data(json.utf8)) == report)
    }

    /// テキストの表は、組み合わせごとに 1 行を書き、値の無い欄を「-」にし、理由の縦棒と改行を表を壊さない文字に置き換えることを確かめる。
    @Test func テキストの表は値の無い欄をハイフンにし理由の縦棒と改行を置き換える() async {
        let lines = qualityCheckReportText(
            report: QualityCheckReport(
                startedDateTime: Date(timeIntervalSince1970: 0),
                commitHash: nil,
                runs: [
                    await qualityCheckRun(bookID: "misaki", writingDirection: .horizontal, quizGenerationInput: .pageText, quizGenerationModelName: "onDevice", result: pipelineResult(questionMakingError: nil), gradeQuestion: { _ in nil }),
                    skippedQualityCheckRun(bookID: "misaki", writingDirection: .horizontal, quizGenerationInput: .pageImage, quizGenerationModelName: "openAI", reason: "使えない | 理由\n2 行目"),
                ],
                criteriaResults: []
            )
        ).split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines.contains("- commit: 不明"))
        #expect(lines.contains("| misaki | horizontal | pageText | onDevice | balancedSummaryAnswer | ok | 1 | 0 | 0 | 1 | 1 | 0 | 0 | 1 | 0 | 1.5 | 2 |  |"))
        #expect(lines.contains("| misaki | horizontal | pageImage | openAI | balancedSummaryAnswer | skipped | - | - | - | - | - | - | - | - | - | - | - | 使えない / 理由 2 行目 |"))
    }

    /// テキストの「合格の基準に対する結果」の表は、問いの作り方ごとに 1 行を書き、満たさなかった基準が無い時は「合格」、
    /// ある時は「不合格」と、満たさなかった基準を「。」でつないだ文を書くことを確かめる (両側)。
    @Test func テキストの合格の基準の表は合格と不合格と満たさなかった基準を書く() {
        let lines = qualityCheckReportText(
            report: QualityCheckReport(
                startedDateTime: Date(timeIntervalSince1970: 0),
                commitHash: nil,
                runs: [],
                criteriaResults: [
                    QualityCheckCriteriaResult(
                        quizGenerationInput: .pageText, quizGenerationModel: "onDevice", recordingCount: 6, recordingWithoutQuestionCount: 0, questionCount: 20,
                        nonBodyQuestionCount: 0, evidenceQuoteInCorrectTextCount: 19, gradedQuestionCount: 20, gradedProblemQuestionCount: 2,
                        gradingErrorQuestionCount: 0, sameModelGradedQuestionCount: 0, formProblemQuestionCount: 0, failedCriteria: []
                    ),
                    QualityCheckCriteriaResult(
                        quizGenerationInput: .pageImage, quizGenerationModel: "onDevice", recordingCount: 6, recordingWithoutQuestionCount: 4, questionCount: 2,
                        nonBodyQuestionCount: 2, evidenceQuoteInCorrectTextCount: 0, gradedQuestionCount: 2, gradedProblemQuestionCount: 2,
                        gradingErrorQuestionCount: 1, sameModelGradedQuestionCount: 0, formProblemQuestionCount: 0,
                        failedCriteria: ["問いが 0 問の録画が 4 本ある", "本文でない画面から作られた問いが 2 問ある"]
                    ),
                ]
            )
        ).split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines.contains("| pageText | onDevice | balancedSummaryAnswer | 合格 | 6 | 0 | 20 | 0 | 0 | 0 | 19 | 20 | 2 | 0 |  |"))
        #expect(
            lines.contains("| pageImage | onDevice | balancedSummaryAnswer | 不合格 | 6 | 4 | 2 | 0 | 2 | 0 | 0 | 2 | 2 | 1 | 問いが 0 問の録画が 4 本ある。本文でない画面から作られた問いが 2 問ある |")
        )
    }

    /// テキストの詳細の節は、飛ばした組み合わせを除き、動かした組み合わせの抽出した本文と問いを書くことを確かめる。
    @Test func テキストの詳細は飛ばした組み合わせを除く() async {
        let text = qualityCheckReportText(
            report: QualityCheckReport(
                startedDateTime: Date(timeIntervalSince1970: 0),
                commitHash: "abc1234",
                runs: [
                    await qualityCheckRun(bookID: "misaki", writingDirection: .vertical, quizGenerationInput: .pageText, quizGenerationModelName: "onDevice", result: pipelineResult(questionMakingError: nil), gradeQuestion: { _ in nil }),
                    skippedQualityCheckRun(bookID: "misaki", writingDirection: .vertical, quizGenerationInput: .pageText, quizGenerationModelName: "gemini", reason: "API キーが保存されていない"),
                ],
                criteriaResults: []
            )
        )
        #expect(text.contains("## misaki × vertical × pageText × onDevice × balancedSummaryAnswer"))
        #expect(!text.contains("## misaki × vertical × pageText × gemini × balancedSummaryAnswer"))
        #expect(text.contains("- ページ 1 (最も近い正解は本文の 1 ページ目、一致の度合い 0.875): 一ページ目の本文"))
        #expect(text.contains("- 問い 1 [comprehension] 誰が来たか / 選択肢: 猫・犬 / 模範の答え: 猫 / 根拠の引用 (正解に含まれる: true、本文でない画面にだけある: false): 猫が来た"))
    }

    /// テキストの表のモデルが返した問いの数は、検査を通った問いと捨てた問いの合計で、捨てた理由を数え、失敗の数を書くことと、
    /// 詳細の節に捨てた問いを理由付きで、失敗を説明付きで書くことを確かめる。
    @Test func テキストに検査で捨てた問いと理由と失敗を書く() async {
        let lines = qualityCheckReportText(
            report: QualityCheckReport(
                startedDateTime: Date(timeIntervalSince1970: 0),
                commitHash: nil,
                runs: [
                    await qualityCheckRun(
                        bookID: "misaki",
                        writingDirection: .vertical,
                        quizGenerationInput: .pageImage,
                        quizGenerationModelName: "onDevice",
                        result: pipelineResult(
                            questionMakingError: nil,
                            rejectedQuestionChecks: [
                                (makeRejectedQuestion(kind: .written, evidenceQuote: "本文に無い\n引用"), .evidenceQuoteNotInReadingText, false, false),
                                (makeRejectedQuestion(kind: .written, evidenceQuote: "別の引用"), .evidenceQuoteNotInReadingText, false, false),
                                (makeRejectedQuestion(kind: .comprehension, evidenceQuote: "猫が来た"), .choicesNotDistinct, true, false),
                            ],
                            questionAttemptErrors: [MultilineDescriptionError()]
                        ),
                        gradeQuestion: { _ in nil }
                    )
                ],
                criteriaResults: []
            )
        ).split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines.contains("| misaki | vertical | pageImage | onDevice | balancedSummaryAnswer | ok | 1 | 0 | 0 | 4 | 1 | evidenceQuoteNotInReadingText 2, choicesNotDistinct 1 | 1 | 1 | 0 | 1.5 | 2 |  |"))
        #expect(lines.contains("- 捨てた問い 1 (理由: evidenceQuoteNotInReadingText) [written] 捨てた問いの文は何か。 / 選択肢:  / 模範の答え: 猫 / 根拠の引用 (正解に含まれる: false、本文でない画面にだけある: false): 本文に無い 引用"))
        #expect(lines.contains("- 捨てた問い 3 (理由: choicesNotDistinct) [comprehension] 捨てた問いの文は何か。 / 選択肢:  / 模範の答え: 猫 / 根拠の引用 (正解に含まれる: true、本文でない画面にだけある: false): 猫が来た"))
        #expect(lines.contains { $0.hasPrefix("- 失敗 1: ") && $0.contains("失敗の 説明") })
    }

    /// 捨てた理由の数は多い順に並び、同じ数なら名前の順に並ぶことと、捨てた問いが無い時は 0 になることを確かめる (境界)。
    @Test func 捨てた理由は多い順で同じ数なら名前の順に並ぶ() {
        let rejectedQuestion = QualityCheckQuestion(kind: "written", text: "", choices: [], modelAnswer: "", evidenceQuote: "", evidenceQuoteIsInCorrectText: false, evidenceQuoteIsOnlyInNonBodyText: false, grade: nil, gradingError: nil)
        #expect(qualityCheckRejectionReasonsText(rejectedQuestions: []) == "0")
        #expect(
            qualityCheckRejectionReasonsText(
                rejectedQuestions: [QuestionRejectionReason.kindNotSelected, .evidenceQuoteEmpty, .choicesNotDistinct, .choicesNotDistinct].map {
                    QualityCheckRejectedQuestion(question: rejectedQuestion, rejectionReason: $0)
                }
            ) == "choicesNotDistinct 2, evidenceQuoteEmpty 1, kindNotSelected 1"
        )
    }

    /// 除いた画面を、表に理由ごとの数で、詳細の節に除いた順に理由と本文 (改行は空白に置き換える) で書き、JSON に写すことを確かめる。
    @Test func 除いた画面を理由ごとの数と本文で書く() async {
        let excludedScreens = [
            ExcludedCapturedScreen(text: "", reason: .doquizShown),
            ExcludedCapturedScreen(text: "目次\nはじめに……3", reason: .notBodyText),
            ExcludedCapturedScreen(text: "", reason: .doquizShown),
        ]
        let run = await qualityCheckRun(
            bookID: "misaki",
            writingDirection: .horizontal,
            quizGenerationInput: .pageText,
            quizGenerationModelName: "onDevice",
            result: pipelineResult(questionMakingError: nil, excludedScreens: excludedScreens),
            gradeQuestion: { _ in nil }
        )
        let lines = qualityCheckReportText(report: QualityCheckReport(startedDateTime: Date(timeIntervalSince1970: 0), commitHash: nil, runs: [run], criteriaResults: []))
            .split(separator: "\n", omittingEmptySubsequences: false)

        #expect(run.excludedScreens == excludedScreens)
        #expect(lines.contains("| misaki | horizontal | pageText | onDevice | balancedSummaryAnswer | ok | 1 | doquizShown 2, notBodyText 1 | 0 | 1 | 1 | 0 | 0 | 1 | 0 | 1.5 | 2 |  |"))
        #expect(lines.contains("- 除いた画面 1 (理由: doquizShown): "))
        #expect(lines.contains("- 除いた画面 2 (理由: notBodyText): 目次 はじめに……3"))
        #expect(lines.contains("- 除いた画面 3 (理由: doquizShown): "))
    }

    /// 除いた理由の数は多い順に並び、同じ数なら名前の順に並ぶことと、除いた画面が無い時は 0 になることを確かめる (境界)。
    @Test func 除いた理由は多い順で同じ数なら名前の順に並ぶ() {
        #expect(qualityCheckExclusionReasonsText(excludedScreens: []) == "0")
        #expect(
            qualityCheckExclusionReasonsText(
                excludedScreens: [CapturedScreenExclusionReason.samePageAsPreviousPage, .notBodyText, .doquizShown, .doquizShown].map {
                    ExcludedCapturedScreen(text: "", reason: $0)
                }
            ) == "doquizShown 2, notBodyText 1, samePageAsPreviousPage 1"
        )
    }

    /// 組み合わせが無い報告のテキストは、表の見出しだけで行も詳細も持たないことを確かめる (境界)。
    @Test func 組み合わせが無い報告は表の見出しだけを書く() {
        #expect(
            qualityCheckReportText(report: QualityCheckReport(startedDateTime: Date(timeIntervalSince1970: 0), commitHash: nil, runs: [], criteriaResults: [])).split(separator: "\n").last
                == "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |")
    }

    /// 採点できた問いは採点を grade に写して失敗を nil にし、採点に失敗した問いは失敗の説明を gradingError に写して grade を nil にすることと、
    /// 検査で捨てた問いは採点しない (gradeQuestion を呼ばない) ことを確かめる。
    @Test func 採点の成功と失敗を問いに写し捨てた問いは採点しない() async {
        let grade = QualityCheckQuestionGrade(
            graderModel: "privateCloudCompute", verdict: GeneratedQuestionGrade(answerableFromText: true, questionMatchesAnswerForm: false, modelAnswerIsCorrect: true, relatedToText: true, comment: "形が違う")
        )
        var gradedQuestionTexts: [String] = []
        let gradedRun = await qualityCheckRun(
            bookID: "gakumon",
            writingDirection: .horizontal,
            quizGenerationInput: .pageText,
            quizGenerationModelName: "onDevice",
            result: pipelineResult(
                questionMakingError: nil,
                rejectedQuestionChecks: [(makeRejectedQuestion(kind: .written, evidenceQuote: "猫が来た"), .choicesNotDistinct, true, false)]
            ),
            gradeQuestion: { question in
                gradedQuestionTexts.append(question.text)
                return .success(grade)
            }
        )
        #expect(gradedQuestionTexts == ["誰が来たか"])
        #expect(gradedRun.questions[0].grade == grade)
        #expect(gradedRun.questions[0].gradingError == nil)
        #expect(gradedRun.rejectedQuestions[0].question.grade == nil)
        let failedRun = await qualityCheckRun(
            bookID: "gakumon",
            writingDirection: .horizontal,
            quizGenerationInput: .pageText,
            quizGenerationModelName: "onDevice",
            result: pipelineResult(questionMakingError: nil),
            gradeQuestion: { _ in .failure(QualityCheckGradingError(description: "採点役のモデルが使えない")) }
        )
        #expect(failedRun.questions[0].grade == nil)
        #expect(failedRun.questions[0].gradingError == "採点役のモデルが使えない")
    }

    /// テキストの問いの行に、採点の項目と理由、採点の失敗、形が合わない理由を書き、無いものは書かないことを確かめる。
    @Test func テキストの問いの行に採点と失敗と形の問題を書く() async {
        let grade = QualityCheckQuestionGrade(
            graderModel: "onDevice", verdict: GeneratedQuestionGrade(answerableFromText: true, questionMatchesAnswerForm: false, modelAnswerIsCorrect: true, relatedToText: false, comment: "目次の問い")
        )
        let run = await qualityCheckRun(
            bookID: "gakumon",
            writingDirection: .horizontal,
            quizGenerationInput: .pageText,
            quizGenerationModelName: "onDevice",
            result: pipelineResult(questionMakingError: nil),
            gradeQuestion: { _ in .success(grade) }
        )
        let failedRun = await qualityCheckRun(
            bookID: "kumonoito",
            writingDirection: .vertical,
            quizGenerationInput: .pageText,
            quizGenerationModelName: "onDevice",
            result: pipelineResult(questionMakingError: nil),
            gradeQuestion: { _ in .failure(QualityCheckGradingError(description: "長すぎる")) }
        )
        let lines = qualityCheckReportText(
            report: QualityCheckReport(startedDateTime: Date(timeIntervalSince1970: 0), commitHash: nil, runs: [run, failedRun], criteriaResults: [])
        ).split(separator: "\n", omittingEmptySubsequences: false)
        #expect(
            lines.contains(
                "- 問い 1 [comprehension] 誰が来たか / 選択肢: 猫・犬 / 模範の答え: 猫 / 根拠の引用 (正解に含まれる: true、本文でない画面にだけある: false): 猫が来た"
                    + " / 採点 (onDevice): 本文から答えられる true、問いと答えの形が合う false、模範の答えが正しい true、本文と関係がある false。目次の問い"
            )
        )
        #expect(
            lines.contains(
                "- 問い 1 [comprehension] 誰が来たか / 選択肢: 猫・犬 / 模範の答え: 猫 / 根拠の引用 (正解に含まれる: true、本文でない画面にだけある: false): 猫が来た / 採点の失敗: 長すぎる"
            )
        )
    }
}
