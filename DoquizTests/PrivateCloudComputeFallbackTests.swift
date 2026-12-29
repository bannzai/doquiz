import Foundation
import FoundationModels
import Synchronization
import Testing

@testable import Doquiz

/// Claude を呼べない時に配るビルドが問いを作るモデル (PCC を使える時は PCC、使えない時は端末内のモデル) の選び方と、
/// PCC が上限・通信で失敗した時に端末内のモデルで作り直すことを、実物のモデルを呼ばずに確かめる (issue https://github.com/bannzai/doquiz/issues/196 )。
/// Claude を呼べる時は `ClaudeFallbackTests` が確かめる。
@MainActor struct PrivateCloudComputeFallbackTests {
    /// entitlement があり、PCC が使えると答え、端末内のモデルも使える時は、PCC を選ぶ。
    @Test func 配るビルドはPCCを使える時にPCCを選ぶ() {
        #expect(
            releasedQuizGenerationModels(
                isClaudeAvailable: false,
                hasEntitlement: true,
                isPrivateCloudComputeLanguageModelAvailable: true,
                isOnDeviceModelAvailable: true
            ) == (model: .privateCloudCompute, fallbackModels: [.onDevice])
        )
    }

    /// ビルドに PCC の entitlement が無い時は、PCC が使えると答えても端末内のモデルを選ぶ (entitlement が無いと問いを作る時に失敗するため)。
    @Test func entitlementが無い時は配るビルドが端末内のモデルを選ぶ() {
        #expect(
            releasedQuizGenerationModels(
                isClaudeAvailable: false,
                hasEntitlement: false,
                isPrivateCloudComputeLanguageModelAvailable: true,
                isOnDeviceModelAvailable: true
            ) == (model: .onDevice, fallbackModels: [])
        )
    }

    /// Apple Intelligence が使えない時 (端末内のモデルが使えない時) は、PCC が使えると答えても端末内のモデルを選ぶ。
    @Test func 配るビルドはAppleIntelligenceが使えない時に端末内のモデルを選ぶ() {
        #expect(
            releasedQuizGenerationModels(
                isClaudeAvailable: false,
                hasEntitlement: true,
                isPrivateCloudComputeLanguageModelAvailable: true,
                isOnDeviceModelAvailable: false
            ) == (model: .onDevice, fallbackModels: [])
        )
    }

    /// PCC が使えないと答えた時 (端末が対応していない・準備中) は、端末内のモデルを選ぶ。
    @Test func 配るビルドはPCCが使えないと答えた時に端末内のモデルを選ぶ() {
        #expect(
            releasedQuizGenerationModels(
                isClaudeAvailable: false,
                hasEntitlement: true,
                isPrivateCloudComputeLanguageModelAvailable: false,
                isOnDeviceModelAvailable: true
            ) == (model: .onDevice, fallbackModels: [])
        )
    }

    /// Claude を呼べない時、作り直すモデルは、配るビルドで PCC を使う時だけ端末内のモデルにする。配るビルドで端末内のモデルを使う時と、
    /// 開発者メニューのあるビルドでは、どのモデルを選んでも作り直さない (開発者メニューで選んだ PCC の失敗は、失敗として出すため)。
    @Test func 配るビルドがClaudeを呼べない時に作り直すのはPCCを使う時だけ() {
        #expect(
            quizGenerationSelection(
                storedInput: nil,
                storedModel: nil,
                hasDeveloperMenu: false,
                releasedQuizGenerationModels: (model: .privateCloudCompute, fallbackModels: [.onDevice]),
                hasAgreedToScreenCapture: true
            ).fallbackModels == [.onDevice]
        )
        #expect(
            quizGenerationSelection(
                storedInput: nil,
                storedModel: nil,
                hasDeveloperMenu: false,
                releasedQuizGenerationModels: (model: .onDevice, fallbackModels: []),
                hasAgreedToScreenCapture: true
            ).fallbackModels.isEmpty
        )
        for quizGenerationModel in QuizGenerationModel.allCases {
            #expect(
                quizGenerationSelection(
                    storedInput: nil,
                    storedModel: quizGenerationModel,
                    hasDeveloperMenu: true,
                    releasedQuizGenerationModels: (model: .privateCloudCompute, fallbackModels: [.onDevice]),
                    hasAgreedToScreenCapture: true
                ).fallbackModels.isEmpty
            )
        }
    }

    /// 配るビルドは、本文を Apple のサーバーへ送ることがあると書いた今の同意の説明に同意していない時は、PCC を使える時も端末内のモデルで作り、作り直さない
    /// (前の版の「本文をサーバーに送りません」に同意した端末の、履歴の答え直しから本文と回答を送らないため)。同意した後は PCC を使う。
    @Test func 配るビルドは今の同意の説明に同意するまでPCCを使わない() {
        let notAgreedSelection = quizGenerationSelection(
            storedInput: nil,
            storedModel: nil,
            hasDeveloperMenu: false,
            releasedQuizGenerationModels: (model: .privateCloudCompute, fallbackModels: [.onDevice]),
            hasAgreedToScreenCapture: false
        )

        #expect(notAgreedSelection.model == .onDevice)
        #expect(notAgreedSelection.fallbackModels.isEmpty)
        #expect(
            quizGenerationSelection(
                storedInput: nil,
                storedModel: nil,
                hasDeveloperMenu: false,
                releasedQuizGenerationModels: (model: .privateCloudCompute, fallbackModels: [.onDevice]),
                hasAgreedToScreenCapture: true
            ).model == .privateCloudCompute
        )
    }

    /// 「読書を始める」を押せるかは、問いを作るモデルか作り直すモデルが端末内のモデルの時は端末内のモデルが使えるかで決め、ほかの時は使えると返す
    /// (配るビルドで PCC を使う時は、作り直す先が端末内のモデルのため)。端末内のモデルが使えない値を渡し、どの組で使えない値がそのまま返るかを確かめる。
    @Test func 端末内のモデルを使い得る時だけ端末内のモデルが使えるかを返す() {
        let onDeviceAvailability = SystemLanguageModel.Availability.unavailable(.deviceNotEligible)
        #expect(
            quizEngineAvailability(quizGenerationModel: .privateCloudCompute, fallbackQuizGenerationModels: [.onDevice], onDeviceAvailability: onDeviceAvailability)
                == onDeviceAvailability
        )
        #expect(
            quizEngineAvailability(quizGenerationModel: .onDevice, fallbackQuizGenerationModels: [], onDeviceAvailability: onDeviceAvailability)
                == onDeviceAvailability
        )
        #expect(
            quizEngineAvailability(quizGenerationModel: .privateCloudCompute, fallbackQuizGenerationModels: [], onDeviceAvailability: onDeviceAvailability)
                == .available
        )
        #expect(
            quizEngineAvailability(quizGenerationModel: .openAI, fallbackQuizGenerationModels: [], onDeviceAvailability: onDeviceAvailability) == .available
        )
    }

    #if compiler(>=6.4)
        /// 作り直す対象の失敗 (PCC の 1 日の上限・呼ぶ頻度の上限・PCC への通信の失敗・PCC のサービスの失敗・応答の前の時間切れ)。
        var privateCloudComputeServiceFailures: [any Error] {
            [
                PrivateCloudComputeLanguageModel.Error.quotaLimitReached(.init(debugDescription: privateCloudComputeQuotaLimitReachedDebugDescription)),
                LanguageModelError.rateLimited(.init(resetDate: nil, debugDescription: "rate limited")),
                LanguageModelSession.GenerationError.rateLimited(.init(debugDescription: "rate limited")),
                PrivateCloudComputeLanguageModel.Error.networkFailure(.init(debugDescription: "network")),
                PrivateCloudComputeLanguageModel.Error.serviceUnavailable(.init(debugDescription: "unavailable")),
                LanguageModelError.timeout(.init(debugDescription: "timeout")),
            ]
        }

        /// PCC が上限・通信で失敗した時は、作り直すセッションで呼び直した結果を返す。
        @Test func 上限か通信で失敗した時は作り直すセッションの結果を返す() async throws {
            for privateCloudComputeServiceFailure in privateCloudComputeServiceFailures {
                #expect(isPrivateCloudComputeServiceFailure(error: privateCloudComputeServiceFailure))
                let madeSessionModels = Mutex<[QuizGenerationModel]>([])
                var respondedCount = 0
                #expect(
                    try await respondFallingBackOnModelServiceFailure(
                        quizGenerationModel: .privateCloudCompute,
                        fallbackQuizGenerationModels: [.onDevice],
                        makeLanguageModelSession: { quizGenerationModel in
                            madeSessionModels.withLock { $0.append(quizGenerationModel) }
                            return makeFakeLanguageModelSession()
                        },
                        respond: { _, _ in
                            respondedCount += 1
                            if respondedCount == 1 {
                                throw privateCloudComputeServiceFailure
                            }
                            return "作り直した結果"
                        }
                    ) == "作り直した結果"
                )
                #expect(madeSessionModels.withLock { $0 } == [.privateCloudCompute, .onDevice])
            }
        }

        /// 失敗しなかった時は、作り直すセッションを作らずに最初の結果を返す。
        @Test func 失敗しなかった時は作り直さない() async throws {
            let madeFallbackSessionCount = Mutex(0)
            #expect(
                try await respondFallingBackOnModelServiceFailure(
                    quizGenerationModel: .privateCloudCompute,
                    fallbackQuizGenerationModels: [.onDevice],
                    makeLanguageModelSession: { quizGenerationModel in
                        madeFallbackSessionCount.withLock { $0 += quizGenerationModel == .onDevice ? 1 : 0 }
                        return makeFakeLanguageModelSession()
                    },
                    respond: { _, _ in "最初の結果" }
                ) == "最初の結果"
            )
            #expect(madeFallbackSessionCount.withLock { $0 } == 0)
        }

        /// 本文に関わる失敗 (安全の検査・拒否) と、Foundation Models のものでないエラーは、作り直さずにそのまま投げる
        /// (本文が同じなら端末内のモデルでも失敗しうるため。作り直す対象と似た、同じ LanguageModelError の別の case を並べる)。
        @Test func 本文に関わる失敗は作り直さずに投げる() async throws {
            /// Foundation Models のものでないエラー。説明だけが上限の文言と同じ。
            struct OtherError: Error, CustomStringConvertible {
                /// 上限の文言と同じ説明 (文言では見分けないことを確かめるため)。
                var description: String { privateCloudComputeQuotaLimitReachedDebugDescription }
            }
            for notFallbackError in [
                LanguageModelError.guardrailViolation(.init(debugDescription: "May contain unsafe content")),
                LanguageModelError.refusal(.init(explanation: "拒否", debugDescription: "拒否")),
                OtherError(),
            ] as [any Error] {
                #expect(!isPrivateCloudComputeServiceFailure(error: notFallbackError))
                let madeFallbackSessionCount = Mutex(0)
                await #expect {
                    _ = try await respondFallingBackOnModelServiceFailure(
                        quizGenerationModel: .privateCloudCompute,
                        fallbackQuizGenerationModels: [.onDevice],
                        makeLanguageModelSession: { quizGenerationModel in
                            madeFallbackSessionCount.withLock { $0 += quizGenerationModel == .onDevice ? 1 : 0 }
                            return makeFakeLanguageModelSession()
                        },
                        respond: { _, _ -> String in
                            throw notFallbackError
                        }
                    )
                } throws: { error in
                    String(describing: error) == String(describing: notFallbackError)
                }
                #expect(madeFallbackSessionCount.withLock { $0 } == 0)
            }
        }

        /// 作り直すセッションが無い時 (開発者メニューで PCC を選んだ時) は、PCC が上限に当たっても作り直さず、そのエラーを投げる。
        @Test func 作り直すセッションが無い時は上限のエラーを投げる() async throws {
            await #expect(throws: PrivateCloudComputeLanguageModel.Error.self) {
                _ = try await respondFallingBackOnModelServiceFailure(
                    quizGenerationModel: .privateCloudCompute,
                    fallbackQuizGenerationModels: [],
                    makeLanguageModelSession: { _ in makeFakeLanguageModelSession() },
                    respond: { _, _ -> String in
                        throw PrivateCloudComputeLanguageModel.Error.quotaLimitReached(.init(debugDescription: "quota"))
                    }
                )
            }
        }

        /// 作り直したセッションも失敗した時は、作り直しで出たエラーを投げ、もう呼び直さない。
        @Test func 作り直したセッションも失敗した時はそのエラーを投げる() async throws {
            /// 作り直したセッションが投げる、作り直す対象でないエラー。
            struct FallbackError: Error {}
            let respondedCount = Mutex(0)
            await #expect(throws: FallbackError.self) {
                _ = try await respondFallingBackOnModelServiceFailure(
                    quizGenerationModel: .privateCloudCompute,
                    fallbackQuizGenerationModels: [.onDevice],
                    makeLanguageModelSession: { _ in makeFakeLanguageModelSession() },
                    respond: { _, _ -> String in
                        if respondedCount.withLock({ count in
                            count += 1
                            return count
                        }) == 1 {
                            throw PrivateCloudComputeLanguageModel.Error.quotaLimitReached(
                                .init(debugDescription: privateCloudComputeQuotaLimitReachedDebugDescription)
                            )
                        }
                        throw FallbackError()
                    }
                )
            }
            #expect(respondedCount.withLock { $0 } == 2)
        }

        /// 本文の文字列から問いを作る時に、モデルが PCC の上限のエラーを投げると、その問いを作り直すモデルで作る。
        /// 上限のエラーは偽のモデルの実行側から投げ、LanguageModelSession を通しても作り直す対象として見分けられることを確かめる。
        @Test func 問いを作るモデルが上限に当たると作り直すモデルで問いを作る() async throws {
            let quotaLimitLanguageModel = FailingLanguageModel(error: privateCloudComputeQuotaLimitReachedError)
            let fallbackLanguageModel = FakeQuizLanguageModel(acceptsImages: false, evidenceQuote: "一枚目の本文")

            // 問いを作る処理は MainActor の外へ値を返すため、#expect の中で呼ばずに一度受ける (QuizGenerationTests の同じ形のテストと同じ理由)
            let questions = try await makePageTextQuestions(
                quizGenerationModel: .privateCloudCompute,
                fallbackQuizGenerationModels: [.onDevice],
                makeLanguageModelSession: { quizGenerationModel in
                    quizGenerationModel == .onDevice
                        ? makeLanguageModelSession(languageModel: fallbackLanguageModel, instructions: "問いを作る")
                        : makeLanguageModelSession(languageModel: quotaLimitLanguageModel, instructions: "問いを作る")
                },
                currentReadingPageTexts: ["一枚目の本文"],
                previousReadingPageTexts: [],
                questionKinds: [.written],
                questionGuidance: nil,
                questionPromptCandidate: releasedQuestionPromptCandidate,
                characterLimit: 1000
            )

            #expect(questions.map(\.evidenceQuote) == ["一枚目の本文"])
            #expect(quotaLimitLanguageModel.recorder.requestCount.withLock { $0 } == 1)
            #expect(fallbackLanguageModel.recordedPromptSegments().count == 1)
        }

        /// 作り直すモデルが無い時は、問いを作るモデルが上限に当たると、問いを作れずに失敗する (開発者メニューで PCC を選んだ時の振る舞い)。
        @Test func 作り直すモデルが無い時は上限に当たると問いを作れない() async throws {
            let quotaLimitLanguageModel = FailingLanguageModel(error: privateCloudComputeQuotaLimitReachedError)

            await #expect {
                // 作った問いを MainActor の外へ返さないため、結果を捨てる (QuizGenerationTests の同じ形のテストと同じ理由)
                _ = try await makePageTextQuestions(
                    quizGenerationModel: .privateCloudCompute,
                    makeLanguageModelSession: { _ in
                        makeLanguageModelSession(languageModel: quotaLimitLanguageModel, instructions: "問いを作る")
                    },
                    currentReadingPageTexts: ["一枚目の本文"],
                    previousReadingPageTexts: [],
                    questionKinds: [.written],
                    questionGuidance: nil,
                    questionPromptCandidate: releasedQuestionPromptCandidate,
                    characterLimit: 1000
                )
            } throws: { error in
                isPrivateCloudComputeServiceFailure(error: error)
            }
        }

        /// 判定のモデルが上限に当たると、作り直すモデルで判定した結果を返す。
        @Test func 判定のモデルが上限に当たると作り直すモデルの判定を返す() async throws {
            let quotaLimitLanguageModel = FailingLanguageModel(error: privateCloudComputeQuotaLimitReachedError)
            let fallbackLanguageModel = FakeJudgementLanguageModel(
                responseJSON: #"{"modelAnswerPoint":"残る","answerPoint":"残る","isCorrect":true}"#
            )
            #expect(
                try await respondFallingBackOnModelServiceFailure(
                    quizGenerationModel: .privateCloudCompute,
                    fallbackQuizGenerationModels: [.onDevice],
                    makeLanguageModelSession: { quizGenerationModel in
                        quizGenerationModel == .onDevice
                            ? makeLanguageModelSession(languageModel: fallbackLanguageModel, instructions: "判定する")
                            : makeLanguageModelSession(languageModel: quotaLimitLanguageModel, instructions: "判定する")
                    },
                    respond: { languageModelSession, quizGenerationModel in
                        try await judgeAnswer(
                            languageModelSession: languageModelSession,
                            question: writtenQuestion,
                            answerText: "覚えていやすい",
                            judgementPromptCandidate: releasedJudgementPromptCandidate,
                            maximumResponseTokens: quizMaximumResponseTokens(quizGenerationModel: quizGenerationModel)
                        )
                    }
                )
            )
            #expect(quotaLimitLanguageModel.recorder.requestCount.withLock { $0 } == 1)
            #expect(fallbackLanguageModel.recorder.requestCount.withLock { $0 } == 1)
        }

        /// 実物のクイズは、配るビルドと同じ本文の文字列の入力で、問いを作るモデル (PCC) が上限に当たると、作り直すモデル (端末内のモデル) で問いを作る。
        /// 端末内のモデルが受け取れる量は CI の Simulator で決まらないため、本文を 1 回で渡せる量 (2000) に差し替える。
        @Test func 実物のクイズは問いを作るモデルが上限に当たると作り直すモデルで問いを作る() async throws {
            let quotaLimitLanguageModel = FailingLanguageModel(error: privateCloudComputeQuotaLimitReachedError)
            let fallbackLanguageModel = FakeQuizLanguageModel(acceptsImages: false, evidenceQuote: "根拠の文")

            // 理由は「問いを作るモデルが上限に当たると作り直すモデルで問いを作る」と同じ
            let questions = try await FoundationModelsQuizEngine(
                quizGenerationModel: .privateCloudCompute,
                fallbackQuizGenerationModels: [.onDevice],
                onDeviceContextSize: { 2000 },
                languageModelForQuizGenerationModel: { quizGenerationModel, _ in
                    quizGenerationModel == .onDevice ? fallbackLanguageModel as any LanguageModel : quotaLimitLanguageModel
                }
            ).makeQuestions(currentReadingPageTexts: ["根拠の文"], previousReadingPageTexts: [], questionKinds: [.written], questionGuidance: nil)

            #expect(questions.map(\.evidenceQuote) == ["根拠の文"])
            #expect(quotaLimitLanguageModel.recorder.requestCount.withLock { $0 } == 1)
            #expect(fallbackLanguageModel.recordedPromptSegments().count == 1)
        }

        /// 実物のクイズは、問いを作るモデルのセッションと、上限に当たった後に作り直すモデルのセッションの両方を、モデルを呼ぶ前に
        /// receiveQuestionLanguageModelSession へ 1 回ずつ渡す (品質チェックが、問い 1 問に使ったトークンの数をこのセッションから読むため)。
        @Test func 実物のクイズは問いを作るたびにモデルを呼ぶ前のセッションを渡す() async throws {
            let quotaLimitLanguageModel = FailingLanguageModel(error: privateCloudComputeQuotaLimitReachedError)
            let fallbackLanguageModel = FakeQuizLanguageModel(acceptsImages: false, evidenceQuote: "根拠の文")
            // 受け取った時点で、そのセッションのモデルがまだ呼ばれていないかを、作るモデルと作り直すモデルの呼ばれた回数で記録する
            let receivedRequestCounts = Mutex<[[Int]]>([])

            // 本文を 1 回で渡せる量は「問いを作るモデルが上限に当たると作り直すモデルで問いを作る」と同じ理由
            var engine = FoundationModelsQuizEngine(
                quizGenerationModel: .privateCloudCompute,
                fallbackQuizGenerationModels: [.onDevice],
                onDeviceContextSize: { 2000 },
                languageModelForQuizGenerationModel: { quizGenerationModel, _ in
                    quizGenerationModel == .onDevice ? fallbackLanguageModel as any LanguageModel : quotaLimitLanguageModel
                }
            )
            engine.receiveQuestionLanguageModelSession = { _ in
                receivedRequestCounts.withLock {
                    $0.append([quotaLimitLanguageModel.recorder.requestCount.withLock { $0 }, fallbackLanguageModel.recordedPromptSegments().count])
                }
            }
            _ = try await engine.makeQuestions(
                currentReadingPageTexts: ["根拠の文"],
                previousReadingPageTexts: [],
                questionKinds: [.written],
                questionGuidance: nil
            )

            // 1 回目は作るモデルを呼ぶ前、2 回目は作るモデルが上限に当たった後で作り直すモデルを呼ぶ前
            #expect(receivedRequestCounts.withLock { $0 } == [[0, 0], [1, 0]])
        }

        /// 作り直すモデルを持たない実物のクイズ (開発者メニューで PCC を選んだ時) は、問いを作るモデルが上限に当たると、問いを作れずに失敗する。
        @Test func 作り直すモデルを持たない実物のクイズは上限に当たると問いを作れない() async throws {
            let quotaLimitLanguageModel = FailingLanguageModel(error: privateCloudComputeQuotaLimitReachedError)
            let fallbackLanguageModel = FakeQuizLanguageModel(acceptsImages: false, evidenceQuote: "根拠の文")
            await #expect {
                // 作った問いを MainActor の外へ返さないため、結果を捨てる (QuizGenerationTests の同じ形のテストと同じ理由)
                _ = try await FoundationModelsQuizEngine(
                    quizGenerationModel: .privateCloudCompute,
                    fallbackQuizGenerationModels: [],
                    onDeviceContextSize: { 2000 },
                    languageModelForQuizGenerationModel: { quizGenerationModel, _ in
                        quizGenerationModel == .onDevice ? fallbackLanguageModel as any LanguageModel : quotaLimitLanguageModel
                    }
                ).makeQuestions(
                    currentReadingPageTexts: ["根拠の文"],
                    previousReadingPageTexts: [],
                    questionKinds: [.written],
                    questionGuidance: nil
                )
            } throws: { error in
                isPrivateCloudComputeServiceFailure(error: error)
            }
            #expect(fallbackLanguageModel.recordedPromptSegments().isEmpty)
        }

        /// 実物のクイズは、判定のモデル (PCC) が上限に当たると、作り直すモデル (端末内のモデル) で判定した結果を返す。
        /// 作り直すモデルを持たない時は、上限のエラーを投げる。
        @Test func 実物のクイズは判定のモデルが上限に当たると作り直すモデルで判定する() async throws {
            let quotaLimitLanguageModel = FailingLanguageModel(error: privateCloudComputeQuotaLimitReachedError)
            let fallbackLanguageModel = FakeJudgementLanguageModel(
                responseJSON: #"{"modelAnswerPoint":"残る","answerPoint":"残る","isCorrect":true}"#
            )
            let languageModelForQuizGenerationModel: (QuizGenerationModel, String?) -> any LanguageModel = { quizGenerationModel, _ in
                quizGenerationModel == .onDevice ? fallbackLanguageModel as any LanguageModel : quotaLimitLanguageModel
            }

            #expect(
                try await FoundationModelsQuizEngine(
                    quizGenerationModel: .privateCloudCompute,
                    fallbackQuizGenerationModels: [.onDevice],
                    languageModelForQuizGenerationModel: languageModelForQuizGenerationModel
                ).judgeWithModel(question: writtenQuestion, answerText: "覚えていやすい")
            )
            #expect(fallbackLanguageModel.recorder.requestCount.withLock { $0 } == 1)
            await #expect {
                try await FoundationModelsQuizEngine(
                    quizGenerationModel: .privateCloudCompute,
                    fallbackQuizGenerationModels: [],
                    languageModelForQuizGenerationModel: languageModelForQuizGenerationModel
                ).judgeWithModel(question: writtenQuestion, answerText: "覚えていやすい")
            } throws: { error in
                isPrivateCloudComputeServiceFailure(error: error)
            }
            #expect(fallbackLanguageModel.recorder.requestCount.withLock { $0 } == 1)
        }

        /// 判定のテストで使う記述の問い。
        var writtenQuestion: Question {
            Question(
                id: UUID(),
                createdDateTime: Date(timeIntervalSince1970: 1_800_000_000),
                kind: .written,
                text: "中断した作業はどうなるか。",
                choices: [],
                modelAnswer: "記憶に残りやすい",
                evidenceQuote: "中断した作業は記憶に残りやすい。",
                readingSession: nil
            )
        }

        /// テストで渡すだけの、呼ばれないセッションを返す (呼び直すかどうかを、セッションの中身でなく作った回数で確かめるため)。
        private func makeFakeLanguageModelSession() -> LanguageModelSession {
            makeLanguageModelSession(languageModel: FailingLanguageModel(error: privateCloudComputeQuotaLimitReachedError), instructions: "使わない")
        }
    #endif
}

