import CoreGraphics
import Foundation
import FoundationModels
import Synchronization
import Testing

@testable import Doquiz

/// 問いの作り方 (入力とモデル) の選び方・選べない理由・画像の入力の問いの割り当てと、選んだ組み合わせが問いを作る処理に渡ることを、実物のモデルを呼ばずに確かめる。
@MainActor struct QuizGenerationTests {
    /// 配るビルド (開発者メニューが無いビルド) では、開発者メニューのあるビルドで画像の入力と OpenAI を保存した端末でも、本文の文字列と端末内のモデルで作る。
    @Test func 配るビルドは保存した値を見ずに本文の文字列と端末内のモデルで作る() {
        let selection = quizGenerationSelection(storedInput: .pageImage, storedModel: .openAI, hasDeveloperMenu: false)

        #expect(selection.input == .pageText)
        #expect(selection.model == .onDevice)
    }

    /// 配るビルドが作る `FoundationModelsQuizEngine()` の既定は、本文の文字列と端末内のモデルで、ページの画像を持たない。
    @Test func 引数を渡さずに作った実物のクイズは本文の文字列と端末内のモデルを使う() {
        let quizEngine = FoundationModelsQuizEngine()

        #expect(quizEngine.quizGenerationInput == .pageText)
        #expect(quizEngine.quizGenerationModel == .onDevice)
        #expect(quizEngine.currentReadingPageImages.isEmpty)
    }

    /// 開発者メニューのあるビルドでは、保存した値で作り、保存していない値は本文の文字列と端末内のモデルにする。
    @Test func 開発者メニューのあるビルドは保存した値で作り保存していない値は既定にする() {
        let storedSelection = quizGenerationSelection(storedInput: .pageImage, storedModel: .privateCloudCompute, hasDeveloperMenu: true)
        let partlyStoredSelection = quizGenerationSelection(storedInput: nil, storedModel: .gemini, hasDeveloperMenu: true)

        #expect(storedSelection.input == .pageImage)
        #expect(storedSelection.model == .privateCloudCompute)
        #expect(partlyStoredSelection.input == .pageText)
        #expect(partlyStoredSelection.model == .gemini)
    }

