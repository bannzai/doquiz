import Foundation
import Testing

@testable import Doquiz

#if compiler(>=6.4)
    import FoundationModels

    /// 品質チェックで本文から問いを作る時に、モデルの利用の上限に当たったことだけを `qualityCheckModelUsageLimit` が見分けることを確かめる
    /// (上限で止まる実行が、安全の検査や通信の失敗のような、本文ごとの失敗で止まらないようにするため)。
    struct QualityCheckModelUsageLimitTests {
        /// 上限が戻る日時の例。
        let resetDate = Date(timeIntervalSince1970: 1_800_000_000)

        /// PCC の 1 日の上限に当たった時は、上限が戻る日時とモデルの説明を返す (説明の文言は bannzai-mbp-3 の PCC で出たもの)。
        @Test func 利用者のPCCの1日の上限に当たった時は戻る日時と説明を返す() throws {
            let usageLimit = try #require(
                qualityCheckModelUsageLimit(
                    error: PrivateCloudComputeLanguageModel.Error.quotaLimitReached(
                        .init(resetDate: resetDate, debugDescription: "Usage quota reached (userDeviceRateLimit)")
                    )
                )
            )
            #expect(usageLimit.resetDate == resetDate)
            #expect(usageLimit.debugDescription == "Usage quota reached (userDeviceRateLimit)")
        }

        /// 上限が戻る日時が分からない時も上限として返し、日時は nil にする。
        @Test func 戻る日時が分からない上限も上限として返す() throws {
            #expect(
                try #require(
                    qualityCheckModelUsageLimit(error: PrivateCloudComputeLanguageModel.Error.quotaLimitReached(.init(debugDescription: "quota")))
                ).resetDate == nil
            )
        }

        /// 呼ぶ頻度の上限に当たった時も、上限が戻る日時とモデルの説明を返す。
        @Test func 呼ぶ頻度の上限に当たった時は戻る日時と説明を返す() throws {
            let usageLimit = try #require(
                qualityCheckModelUsageLimit(error: LanguageModelError.rateLimited(.init(resetDate: resetDate, debugDescription: "rate limited")))
            )
            #expect(usageLimit.resetDate == resetDate)
            #expect(usageLimit.debugDescription == "rate limited")
        }

        /// OpenAI・Gemini が HTTP 429 を返した時は上限として返す。戻る日時は応答から読まないため nil。
        @Test func 状態の番号429はOpenAIとGeminiでも上限として返す() throws {
            #expect(try #require(qualityCheckModelUsageLimit(error: ChatCompletionsError.unexpectedStatus(statusCode: 429))).resetDate == nil)
        }

        /// 同じ OpenAI・Gemini のエラーでも、429 でない status と status の無い失敗・応答に文が無い失敗は上限として返さない。
        @Test func 状態の番号が429でないOpenAIとGeminiの失敗は上限として返さない() {
            #expect(qualityCheckModelUsageLimit(error: ChatCompletionsError.unexpectedStatus(statusCode: 500)) == nil)
            #expect(qualityCheckModelUsageLimit(error: ChatCompletionsError.unexpectedStatus(statusCode: 401)) == nil)
            #expect(qualityCheckModelUsageLimit(error: ChatCompletionsError.unexpectedStatus(statusCode: nil)) == nil)
            #expect(qualityCheckModelUsageLimit(error: ChatCompletionsError.noContent) == nil)
        }

        /// 同じ PCC のエラーでも、上限でない失敗 (通信の失敗・サービスが使えない) は上限として返さない。
        @Test func 同じPCCのエラーでも上限でない失敗は上限として返さない() {
            #expect(qualityCheckModelUsageLimit(error: PrivateCloudComputeLanguageModel.Error.networkFailure(.init(debugDescription: "network"))) == nil)
            #expect(
                qualityCheckModelUsageLimit(error: PrivateCloudComputeLanguageModel.Error.serviceUnavailable(.init(debugDescription: "unavailable"))) == nil
            )
        }

        /// 同じモデルのエラーでも、本文ごとの失敗 (安全の検査) は上限として返さない (bannzai-mbp-3 の PCC で、上限の前に出た失敗の文言)。
        @Test func 安全の検査の失敗は上限として返さない() {
            #expect(
                qualityCheckModelUsageLimit(
                    error: LanguageModelError.guardrailViolation(.init(debugDescription: "Streamed response may contain sensitive or unsafe content"))
                ) == nil
            )
        }

        /// Foundation Models のエラーでないものは上限として返さない。説明に上限の文言を含んでいても、文言では見分けない。
        @Test func モデルのエラーでないものは説明が似ていても上限として返さない() {
            /// 説明だけが上限の文言と同じ、Foundation Models のものでないエラー。
            struct OtherError: Error, CustomStringConvertible {
                /// 上限の文言 (bannzai-mbp-3 の PCC で出たもの) と同じ説明。
                var description: String { "Usage quota reached (userDeviceRateLimit)" }
            }
            #expect(qualityCheckModelUsageLimit(error: OtherError()) == nil)
        }
    }
#endif