#if compiler(>=6.4)
    /// PCC の 1 日の上限に当たった時の error の説明。bannzai-mbp-3 の品質チェックで PCC から出た文言 ( https://github.com/bannzai/doquiz/pull/194 の commit 4618a3b )。
    nonisolated let privateCloudComputeQuotaLimitReachedDebugDescription = "Usage quota reached (userDeviceRateLimit)"

    /// PCC の 1 日の上限に当たった時に `PrivateCloudComputeLanguageModel` が投げる error。
    nonisolated var privateCloudComputeQuotaLimitReachedError: PrivateCloudComputeLanguageModel.Error {
        .quotaLimitReached(.init(debugDescription: privateCloudComputeQuotaLimitReachedDebugDescription))
    }

    /// 呼ばれると、決めた error を投げる偽のモデル。呼ばれた回数を数える。
    nonisolated struct FailingLanguageModel: LanguageModel {
        /// 呼ばれた時に投げる error。
        let error: any Error
        /// 呼ばれた回数を数える入れ物。同じ偽のモデルのセッションどうしで共有する。
        let recorder = FakeJudgementLanguageModelRecorder()

        /// 出力の形の指定だけを受け付けると宣言する (問いと判定の出力の形を指定して呼ばれるため)。
        var capabilities: LanguageModelCapabilities {
            LanguageModelCapabilities([.guidedGeneration])
        }

        /// 実行側を作る時の設定。実行側は設定を使わないため、決まった値を渡す。
        var executorConfiguration: Int {
            0
        }

        /// 呼ばれた回数を 1 増やし、モデルが持つ error を投げる実行側。
        nonisolated struct Executor: LanguageModelExecutor {
            /// 実行側を作る。LanguageModelExecutor が init(configuration:) を求めるため書く。設定は使わない。
            init(configuration: Int) {}

            /// 呼ばれた回数を 1 増やし、モデルが持つ error を投げる。
            nonisolated(nonsending) func respond(
                to request: LanguageModelExecutorGenerationRequest,
                model: FailingLanguageModel,
                streamingInto channel: LanguageModelExecutorGenerationChannel
            ) async throws {
                model.recorder.requestCount.withLock { $0 += 1 }
                throw model.error
            }
        }
    }
#endif
