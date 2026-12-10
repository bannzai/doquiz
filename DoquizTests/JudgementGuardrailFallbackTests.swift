import Foundation
import Testing

@testable import Doquiz

#if compiler(>=6.4)
    import FoundationModels

    /// 判定のモデルが安全の検査で判定を返せなかった時だけ、`guardrailFallbackJudgementPromptCandidate` で判定し直すことを確かめる
    /// (issue https://github.com/bannzai/doquiz/issues/182 の配るビルドの候補は、関係の無い答えと意味の無い文字で安全の検査に当たることがあったため)。
    struct JudgementGuardrailFallbackTests {
        /// 端末内のモデルが安全の検査で投げたのと同じ形のエラー (文言は macOS 27.2.1 の品質チェックで出たもの)。
        let guardrailViolationError = LanguageModelError.guardrailViolation(.init(debugDescription: "May contain unsafe content"))

        /// 安全の検査ではないエラー。
        struct OtherJudgementError: Error {}

        /// 配るビルドの候補が安全の検査に当たった時は、判定し直す候補で判定し、その結果を返す。
        @Test func 安全の検査に当たった時は判定し直す候補の結果を返す() async throws {
            for fallbackResult in [true, false] {
                var judgedPromptCandidates: [JudgementPromptCandidate] = []
                let isCorrect = try await judgeFallingBackOnGuardrailViolation(judgementPromptCandidate: releasedJudgementPromptCandidate) { judgedPromptCandidate in
                    judgedPromptCandidates.append(judgedPromptCandidate)
                    if judgedPromptCandidate == releasedJudgementPromptCandidate {
                        throw guardrailViolationError
                    }
                    return fallbackResult
                }
                #expect(isCorrect == fallbackResult)
                #expect(judgedPromptCandidates == [.pointsBeforeVerdictWithParaphraseExamples, .pointsBeforeVerdictWithSameMeaningExamples])
            }
        }

        /// エラーが無ければ、判定し直さずに最初の判定を返す。
        @Test func 判定を返せた時は判定し直さない() async throws {
            var judgedPromptCandidates: [JudgementPromptCandidate] = []
            let isCorrect = try await judgeFallingBackOnGuardrailViolation(judgementPromptCandidate: releasedJudgementPromptCandidate) { judgedPromptCandidate in
                judgedPromptCandidates.append(judgedPromptCandidate)
                return false
            }
            #expect(!isCorrect)
            #expect(judgedPromptCandidates == [releasedJudgementPromptCandidate])
        }

        /// 安全の検査ではないエラー (モデルの拒否・アプリのエラー) は、判定し直さずにそのまま投げる。
        @Test func 安全の検査ではないエラーは判定し直さずに投げる() async throws {
            for error in [LanguageModelError.refusal(.init(explanation: "拒否", debugDescription: "拒否")), OtherJudgementError()] as [any Error] {
                var judgedPromptCandidates: [JudgementPromptCandidate] = []
                await #expect(throws: (any Error).self) {
                    try await judgeFallingBackOnGuardrailViolation(judgementPromptCandidate: releasedJudgementPromptCandidate) { judgedPromptCandidate in
                        judgedPromptCandidates.append(judgedPromptCandidate)
                        throw error
                    }
                }
                #expect(judgedPromptCandidates == [releasedJudgementPromptCandidate])
            }
        }

        /// `original` (main と比べる基準) と判定し直す候補そのものは、安全の検査に当たっても判定し直さずに投げる。
        @Test func 基準の候補と判定し直す候補は判定し直さない() async throws {
            for judgementPromptCandidate in [JudgementPromptCandidate.original, guardrailFallbackJudgementPromptCandidate] {
                var judgedPromptCandidates: [JudgementPromptCandidate] = []
                await #expect(throws: LanguageModelError.self) {
                    try await judgeFallingBackOnGuardrailViolation(judgementPromptCandidate: judgementPromptCandidate) { judgedPromptCandidate in
                        judgedPromptCandidates.append(judgedPromptCandidate)
                        throw guardrailViolationError
                    }
                }
                #expect(judgedPromptCandidates == [judgementPromptCandidate])
            }
        }

        /// 判定し直しも安全の検査に当たった時は、もう判定し直さずに投げる。
        @Test func 判定し直しも安全の検査に当たった時は投げる() async throws {
            var judgedPromptCandidates: [JudgementPromptCandidate] = []
            await #expect(throws: LanguageModelError.self) {
                try await judgeFallingBackOnGuardrailViolation(judgementPromptCandidate: releasedJudgementPromptCandidate) { judgedPromptCandidate in
                    judgedPromptCandidates.append(judgedPromptCandidate)
                    throw guardrailViolationError
                }
            }
            #expect(judgedPromptCandidates == [releasedJudgementPromptCandidate, guardrailFallbackJudgementPromptCandidate])
        }

        /// 安全の検査のエラーだけを安全の検査とし、同じ `LanguageModelError` の別の理由とほかのエラーは安全の検査としない。
        @Test func 安全の検査のエラーだけを見分ける() {
            #expect(isGuardrailViolation(error: guardrailViolationError))
            #expect(!isGuardrailViolation(error: LanguageModelError.refusal(.init(explanation: "拒否", debugDescription: "拒否"))))
            #expect(!isGuardrailViolation(error: OtherJudgementError()))
        }
    }
#endif
