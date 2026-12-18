import Foundation
import FoundationModels
import Testing

@testable import Doquiz

/// 要約の正誤で、本文と合っている文と食い違う文のどちらを出すかをアプリが決め、出した方に合う答えを付けることを、実物のモデルを呼ばずに確かめる
/// (issue https://github.com/bannzai/doquiz/issues/242 )。
@MainActor struct SummaryStatementTruthTests {
    /// 文の向きの模範の答えは、合っている文が「正しい」、食い違う文が「誤り」 (画面に出す選択肢の言葉)。
    @Test func 文の向きの答えは合っている文が正しいで食い違う文が誤り() {
        #expect(SummaryStatementTruth.matching.modelAnswer == "正しい")
        #expect(SummaryStatementTruth.contradicting.modelAnswer == "誤り")
    }

    /// 配るビルドの候補は、要約の正誤の文の向きをアプリが決める候補 (答えを「正しい」に偏らせないため)。
    @Test func 配るビルドの候補は要約の文の向きをアプリが決める() {
        #expect(releasedQuestionPromptCandidate.decidesSummaryStatementTruth)
        #expect(QuestionPromptCandidate.allCases.filter(\.decidesSummaryStatementTruth) == [.balancedSummaryAnswer])
    }

    /// 乱数で選ぶと、合っている文と食い違う文の両方が出る (どちらかに偏って決まっていない)。
    /// 200 回のうちどちらかが 1 回も出ない確からしさは 2 の 199 乗分の 1 で、結果が実行ごとに変わることは無いとみなせる。
    @Test func 乱数で選ぶと両方の向きが出る() {
        let truths = (0..<200).map { _ in randomSummaryStatementTruth() }

        #expect(truths.contains(.matching))
        #expect(truths.contains(.contradicting))
    }

    /// 文の向きを選ぶのは、要約の正誤で、候補が向きを決める候補の時だけ。ほかの種類と候補では選ぶ関数を呼ばずに nil を返す (モデルが答えを決める)。
    @Test func 文の向きを選ぶのは要約の正誤で向きを決める候補の時だけ() {
        var chosenCount = 0
        let choose = {
            chosenCount += 1
            return SummaryStatementTruth.contradicting
        }

        #expect(plannedSummaryStatementTruth(questionKind: .summaryTrueFalse, questionPromptCandidate: .balancedSummaryAnswer, chooseSummaryStatementTruth: choose) == .contradicting)
        #expect(chosenCount == 1)
        for questionKind in [QuestionKind.comprehension, .fillInTheBlank, .written] {
            #expect(plannedSummaryStatementTruth(questionKind: questionKind, questionPromptCandidate: .balancedSummaryAnswer, chooseSummaryStatementTruth: choose) == nil)
        }
        for questionPromptCandidate in QuestionPromptCandidate.allCases where questionPromptCandidate != .balancedSummaryAnswer {
            #expect(plannedSummaryStatementTruth(questionKind: .summaryTrueFalse, questionPromptCandidate: questionPromptCandidate, chooseSummaryStatementTruth: choose) == nil)
        }
        #expect(chosenCount == 1)
    }

    /// 向きを決めた要約の正誤の頼む文は、決めた向きの文だけを頼む。合っている文はモデルに合っているかを選ばせず「正しい」と書かせ、
    /// 食い違う文は合っている文を先に書かせてから 1 点だけ変えさせる。どちらも答えを書くよう頼む文にしないよう頼む (issue 185 の形を避けるため)。
    @Test func 向きを決めた要約の頼む文は決めた向きの文だけを頼む() {
        let matchingRequest = makeQuestionKindRequest(
            questionKind: .summaryTrueFalse,
            questionPromptCandidate: .balancedSummaryAnswer,
            summaryStatementTruth: .matching
        )
        let contradictingRequest = makeQuestionKindRequest(
            questionKind: .summaryTrueFalse,
            questionPromptCandidate: .balancedSummaryAnswer,
            summaryStatementTruth: .contradicting
        )

        #expect(matchingRequest.contains("本文と合っている平叙文を 1 つ questionText に書く"))
        #expect(matchingRequest.contains("modelAnswer に「正しい」と書く"))
        #expect(!matchingRequest.contains("合っていない文でもよい"))
        #expect(contradictingRequest.contains("本文と合っている要約の平叙文を matchingStatement に書く"))
        #expect(contradictingRequest.contains("1 つだけ、本文と反対のことか本文と違うことに変えた平叙文を contradictingStatement に書く"))
        #expect(!contradictingRequest.contains("合っていない文でもよい"))
        for request in [matchingRequest, contradictingRequest] {
            #expect(request.contains("答えを書くよう頼む文にしない"))
            #expect(request.contains("疑問文にしない"))
        }
    }