    /// テストは開発用のビルド (DEBUG) で動くため、実物のクイズは問いを作った組み合わせの文を返す。
    @Test func 開発用のビルドの実物のクイズは組み合わせの文を返す() {
        #expect(FoundationModelsQuizEngine().quizGenerationLabelText == "本文の文字列 × 端末内のモデル")
        #expect(
            FoundationModelsQuizEngine(quizGenerationInput: .pageImage, quizGenerationModel: .privateCloudCompute).quizGenerationLabelText
                == "ページの画像 × PCC"
        )
    }

    /// モデルが使えない時は、モデルの種類ごとの理由を返す (画像を受け付けるかより先に見る)。
    @Test func モデルが使えない時はモデルの種類ごとの理由を返す() {
        #expect(
            quizGenerationUnavailableReason(quizGenerationInput: .pageImage, quizGenerationModel: .onDevice, isModelAvailable: false, acceptsImages: false)
                == "端末内のモデルが使えない"
        )
        #expect(
            quizGenerationUnavailableReason(
                quizGenerationInput: .pageText,
                quizGenerationModel: .privateCloudCompute,
                isModelAvailable: false,
                acceptsImages: true
            ) == "PCC が使えない"
        )
        #expect(
            quizGenerationUnavailableReason(quizGenerationInput: .pageText, quizGenerationModel: .openAI, isModelAvailable: false, acceptsImages: false)
                == "API キーが保存されていない"
        )
        #expect(
            quizGenerationUnavailableReason(quizGenerationInput: .pageText, quizGenerationModel: .gemini, isModelAvailable: false, acceptsImages: false)
                == "API キーが保存されていない"
        )
    }

    /// 使えるモデルでは、画像を受け付けないモデルの画像の入力だけを選べず、文字列の入力はいつでも選べる。
    @Test func 画像を受け付けないモデルでは画像の入力だけを選べない() {
        #expect(
            quizGenerationUnavailableReason(quizGenerationInput: .pageImage, quizGenerationModel: .openAI, isModelAvailable: true, acceptsImages: false)
                == "このモデルは画像を受け付けない"
        )
        #expect(
            quizGenerationUnavailableReason(quizGenerationInput: .pageText, quizGenerationModel: .openAI, isModelAvailable: true, acceptsImages: false)
                == nil
        )
        #expect(
            quizGenerationUnavailableReason(quizGenerationInput: .pageImage, quizGenerationModel: .onDevice, isModelAvailable: true, acceptsImages: true)
                == nil
        )
    }

    /// API キーの入力欄に貼り付けた前後の空白と改行は取り除いて保存する。空白だけの入力は空になる。
    @Test func apiキーは前後の空白と改行を除いて保存する() {
        #expect(quizModelAPIKey(enteredText: " \nsk-test-key\n ") == "sk-test-key")
        #expect(quizModelAPIKey(enteredText: " \n ").isEmpty)
    }

    /// 画像の入力の問いは、文字列の入力と同じ数を作り、問いの種類を順に繰り返し、ページの数を問いの数で等分した区間の先頭のページを使う。
    @Test func 画像の入力の問いはページを等分した区間の先頭のページを使う() {
        // 4 ページで 1601 文字 (問い 3 問) にする。
        let pageImageQuestionPlans = planPageImageQuestions(
            currentReadingPageTexts: [String(repeating: "あ", count: 800), String(repeating: "い", count: 800), "う", ""],
            questionKinds: [.written, .comprehension]
        )

        #expect(pageImageQuestionPlans.map(\.questionKind) == [.written, .comprehension, .written])
        #expect(pageImageQuestionPlans.map(\.pageIndex) == [0, 1, 2])
    }

    /// 本文が空か、問いの種類が選ばれていない時は、画像の入力の問いを作らない。
    @Test func 本文か問いの種類が無い時は画像の入力の問いを作らない() {
        #expect(planPageImageQuestions(currentReadingPageTexts: [], questionKinds: [.written]).isEmpty)
        #expect(planPageImageQuestions(currentReadingPageTexts: ["本文"], questionKinds: []).isEmpty)
    }

    #if compiler(>=6.4)
        /// 選んだモデルの種類ごとに、そのモデルの Foundation Models の型 (OpenAI と Gemini は、それぞれの提供元の接続先) を作る。
        @Test func 選んだモデルの種類ごとにそのモデルの型を作る() throws {
            #expect(quizLanguageModel(quizGenerationModel: .onDevice, apiKeyKeychainService: testKeychainService) is SystemLanguageModel)
            #expect(
                quizLanguageModel(quizGenerationModel: .privateCloudCompute, apiKeyKeychainService: testKeychainService)
                    is PrivateCloudComputeLanguageModel
            )
            let openAILanguageModel = try #require(
                quizLanguageModel(quizGenerationModel: .openAI, apiKeyKeychainService: testKeychainService) as? ChatCompletionsLanguageModel
            )
            let geminiLanguageModel = try #require(
                quizLanguageModel(quizGenerationModel: .gemini, apiKeyKeychainService: testKeychainService) as? ChatCompletionsLanguageModel
            )
            #expect(openAILanguageModel.baseURL.host() == "api.openai.com")
            #expect(openAILanguageModel.apiKeyQuizGenerationModel == .openAI)
            #expect(geminiLanguageModel.baseURL.host() == "generativelanguage.googleapis.com")
            #expect(geminiLanguageModel.apiKeyQuizGenerationModel == .gemini)
            // OpenAI と Gemini は画像を受け付けないと宣言する (画像を送る形を実装していないため)
            #expect(!openAILanguageModel.capabilities.contains(.vision))
        }

        /// 本文の文字列の入力では、モデルへの依頼に今回の本文が文字列で入り、画像は入らない。モデルが返した問いを検査して返す。
        @Test func 本文の文字列の入力ではモデルに本文を文字列で渡す() async throws {
            let fakeLanguageModel = FakeQuizLanguageModel(acceptsImages: true, evidenceQuote: "一枚目の本文")

            // 問いを作る処理は MainActor の外へ値を返すため、#expect の中で呼ばずに一度受ける (Swift 6 の region isolation の検査が通らない)
            let questions = try await makePageTextQuestions(
                makeLanguageModelSession: { makeLanguageModelSession(languageModel: fakeLanguageModel, instructions: questionInstructions) },
                currentReadingPageTexts: ["一枚目の本文"],
                previousReadingPageTexts: [],
                questionKinds: [.written],
                questionGuidance: nil,
                characterLimit: 1000
            )

            #expect(questions.map(\.evidenceQuote) == ["一枚目の本文"])
            let promptSegments = try #require(fakeLanguageModel.recordedPromptSegments().first)
            #expect(fakeLanguageModel.recordedPromptSegments().count == 1)
            #expect(joinedText(segments: promptSegments).contains("今回読んだ本文:\n一枚目の本文"))
            #expect(!promptSegments.contains { if case .attachment = $0 { true } else { false } })
        }

        /// 画像の入力では、問い 1 問ごとにページの画像 1 枚を添えてモデルを呼び、作った問いは、そのページの本文で検査する。
        /// 1 問目は根拠の引用がある 1 ページ目、2 問目は引用が無い 2 ページ目に割り当たるため、1 問目だけが残る。
        @Test func 画像の入力では問いごとにページの画像を1枚渡しそのページの本文で検査する() async throws {
            let fakeLanguageModel = FakeQuizLanguageModel(acceptsImages: true, evidenceQuote: "根拠の文")

            // 理由は上のテストと同じ
            let questions = try await makePageImageQuestions(
                makeLanguageModelSession: { makeLanguageModelSession(languageModel: fakeLanguageModel, instructions: questionInstructions) },
                acceptsImages: fakeLanguageModel.capabilities.contains(.vision),
                // 2 ページで 1601 文字 (問い 2 問) にする。
                currentReadingPageTexts: ["根拠の文" + String(repeating: "あ", count: 796), String(repeating: "い", count: 801)],
                currentReadingPageImages: [try makeImage(), try makeImage()],
                questionKinds: [.written],
                questionGuidance: nil
            )

            #expect(questions.map(\.evidenceQuote) == ["根拠の文"])
            let recordedPromptSegments = fakeLanguageModel.recordedPromptSegments()
            #expect(recordedPromptSegments.count == 2)
            #expect(
                recordedPromptSegments.map { promptSegments in
                    promptSegments.filter { if case .attachment = $0 { true } else { false } }.count
                } == [1, 1])
            #expect(recordedPromptSegments.allSatisfy { !joinedText(segments: $0).contains("今回読んだ本文:") })
        }

        /// 画像を受け付けないモデルで画像の入力を選んでいる時は、モデルを呼ばずに作れない理由を投げる (文字列の入力へ黙って切り替えない)。
        @Test func 画像を受け付けないモデルでは画像の入力の問いを作らずに理由を投げる() async throws {
            let fakeLanguageModel = FakeQuizLanguageModel(acceptsImages: false, evidenceQuote: "本文")

            await #expect {
                // 作った問いを MainActor の外へ返さないため、結果を捨てる (Swift 6 の region isolation の検査が通らない)
                _ = try await makePageImageQuestions(
                    makeLanguageModelSession: { makeLanguageModelSession(languageModel: fakeLanguageModel, instructions: questionInstructions) },
                    acceptsImages: fakeLanguageModel.capabilities.contains(.vision),
                    currentReadingPageTexts: ["本文"],
                    currentReadingPageImages: [try makeImage()],
                    questionKinds: [.written],
                    questionGuidance: nil
                )
            } throws: { error in
                (error as? QuizGenerationUnavailableError)?.reason == "このモデルは画像を受け付けない"
            }
            #expect(fakeLanguageModel.recordedPromptSegments().isEmpty)
        }

        /// ページの画像の数がページの本文の数と違う時は、本文と画像の対応がずれるため、モデルを呼ばずに数の違いを投げる。
        @Test func ページの画像の数が本文の数と違う時は問いを作らずに投げる() async throws {
            let fakeLanguageModel = FakeQuizLanguageModel(acceptsImages: true, evidenceQuote: "本文")

            await #expect {
                // 作った問いを MainActor の外へ返さないため、結果を捨てる (Swift 6 の region isolation の検査が通らない)
                _ = try await makePageImageQuestions(
                    makeLanguageModelSession: { makeLanguageModelSession(languageModel: fakeLanguageModel, instructions: questionInstructions) },
                    acceptsImages: true,
                    currentReadingPageTexts: ["一枚目の本文", "二枚目の本文"],
                    currentReadingPageImages: [try makeImage()],
                    questionKinds: [.written],
                    questionGuidance: nil
                )
            } throws: { error in
                guard let mismatchError = error as? QuizPageImageCountMismatchError else {
                    return false
                }
                return mismatchError.pageTextCount == 2 && mismatchError.pageImageCount == 1
            }
            #expect(fakeLanguageModel.recordedPromptSegments().isEmpty)
        }

        /// OpenAI を選んだ実物のクイズは、端末内のモデルではなく OpenAI のモデルで作るため、API キーを保存していない時は問いを作れずに失敗する。
        @Test func openAIを選んだ実物のクイズはAPIキーが無いと問いを作れない() async throws {
            try deleteQuizModelAPIKey(quizGenerationModel: .openAI, keychainService: testKeychainService)

            await #expect(throws: (any Error).self) {
                // 理由は上のテストと同じ
                _ = try await FoundationModelsQuizEngine(quizGenerationModel: .openAI, apiKeyKeychainService: testKeychainService).makeQuestions(
                    currentReadingPageTexts: ["本文"],
                    previousReadingPageTexts: [],
                    questionKinds: [.written],
                    questionGuidance: nil
                )
            }
        }
    #endif

    /// 保存・読み出し・削除を確かめる、アプリと別の Keychain の service (アプリが保存したキーに触れないため)。
    private let testKeychainService = "app.bannzai.doquiz.test.quizModelAPIKey"

    /// API キーを保存すると読み出せ、同じ値を何度保存しても結果は同じで、消すと読み出せなくなる。
    @Test func apiキーは保存すると読めて消すと読めない() throws {
        try deleteQuizModelAPIKey(quizGenerationModel: .gemini, keychainService: testKeychainService)
        #expect(try loadQuizModelAPIKey(quizGenerationModel: .gemini, keychainService: testKeychainService) == nil)

        try saveQuizModelAPIKey(apiKey: "first-key", quizGenerationModel: .gemini, keychainService: testKeychainService)
        try saveQuizModelAPIKey(apiKey: "second-key", quizGenerationModel: .gemini, keychainService: testKeychainService)
        #expect(try loadQuizModelAPIKey(quizGenerationModel: .gemini, keychainService: testKeychainService) == "second-key")
        #expect(try loadQuizModelAPIKey(quizGenerationModel: .openAI, keychainService: testKeychainService) == nil)

        try deleteQuizModelAPIKey(quizGenerationModel: .gemini, keychainService: testKeychainService)
        try deleteQuizModelAPIKey(quizGenerationModel: .gemini, keychainService: testKeychainService)
        #expect(try loadQuizModelAPIKey(quizGenerationModel: .gemini, keychainService: testKeychainService) == nil)
    }

    /// 1×1 の画像を作る。モデルに添える画像の中身は偽のモデルが読まないため、大きさだけを決める。
    private func makeImage() throws -> CGImage {
        try #require(
            CGContext(
                data: nil,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )?.makeImage()
        )
    }
}

