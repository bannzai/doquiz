import Foundation
import Synchronization
import Testing

@testable import Doquiz

#if compiler(>=6.4)
    import FoundationModels

    /// `judgeAnswer` が、候補ごとに答えの形の検査とモデルの出力の形を使い分けることを確かめる
    /// (issue https://github.com/bannzai/doquiz/issues/182 。PR https://github.com/bannzai/doquiz/pull/184 のレビューで、部品をつないだ判定のテストが無いと指摘された)。
    struct JudgeAnswerTests {
        /// 記述の問い。模範の答えは「記憶に残りやすい」。
        let writtenQuestion = Question(
            id: UUID(),
            createdDateTime: Date(timeIntervalSince1970: 1_800_000_000),
            kind: .written,
            text: "中断した作業はどうなるか。",
            choices: [],
            modelAnswer: "記憶に残りやすい",
            evidenceQuote: "中断した作業は記憶に残りやすい。",
            readingSession: nil
        )

        /// 偽のモデル `fakeLanguageModel` のセッションで、`answerText` を候補 `judgementPromptCandidate` で判定する。
        func judge(fakeLanguageModel: FakeJudgementLanguageModel, answerText: String, judgementPromptCandidate: JudgementPromptCandidate) async throws -> Bool {
            try await judgeAnswer(
                languageModelSession: LanguageModelSession(model: fakeLanguageModel, instructions: "判定する"),
                question: writtenQuestion,
                answerText: answerText,
                judgementPromptCandidate: judgementPromptCandidate,
                maximumResponseTokens: nil
            )
        }

        /// 配るビルドの候補は、答えの形が合わない答え (同じ 1 文字の繰り返し) をモデルを呼ばずに合っていないとする。
        @Test func 配る候補は答えの形が合わない答えをモデルを呼ばずに合っていないとする() async throws {
            let fakeLanguageModel = FakeJudgementLanguageModel(responseJSON: #"{"modelAnswerPoint":"残る","answerPoint":"なし","isCorrect":true}"#)
            #expect(try await !judge(fakeLanguageModel: fakeLanguageModel, answerText: "あああああ", judgementPromptCandidate: releasedJudgementPromptCandidate))
            #expect(fakeLanguageModel.recorder.requestCount.withLock { $0 } == 0)
        }

        /// 配るビルドの候補は、答えの形が合う答えはモデルに渡し、モデルの `isCorrect` を返す。
        @Test(arguments: [true, false])
        func 配る候補は答えの形が合う答えをモデルで判定する(isCorrect: Bool) async throws {
            let fakeLanguageModel = FakeJudgementLanguageModel(responseJSON: #"{"modelAnswerPoint":"残る","answerPoint":"残る","isCorrect":\#(isCorrect)}"#)
            #expect(try await judge(fakeLanguageModel: fakeLanguageModel, answerText: "覚えていやすい", judgementPromptCandidate: releasedJudgementPromptCandidate) == isCorrect)
            #expect(fakeLanguageModel.recorder.requestCount.withLock { $0 } == 1)
        }

        /// `original` (main の判定と比べる基準) は答えの形を検査せず、答えの形が合わない答えもモデルに渡す。
        @Test func originalは答えの形が合わない答えもモデルに渡す() async throws {
            let fakeLanguageModel = FakeJudgementLanguageModel(responseJSON: "true")
            // 返った値は見ない: 確かめるのはモデルを呼んだことで、偽のモデルの出力を Bool に読めるかは確かめる対象でないため
            _ = try? await judge(fakeLanguageModel: fakeLanguageModel, answerText: "あああああ", judgementPromptCandidate: .original)
            #expect(fakeLanguageModel.recorder.requestCount.withLock { $0 } == 1)
        }

        /// `contradictionCheck` は、逆か否定でなく (`contradictsModelAnswer` が false)、同じ意味 (`isSameMeaning` が true) の時だけ合っているとする。
        @Test(arguments: [(false, true, true), (true, true, false), (false, false, false), (true, false, false)])
        func 逆か否定かを先に答えさせる候補は逆でなく同じ意味の時だけ合っているとする(
            contradictsModelAnswer: Bool,
            isSameMeaning: Bool,
            isCorrect: Bool
        ) async throws {
            #expect(
                try await judge(
                    fakeLanguageModel: FakeJudgementLanguageModel(
                        responseJSON: #"{"contradictsModelAnswer":\#(contradictsModelAnswer),"isSameMeaning":\#(isSameMeaning)}"#
                    ),
                    answerText: "覚えていやすい",
                    judgementPromptCandidate: .contradictionCheck
                ) == isCorrect
            )
        }
    }

    /// 実物のモデルを呼ばずに、決まった JSON の判定を返し、呼ばれた回数を数える、偽のモデル。
    nonisolated struct FakeJudgementLanguageModel: LanguageModel {
        /// 判定として返す JSON の文字列。候補が求める出力の形 (`GeneratedJudgement` 等) に合わせてテストが決める。
        let responseJSON: String
        /// 呼ばれた回数を数える入れ物。同じ偽のモデルのセッションどうしで共有する。
        let recorder = FakeJudgementLanguageModelRecorder()

        /// 出力の形の指定だけを受け付けると宣言する (判定は画像を渡さないため)。
        var capabilities: LanguageModelCapabilities {
            LanguageModelCapabilities([.guidedGeneration])
        }

        /// 実行側を作る時の設定。実行側は respond の model から値を読み、設定を使わないため、決まった値を渡す。
        var executorConfiguration: Int {
            0
        }

        /// 呼ばれた回数を数え、`model.responseJSON` を返す実行側。
        nonisolated struct Executor: LanguageModelExecutor {
            /// 実行側を作る。LanguageModelExecutor が init(configuration:) を求めるため書く。設定は使わない。
            init(configuration: Int) {}

            /// 呼ばれた回数を 1 増やし、`model.responseJSON` を返す。
            nonisolated(nonsending) func respond(
                to request: LanguageModelExecutorGenerationRequest,
                model: FakeJudgementLanguageModel,
                streamingInto channel: LanguageModelExecutorGenerationChannel
            ) async throws {
                model.recorder.requestCount.withLock { $0 += 1 }
                // tokenCount は 0: 使ったトークンの数をテストは読まないため
                await channel.send(.response(action: .appendText(model.responseJSON, tokenCount: 0)))
            }
        }
    }

    /// 偽の判定のモデルが呼ばれた回数を貯める入れ物。モデルの実行側 (別のタスク) から書き、テストから読む。
    nonisolated final class FakeJudgementLanguageModelRecorder: Sendable {
        /// 呼ばれた回数。最初は 0 (まだ 1 回も呼ばれていないため)。
        let requestCount = Mutex(0)
    }
#endif