    /// 向きを決めない時 (nil) の要約の正誤と、ほかの種類の頼む文は、向きを決める候補でも `answerableQuestion` と同じ (要約の正誤のほかは変えないため)。
    /// 要約の正誤のほかの種類には、向きを渡しても使わない。
    @Test func 向きを決めない頼む文はanswerableQuestionと同じ() {
        for questionKind in [QuestionKind.comprehension, .summaryTrueFalse, .fillInTheBlank, .written] {
            #expect(
                makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .balancedSummaryAnswer)
                    == makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .answerableQuestion)
            )
        }
        for questionKind in [QuestionKind.comprehension, .fillInTheBlank, .written] {
            #expect(
                makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .balancedSummaryAnswer, summaryStatementTruth: .contradicting)
                    == makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .answerableQuestion)
            )
        }
        #expect(
            questionInstructions(questionPromptCandidate: .balancedSummaryAnswer) == questionInstructions(questionPromptCandidate: .answerableQuestion)
        )
    }

    #if compiler(>=6.4)
        /// 食い違う文を出すと決めた時は、モデルが返した食い違う文を問いの文にし、答えを「誤り」にする (合っている文は出さない)。
        @Test func 食い違う文を出すと決めた時は食い違う文に誤りの答えが付く() async throws {
            let questions = try await makeSummaryQuestions(fakeLanguageModel: FakeJudgementLanguageModel(
                responseJSON: #"{"evidenceQuote":"猫は魚を好む。","matchingStatement":"猫は魚が好きだ。","contradictingStatement":"猫は魚が嫌いだ。"}"#
            ), questionPromptCandidate: .balancedSummaryAnswer) {
                .contradicting
            }

            #expect(questions.map(\.text) == ["猫は魚が嫌いだ。"])
            #expect(questions.map(\.modelAnswer) == ["誤り"])
            #expect(questions.map(\.choices) == [["正しい", "誤り"]])
            #expect(questions.map(\.evidenceQuote) == ["猫は魚を好む。"])
        }

        /// 合っている文を出すと決めた時は、モデルが答えに「誤り」と書いても、アプリが決めた「正しい」を答えにする (答えをモデルに任せないため)。
        @Test func 合っている文を出すと決めた時はモデルの答えによらず正しいの答えが付く() async throws {
            let questions = try await makeSummaryQuestions(fakeLanguageModel: FakeJudgementLanguageModel(
                responseJSON: #"{"evidenceQuote":"猫は魚を好む。","questionText":"猫は魚が好きだ。","modelAnswer":"誤り"}"#
            ), questionPromptCandidate: .balancedSummaryAnswer) {
                .matching
            }

            #expect(questions.map(\.text) == ["猫は魚が好きだ。"])
            #expect(questions.map(\.modelAnswer) == ["正しい"])
        }

        /// 向きを決めない候補では、選ぶ関数を呼ばず、モデルが書いた答えをそのまま使う (比べる基準の候補の作り方を変えないため)。
        @Test func 向きを決めない候補はモデルの答えを使う() async throws {
            var chosenCount = 0

            #expect(
                try await makeSummaryQuestions(fakeLanguageModel: FakeJudgementLanguageModel(
                    responseJSON: #"{"evidenceQuote":"猫は魚を好む。","questionText":"猫は魚が嫌いだ。","modelAnswer":"誤り"}"#
                ), questionPromptCandidate: .answerableQuestion) {
                    chosenCount += 1
                    return .matching
                }.map(\.modelAnswer) == ["誤り"]
            )
            #expect(chosenCount == 0)
        }

        /// 偽のモデル `fakeLanguageModel` で、候補 `questionPromptCandidate` と向きの選び方 `chooseSummaryStatementTruth` で、短い本文から要約の正誤を 1 問作って返す。
        private func makeSummaryQuestions(
            fakeLanguageModel: FakeJudgementLanguageModel,
            questionPromptCandidate: QuestionPromptCandidate,
            chooseSummaryStatementTruth: () -> SummaryStatementTruth
        ) async throws -> [Question] {
            try await makePageTextQuestions(
                makeLanguageModelSession: {
                    makeLanguageModelSession(
                        languageModel: fakeLanguageModel,
                        instructions: questionInstructions(questionPromptCandidate: questionPromptCandidate)
                    )
                },
                currentReadingPageTexts: ["猫は魚を好む。"],
                previousReadingPageTexts: [],
                questionKinds: [.summaryTrueFalse],
                questionGuidance: nil,
                questionPromptCandidate: questionPromptCandidate,
                chooseSummaryStatementTruth: chooseSummaryStatementTruth,
                characterLimit: 1000
            )
        }
    #endif
}
