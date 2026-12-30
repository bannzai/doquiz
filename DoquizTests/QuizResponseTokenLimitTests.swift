import Foundation
import FoundationModels
import Synchronization
import Testing

@testable import Doquiz

#if compiler(>=6.4)
    /// 端末内のモデルの 1 回の出力が終わらない時に、その 1 回だけを上限で打ち切ることを、実物のモデルを呼ばずに確かめる
    /// (issue https://github.com/bannzai/doquiz/issues/281 )。
    @MainActor struct QuizResponseTokenLimitTests {
        /// 問い 2 問になる 1600 文字 (2 ページを改行でつないだもの) の本文。どちらのページにも、偽のモデルが返す根拠の引用がある。
        private let twoQuestionPageTexts = ["根拠の文" + String(repeating: "あ", count: 796), "根拠の文" + String(repeating: "い", count: 795)]

        /// 普段の問いの JSON の文字列。
        private let questionJSON = #"{"evidenceQuote":"根拠の文","questionText":"偽のモデルの問いは何か。","modelAnswer":"偽のモデルの答え"}"#

        /// 要点を書かせてから判定する候補の、合っているとする判定の JSON の文字列。
        private let judgementJSON = #"{"modelAnswerPoint":"残る","answerPoint":"残る","isCorrect":true}"#

        /// 判定の指示の文の候補 `judgementPromptCandidate` の出力の形で、合っているとする判定の JSON の文字列を返す。
        private func acceptedJudgementJSON(judgementPromptCandidate: JudgementPromptCandidate) -> String {
            switch judgementPromptCandidate {
            case .original, .listedMismatches, .listedMismatchesWithSameMeaningExamples: "true"
            case .contradictionCheck: #"{"contradictsModelAnswer":false,"isSameMeaning":true}"#
            case .pointsBeforeVerdict, .pointsBeforeVerdictWithoutQuestionText, .pointsBeforeVerdictWithSameMeaningExamples,
                .pointsBeforeVerdictWithParaphraseExamples:
                judgementJSON
            }
        }

        /// モデル `quizGenerationModel` がどの種類でも `languageModel` で動き、入力 `quizGenerationInput` で問いを作る、実物のクイズを返す。
        private func makeEngine(
            languageModel: TokenCountingLanguageModel,
            quizGenerationInput: QuizGenerationInput,
            quizGenerationModel: QuizGenerationModel,
            fallbackQuizGenerationModels: [QuizGenerationModel]
        ) throws -> FoundationModelsQuizEngine {
            FoundationModelsQuizEngine(
                quizGenerationInput: quizGenerationInput,
                quizGenerationModel: quizGenerationModel,
                fallbackQuizGenerationModels: fallbackQuizGenerationModels,
                currentReadingPageImages: [try makeImage(width: 1), try makeImage(width: 1)],
                // 1 ページの本文が全部入る量。CI の Simulator では実物の値が決まらないため差し替える
                onDeviceContextSize: { 2000 },
                languageModelForQuizGenerationModel: { _, _ in languageModel }
            )
        }

        /// 1 問目の出力が終わらない時は、1 問目を上限のトークンの数で打ち切って飛ばし、2 問目を返す。本文の文字列とページの画像のどちらの入力でも同じ。
        @Test(arguments: [QuizGenerationInput.pageText, .pageImage])
        func 終わらない1問を上限で打ち切って残りの問いを返す(quizGenerationInput: QuizGenerationInput) async throws {
            let languageModel = TokenCountingLanguageModel(responses: [.endless, .finished(json: questionJSON, tokenCount: 100)])

            // 問いを作る処理は MainActor の外へ値を返すため、#expect の中で呼ばずに一度受ける (QuizGenerationTests の同じ形のテストと同じ理由)
            let questions = try await makeEngine(
                languageModel: languageModel,
                quizGenerationInput: quizGenerationInput,
                quizGenerationModel: .onDevice,
                fallbackQuizGenerationModels: []
            ).makeQuestions(currentReadingPageTexts: twoQuestionPageTexts, previousReadingPageTexts: [], questionKinds: [.written], questionGuidance: nil)

            #expect(questions.map(\.evidenceQuote) == ["根拠の文"])
            #expect(languageModel.recorder.sentTokenCounts.withLock { $0 } == [onDeviceMaximumResponseTokens, 100])
        }

        /// 全部の問いの出力が終わらず、途中で切れて問いの形にならない時は、`QuizResponseTokenLimitError` を投げる (クイズの画面は、投げたエラーを今ある失敗の案内に出す)。
        @Test func 全部の問いが終わらない時はエラーを投げる() async throws {
            let languageModel = TokenCountingLanguageModel(responses: [.endless, .endless])
            await #expect(throws: QuizResponseTokenLimitError.self) {
                // 作った問いを MainActor の外へ返さないため、結果を捨てる (QuizGenerationTests の同じ形のテストと同じ理由)
                _ = try await makeEngine(
                    languageModel: languageModel,
                    quizGenerationInput: .pageText,
                    quizGenerationModel: .onDevice,
                    fallbackQuizGenerationModels: []
                ).makeQuestions(currentReadingPageTexts: twoQuestionPageTexts, previousReadingPageTexts: [], questionKinds: [.written], questionGuidance: nil)
            }
            #expect(languageModel.recorder.sentTokenCounts.withLock { $0 } == [onDeviceMaximumResponseTokens, onDeviceMaximumResponseTokens])
        }

        /// 出力が上限に届いた問いは、問いの形で受け取れても使わない (途中で切れた文が入っていることがあるため)。上限より 1 少ない問いは使う。
        @Test func 上限に届いた出力は形が合っていても使わない() async throws {
            let questionAttemptLabels = Mutex<[String]>([])
            var engine = try makeEngine(
                languageModel: TokenCountingLanguageModel(responses: [
                    .finished(json: questionJSON, tokenCount: onDeviceMaximumResponseTokens),
                    .finished(json: questionJSON, tokenCount: onDeviceMaximumResponseTokens - 1),
                ]),
                quizGenerationInput: .pageText,
                quizGenerationModel: .onDevice,
                fallbackQuizGenerationModels: []
            )
            engine.recordQuestionAttempt = { questionAttempt in
                questionAttemptLabels.withLock {
                    switch questionAttempt {
                    case .accepted: $0.append("通った")
                    case .rejected: $0.append("捨てた")
                    case .failed(let error): $0.append(error is QuizResponseTokenLimitError ? "上限に届いた" : "ほかの失敗")
                    }
                }
            }
            _ = try await engine.makeQuestions(
                currentReadingPageTexts: twoQuestionPageTexts,
                previousReadingPageTexts: [],
                questionKinds: [.written],
                questionGuidance: nil
            )
            #expect(questionAttemptLabels.withLock { $0 } == ["上限に届いた", "通った"])
        }

        /// 上限を渡すのは端末内のモデルだけ。ほかのモデルが通信で失敗して端末内のモデルで作り直す時は、作り直す回にだけ渡す。
        @Test func 上限は端末内のモデルで作り直す回にだけ渡す() async throws {
            let languageModel = TokenCountingLanguageModel(responses: [.networkFailure, .finished(json: questionJSON, tokenCount: 100)])
            _ = try await makeEngine(
                languageModel: languageModel,
                quizGenerationInput: .pageText,
                quizGenerationModel: .privateCloudCompute,
                fallbackQuizGenerationModels: [.onDevice]
            ).makeQuestions(currentReadingPageTexts: ["根拠の文"], previousReadingPageTexts: [], questionKinds: [.written], questionGuidance: nil)
            #expect(languageModel.recorder.maximumResponseTokens.withLock { $0 } == [nil, onDeviceMaximumResponseTokens])
        }

        /// 問いの種類ごとのどの出力の形でも、上限に届いた出力は、形が合っていても使わずに `QuizResponseTokenLimitError` を投げる。
        @Test(
            arguments: [
                (
                    QuestionKind.comprehension, nil,
                    #"{"evidenceQuote":"根拠の文","questionText":"問いは何か。","modelAnswer":"答え","wrongChoices":["誤り 1","誤り 2","誤り 3"]}"#
                ),
                (
                    .summaryTrueFalse, .contradicting,
                    #"{"evidenceQuote":"根拠の文","matchingStatement":"合っている文。","contradictingStatement":"食い違う文。"}"#
                ),
                (.summaryTrueFalse, .matching, #"{"evidenceQuote":"根拠の文","questionText":"合っている文。","modelAnswer":"正しい"}"#),
                (.fillInTheBlank, nil, #"{"evidenceQuote":"根拠の文","questionText":"根拠の＿＿","modelAnswer":"文"}"#),
                (.written, nil, #"{"evidenceQuote":"根拠の文","questionText":"問いは何か。","modelAnswer":"答え"}"#),
            ] as [(QuestionKind, SummaryStatementTruth?, String)])
        func どの種類の問いも上限に届いた出力を使わない(questionKind: QuestionKind, summaryStatementTruth: SummaryStatementTruth?, json: String) async throws {
            let languageModel = TokenCountingLanguageModel(responses: [.finished(json: json, tokenCount: onDeviceMaximumResponseTokens)])
            await #expect(throws: QuizResponseTokenLimitError.self) {
                // 作った問いを MainActor の外へ返さないため、結果を捨てる (QuizGenerationTests の同じ形のテストと同じ理由)
                _ = try await makeQuestion(
                    languageModelSession: LanguageModelSession(model: languageModel, instructions: "問いを作る"),
                    questionKind: questionKind,
                    summaryStatementTruth: summaryStatementTruth,
                    prompt: Prompt("根拠の文"),
                    maximumResponseTokens: onDeviceMaximumResponseTokens
                )
            }
            #expect(languageModel.recorder.maximumResponseTokens.withLock { $0 } == [onDeviceMaximumResponseTokens])
        }

        /// 判定の指示の文のどの候補でも、上限に届いた出力は、形が合っていても使わずに `QuizResponseTokenLimitError` を投げる。
        @Test(arguments: JudgementPromptCandidate.allCases)
        func どの候補の判定も上限に届いた出力を使わない(judgementPromptCandidate: JudgementPromptCandidate) async throws {
            let languageModel = TokenCountingLanguageModel(responses: [
                .finished(
                    json: acceptedJudgementJSON(judgementPromptCandidate: judgementPromptCandidate),
                    tokenCount: onDeviceMaximumResponseTokens
                )
            ])
            await #expect(throws: QuizResponseTokenLimitError.self) {
                try await judgeAnswer(
                    languageModelSession: LanguageModelSession(model: languageModel, instructions: "判定する"),
                    question: writtenQuestion,
                    answerText: "覚えていやすい",
                    judgementPromptCandidate: judgementPromptCandidate,
                    maximumResponseTokens: onDeviceMaximumResponseTokens
                )
            }
            #expect(languageModel.recorder.maximumResponseTokens.withLock { $0 } == [onDeviceMaximumResponseTokens])
        }

        /// 答えの判定でも、上限を渡すのは端末内のモデルで判定し直す回だけ。
        @Test func 判定の上限も端末内のモデルで判定し直す回にだけ渡す() async throws {
            let languageModel = TokenCountingLanguageModel(responses: [.networkFailure, .finished(json: judgementJSON, tokenCount: 80)])
            #expect(
                try await makeEngine(
                    languageModel: languageModel,
                    quizGenerationInput: .pageText,
                    quizGenerationModel: .privateCloudCompute,
                    fallbackQuizGenerationModels: [.onDevice]
                ).judgeWithModel(question: writtenQuestion, answerText: "覚えていやすい")
            )
            #expect(languageModel.recorder.maximumResponseTokens.withLock { $0 } == [nil, onDeviceMaximumResponseTokens])
        }

        /// 答えの判定の出力が終わらない時も、上限で打ち切って `QuizResponseTokenLimitError` を投げる。
        @Test func 終わらない判定を上限で打ち切ってエラーを投げる() async throws {
            let languageModel = TokenCountingLanguageModel(responses: [.endless])
            await #expect(throws: QuizResponseTokenLimitError.self) {
                try await makeEngine(
                    languageModel: languageModel,
                    quizGenerationInput: .pageText,
                    quizGenerationModel: .onDevice,
                    fallbackQuizGenerationModels: []
                ).judgeWithModel(question: writtenQuestion, answerText: "覚えていやすい")
            }
            #expect(languageModel.recorder.sentTokenCounts.withLock { $0 } == [onDeviceMaximumResponseTokens])
        }

        /// 上限を渡した回でも、上限に届く前にモデルが失敗した時は、`QuizResponseTokenLimitError` に置き換えずにモデルのエラーを投げる。
        @Test func 上限に届く前に失敗した時はモデルのエラーを投げる() async throws {
            let languageModel = TokenCountingLanguageModel(responses: [.guardrailViolation(tokenCount: onDeviceMaximumResponseTokens - 1)])
            await #expect {
                // 作った問いを MainActor の外へ返さないため、結果を捨てる (QuizGenerationTests の同じ形のテストと同じ理由)
                _ = try await makeQuestion(
                    languageModelSession: LanguageModelSession(model: languageModel, instructions: "問いを作る"),
                    questionKind: .written,
                    summaryStatementTruth: nil,
                    prompt: Prompt("根拠の文"),
                    maximumResponseTokens: onDeviceMaximumResponseTokens
                )
            } throws: { error in
                isGuardrailViolation(error: error)
            }
            #expect(languageModel.recorder.maximumResponseTokens.withLock { $0 } == [onDeviceMaximumResponseTokens])
        }

        /// 端末内のモデルの判定が、上限に届く前に安全の検査で失敗した時は、別の候補で判定し直した結果を返す。
        @Test func 上限を渡した判定も安全の検査で失敗した時は判定し直す() async throws {
            let languageModel = TokenCountingLanguageModel(responses: [
                .guardrailViolation(tokenCount: onDeviceMaximumResponseTokens - 1), .finished(json: judgementJSON, tokenCount: 80),
            ])
            #expect(
                try await makeEngine(
                    languageModel: languageModel,
                    quizGenerationInput: .pageText,
                    quizGenerationModel: .onDevice,
                    fallbackQuizGenerationModels: []
                ).judgeWithModel(question: writtenQuestion, answerText: "覚えていやすい")
            )
            #expect(languageModel.recorder.maximumResponseTokens.withLock { $0 } == [onDeviceMaximumResponseTokens, onDeviceMaximumResponseTokens])
        }

        /// 同じセッションで続けて呼ぶ時は、前の回の出力を足さずに、その回の出力だけを上限と比べる。
        @Test func 同じセッションの2回目は前の回の出力を足さずに上限と比べる() async throws {
            let languageModelSession = LanguageModelSession(
                model: TokenCountingLanguageModel(responses: [
                    .finished(json: "true", tokenCount: onDeviceMaximumResponseTokens - 1),
                    .finished(json: "true", tokenCount: onDeviceMaximumResponseTokens - 1),
                    .finished(json: "true", tokenCount: onDeviceMaximumResponseTokens),
                ]),
                instructions: "判定する"
            )
            for _ in 1...2 {
                #expect(
                    try await respondWithinTokenLimit(
                        languageModelSession: languageModelSession,
                        prompt: Prompt("根拠の文"),
                        generating: Bool.self,
                        maximumResponseTokens: onDeviceMaximumResponseTokens
                    )
                )
            }
            // 2 回の合計は上限を超えている (セッションの数が前の回の分も足した数であることを確かめる)
            #expect(languageModelSession.usage.output.totalTokenCount == (onDeviceMaximumResponseTokens - 1) * 2)
            await #expect(throws: QuizResponseTokenLimitError.self) {
                try await respondWithinTokenLimit(
                    languageModelSession: languageModelSession,
                    prompt: Prompt("根拠の文"),
                    generating: Bool.self,
                    maximumResponseTokens: onDeviceMaximumResponseTokens
                )
            }
        }
    }

    /// `TokenCountingLanguageModel` が 1 回の呼び出しで返すもの。
    nonisolated enum TokenCountingResponse {
        /// 出力が終わらない。渡された上限のトークンの数まで出力して止まる。上限が無い時は、モデルが扱える量を使い切って失敗する。
        case endless
        /// `json` を、`tokenCount` トークンの出力として返して終わる。
        case finished(json: String, tokenCount: Int)
        /// 通信に失敗する。
        case networkFailure
        /// `tokenCount` トークンを出力した所で、安全の検査に当たって失敗する。
        case guardrailViolation(tokenCount: Int)
    }

    /// 呼ばれた順に `responses` のとおりに振る舞い、渡された上限と出力したトークンの数を記録する偽のモデル。
    nonisolated struct TokenCountingLanguageModel: LanguageModel {
        /// 呼び出しごとの振る舞い。呼ばれた順。
        let responses: [TokenCountingResponse]
        /// 渡された上限と出力したトークンの数を記録する入れ物。同じ偽のモデルのセッションどうしで共有する。
        let recorder = TokenCountingLanguageModelRecorder()

        /// 出力の形の指定と画像を受け付けると宣言する (本文の文字列とページの画像の両方の入力で呼ばれるため)。
        var capabilities: LanguageModelCapabilities {
            LanguageModelCapabilities([.guidedGeneration, .vision])
        }

        /// 実行側を作る時の設定。実行側は設定を使わないため、決まった値を渡す。
        var executorConfiguration: Int {
            0
        }

        /// `responses` のとおりに出力する実行側。
        nonisolated struct Executor: LanguageModelExecutor {
            /// 実行側を作る。LanguageModelExecutor が init(configuration:) を求めるため書く。設定は使わない。
            init(configuration: Int) {}

            /// 渡された上限を記録し、呼ばれた回の `responses` のとおりに出力して、出力したトークンの数を記録する。
            nonisolated(nonsending) func respond(
                to request: LanguageModelExecutorGenerationRequest,
                model: TokenCountingLanguageModel,
                streamingInto channel: LanguageModelExecutorGenerationChannel
            ) async throws {
                switch model.responses[
                    model.recorder.maximumResponseTokens.withLock {
                        $0.append(request.generationOptions.maximumResponseTokens)
                        return $0.count - 1
                    }
                ] {
                case .endless:
                    // 上限が無い時の 8192 は、端末内のモデルが一度に扱える量 (issue #281 の計測で使い切った量)
                    let sentTokenCount = request.generationOptions.maximumResponseTokens ?? 8192
                    model.recorder.sentTokenCounts.withLock { $0.append(sentTokenCount) }
                    await channel.send(
                        .response(action: .appendText(#"{"evidenceQuote":""# + String(repeating: "あ", count: sentTokenCount), tokenCount: sentTokenCount))
                    )
                    if request.generationOptions.maximumResponseTokens == nil {
                        throw ContextSizeUsedUpError()
                    }
                case .finished(let json, let tokenCount):
                    model.recorder.sentTokenCounts.withLock { $0.append(tokenCount) }
                    await channel.send(.response(action: .appendText(json, tokenCount: tokenCount)))
                case .networkFailure:
                    throw PrivateCloudComputeLanguageModel.Error.networkFailure(.init(debugDescription: "network"))
                case .guardrailViolation(let tokenCount):
                    model.recorder.sentTokenCounts.withLock { $0.append(tokenCount) }
                    await channel.send(.response(action: .appendText(#"{"evidenceQuote":""#, tokenCount: tokenCount)))
                    throw LanguageModelError.guardrailViolation(.init(debugDescription: "May contain unsafe content"))
                }
            }
        }
    }

    /// 偽のモデルが、扱える量を使い切った時に投げるエラー。
    nonisolated struct ContextSizeUsedUpError: Error {}

    /// 偽のモデルに渡された上限と、偽のモデルが出力したトークンの数を貯める入れ物。モデルの実行側 (別のタスク) から書き、テストから読む。
    nonisolated final class TokenCountingLanguageModelRecorder: Sendable {
        /// 呼び出しごとに渡された、出力のトークンの数の上限。呼ばれた順。最初は空 (まだ 1 回も呼ばれていないため)。
        let maximumResponseTokens = Mutex<[Int?]>([])
        /// 呼び出しごとに出力したトークンの数。呼ばれた順で、通信に失敗した回は含まない。最初は空 (まだ 1 回も呼ばれていないため)。
        let sentTokenCounts = Mutex<[Int]>([])
    }
#endif
