import DoquizClaude
import Foundation
import FoundationModels
import Testing

@testable import Doquiz

/// 配るビルドが Claude を App Attest で呼べる時に Claude Haiku を選ぶことと、Claude が使えない失敗をした時に PCC・端末内のモデルの順に作り直すことを、
/// 実物のモデルを呼ばずに確かめる (issue https://github.com/bannzai/doquiz/issues/264 )。
@MainActor struct ClaudeFallbackTests {
    /// Claude を呼べる時は Claude Haiku を選び、作り直すモデルは PCC・端末内のモデルの順で、PCC を使えない時は端末内のモデルだけにする。
    @Test func 配るビルドはClaudeを呼べる時にClaudeHaikuを選ぶ() {
        #expect(
            releasedQuizGenerationModels(
                isClaudeAvailable: true,
                hasEntitlement: true,
                isPrivateCloudComputeLanguageModelAvailable: true,
                isOnDeviceModelAvailable: true
            ) == (model: .claudeHaiku, fallbackModels: [.privateCloudCompute, .onDevice])
        )
        #expect(
            releasedQuizGenerationModels(
                isClaudeAvailable: true,
                hasEntitlement: false,
                isPrivateCloudComputeLanguageModelAvailable: true,
                isOnDeviceModelAvailable: true
            ) == (model: .claudeHaiku, fallbackModels: [.onDevice])
        )
    }

    /// 端末内のモデルが使えない端末では、Claude を呼べても端末内のモデルを選ぶ (読書を始められる端末を変えないため)。
    @Test func 端末内のモデルが使えない時はClaudeを選ばない() {
        #expect(
            releasedQuizGenerationModels(
                isClaudeAvailable: true,
                hasEntitlement: true,
                isPrivateCloudComputeLanguageModelAvailable: true,
                isOnDeviceModelAvailable: false
            ) == (model: .onDevice, fallbackModels: [])
        )
    }

    /// 今の同意の説明に同意していない時は、Claude を呼べても端末内のモデルだけを使い、Claude にも PCC にも送らない。同意した後は Claude を使う。
    @Test func 今の同意の説明に同意するまでClaudeを使わない() {
        for (hasAgreedToScreenCapture, expectedModels) in [
            (false, [QuizGenerationModel.onDevice]),
            (true, [.claudeHaiku, .privateCloudCompute, .onDevice]),
        ] {
            let selection = quizGenerationSelection(
                storedInput: nil,
                storedModel: nil,
                hasDeveloperMenu: false,
                releasedQuizGenerationModels: (model: .claudeHaiku, fallbackModels: [.privateCloudCompute, .onDevice]),
                hasAgreedToScreenCapture: hasAgreedToScreenCapture
            )
            #expect([selection.model] + selection.fallbackModels == expectedModels)
        }
    }

    /// 前の版の説明 (「本文をサーバーに送りません」と「Apple の外のサーバーには送りません」) に同意した端末は、今の説明に同意していない扱いになる。
    @Test func 前の版の説明への同意は今の説明への同意にならない() throws {
        let suiteName = "ClaudeFallbackTests.\(UUID().uuidString)"
        let userDefaults = try #require(UserDefaults(suiteName: suiteName))
        defer { userDefaults.removePersistentDomain(forName: suiteName) }
        for previousKey in ["hasAgreedToScreenCapture", "hasAgreedToScreenCaptureWithPrivateCloudCompute"] {
            userDefaults.set(true, forKey: previousKey)
        }

        #expect(!userDefaults.bool(forKey: hasAgreedToScreenCaptureKey))
    }

    #if compiler(>=6.4)
        /// 圏外・App Attest の失敗・型を参照できない失敗は、Claude の時だけ作り直す対象にする。上限と時間切れは PCC と同じく対象にする。
        @Test func 圏外とAppAttestの失敗はClaudeの時に作り直す対象にする() {
            for error in [URLError(.notConnectedToInternet), ClaudeError.attestationFailed, ClaudeError.attestationUnsupported, UnknownServiceError()] as [any Error] {
                #expect(isModelServiceFailure(error: error, quizGenerationModel: .claudeHaiku))
                #expect(!isModelServiceFailure(error: error, quizGenerationModel: .privateCloudCompute))
            }
            for error in [
                LanguageModelError.rateLimited(.init(resetDate: nil, debugDescription: "rate limited")),
                LanguageModelError.timeout(.init(debugDescription: "timeout")),
            ] as [any Error] {
                #expect(isModelServiceFailure(error: error, quizGenerationModel: .claudeHaiku))
            }
        }

        /// 本文に関わる失敗 (安全の検査・拒否) と中止は、Claude でも作り直す対象にしない。
        @Test func 本文に関わる失敗と中止はClaudeでも作り直さない() {
            for error in [
                LanguageModelError.guardrailViolation(.init(debugDescription: "May contain unsafe content")),
                LanguageModelError.refusal(.init(explanation: "拒否", debugDescription: "拒否")),
                CancellationError(),
                URLError(.cancelled),
            ] as [any Error] {
                #expect(!isModelServiceFailure(error: error, quizGenerationModel: .claudeHaiku))
            }
        }

        /// Claude の実行側が投げた失敗は LanguageModelSession を通っても見分けられ、PCC も上限に当たると、端末内のモデルで問いを作る。
        @Test func 実物のクイズはClaudeとPCCが失敗すると端末内のモデルで問いを作る() async throws {
            for error in [URLError(.notConnectedToInternet), ClaudeError.attestationFailed, UnknownServiceError()] as [any Error] {
                let failingLanguageModel = FailingLanguageModel(error: error)
                let quotaLimitLanguageModel = QuotaLimitReachedLanguageModel()
                let onDeviceLanguageModel = FakeQuizLanguageModel(acceptsImages: false, evidenceQuote: "根拠の文")

                // 問いを作る処理は MainActor の外へ値を返すため、#expect の中で呼ばずに一度受ける (QuizGenerationTests の同じ形のテストと同じ理由)
                let questions = try await FoundationModelsQuizEngine(
                    quizGenerationModel: .claudeHaiku,
                    fallbackQuizGenerationModels: [.privateCloudCompute, .onDevice],
                    onDeviceContextSize: { 2000 },
                    languageModelForQuizGenerationModel: { quizGenerationModel, _ in
                        switch quizGenerationModel {
                        case .claudeHaiku: failingLanguageModel
                        case .privateCloudCompute: quotaLimitLanguageModel
                        default: onDeviceLanguageModel
                        }
                    }
                ).makeQuestions(currentReadingPageTexts: ["根拠の文"], previousReadingPageTexts: [], questionKinds: [.written], questionGuidance: nil)

                #expect(questions.map(\.evidenceQuote) == ["根拠の文"])
                #expect(failingLanguageModel.recorder.requestCount.withLock { $0 } == 1)
                #expect(quotaLimitLanguageModel.recorder.requestCount.withLock { $0 } == 1)
                #expect(onDeviceLanguageModel.recordedPromptSegments().count == 1)
            }
        }

        /// 判定のモデルの Claude が失敗すると、次の PCC で判定し、端末内のモデルは呼ばない。
        @Test func 実物のクイズはClaudeが失敗するとPCCで判定する() async throws {
            let privateCloudComputeLanguageModel = FakeJudgementLanguageModel(
                responseJSON: #"{"modelAnswerPoint":"残る","answerPoint":"残る","isCorrect":true}"#
            )
            let onDeviceLanguageModel = QuotaLimitReachedLanguageModel()

            #expect(
                try await FoundationModelsQuizEngine(
                    quizGenerationModel: .claudeHaiku,
                    fallbackQuizGenerationModels: [.privateCloudCompute, .onDevice],
                    languageModelForQuizGenerationModel: { quizGenerationModel, _ in
                        switch quizGenerationModel {
                        case .claudeHaiku: FailingLanguageModel(error: URLError(.notConnectedToInternet))
                        case .privateCloudCompute: privateCloudComputeLanguageModel
                        default: onDeviceLanguageModel
                        }
                    }
                ).judgeWithModel(
                    question: Question(
                        id: UUID(),
                        createdDateTime: Date(timeIntervalSince1970: 1_800_000_000),
                        kind: .written,
                        text: "中断した作業はどうなるか。",
                        choices: [],
                        modelAnswer: "記憶に残りやすい",
                        evidenceQuote: "中断した作業は記憶に残りやすい。",
                        readingSession: nil
                    ),
                    answerText: "覚えていやすい"
                )
            )
            #expect(privateCloudComputeLanguageModel.recorder.requestCount.withLock { $0 } == 1)
            #expect(onDeviceLanguageModel.recorder.requestCount.withLock { $0 } == 0)
        }
    #endif
}

#if compiler(>=6.4)
    /// ClaudeForFoundationModels の `APIError` (残高不足・権限・サーバーの失敗) のように、アプリから型を参照できない失敗の代わり。
    nonisolated struct UnknownServiceError: Error {}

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