#if compiler(>=6.4)
    /// 実物のモデルを呼ばずに、決まった記述の問いを返し、受け取った依頼の中身を記録する、偽のモデル。
    ///
    /// `LanguageModelSession` に渡して、問いを作る処理が選んだ入力をモデルに渡すことを確かめる。
    nonisolated struct FakeQuizLanguageModel: LanguageModel {
        /// 画像を受け付けると宣言するか。
        let acceptsImages: Bool
        /// 返す問いの根拠の引用。
        let evidenceQuote: String
        /// 受け取った依頼の中身を記録する入れ物。同じ偽のモデルのセッションどうしで共有する。
        let recorder = FakeQuizLanguageModelRecorder()

        /// 出力の形の指定と、`acceptsImages` の時は画像を受け付けると宣言する。
        var capabilities: LanguageModelCapabilities {
            LanguageModelCapabilities(acceptsImages ? [.guidedGeneration, .vision] : [.guidedGeneration])
        }

        /// 実行側を作る時の設定。実行側は respond の model から値を読み、設定を使わないため、決まった値を渡す。
        var executorConfiguration: Int {
            0
        }

        /// 受け取った依頼の中の、利用者からの依頼 (prompt) の中身。受け取った順。
        func recordedPromptSegments() -> [[Transcript.Segment]] {
            recorder.transcripts.withLock { transcripts in
                transcripts.flatMap { transcript in
                    transcript.compactMap { entry in
                        if case .prompt(let prompt) = entry {
                            prompt.segments
                        } else {
                            nil
                        }
                    }
                }
            }
        }

        /// 依頼を記録し、記述の問いの形 (`GeneratedQuestion`) の JSON を返す実行側。
        nonisolated struct Executor: LanguageModelExecutor {
            /// 実行側を作る。LanguageModelExecutor が init(configuration:) を求めるため書く。設定は使わない。
            init(configuration: Int) {}

            /// 依頼の会話の記録を model の入れ物に足し、`model.evidenceQuote` を根拠にした記述の問いを返す。
            nonisolated(nonsending) func respond(
                to request: LanguageModelExecutorGenerationRequest,
                model: FakeQuizLanguageModel,
                streamingInto channel: LanguageModelExecutorGenerationChannel
            ) async throws {
                model.recorder.transcripts.withLock { $0.append(request.transcript) }
                // tokenCount は 0: 使ったトークンの数をテストは読まないため
                await channel.send(
                    .response(
                        action: .appendText(
                            String(
                                decoding: try JSONSerialization.data(withJSONObject: [
                                    "evidenceQuote": model.evidenceQuote,
                                    "questionText": "偽のモデルの問い",
                                    "modelAnswer": "偽のモデルの答え",
                                ]),
                                as: UTF8.self
                            ),
                            tokenCount: 0
                        )
                    )
                )
            }
        }
    }

    /// 偽のモデルが受け取った依頼の会話の記録を貯める入れ物。モデルの実行側 (別のタスク) から書き、テストから読む。
    nonisolated final class FakeQuizLanguageModelRecorder: Sendable {
        /// 受け取った依頼の会話の記録。受け取った順。最初は空 (まだ 1 回も呼ばれていないため)。
        let transcripts = Mutex<[Transcript]>([])
    }
#endif
