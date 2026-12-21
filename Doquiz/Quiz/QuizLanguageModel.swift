import DoquizClaude
import Foundation
import FoundationModels

/// `quizGenerationModel` のモデルが今使えるかと、画像を受け付けると宣言しているかを返す。
///
/// `isOnDeviceModelAvailable` は端末内のモデルが使えるか (呼び出し側が、開発者メニューの「端末内のモデルが使えるか」の偽の値を含めて決める)。
/// `apiKey` は、OpenAI・Gemini を選んだ時に使う、保存してある API キー (保存していない時は nil)。
/// OpenAI・Gemini は、キーを保存している時だけ使えることにする。Claude は API キーを持たず、App Attest で呼べる時だけ使えることにする (`claudeUnavailableReason`)。
func quizGenerationModelState(
    quizGenerationModel: QuizGenerationModel,
    isOnDeviceModelAvailable: Bool,
    apiKey: String?
) -> (isModelAvailable: Bool, acceptsImages: Bool) {
    #if compiler(>=6.4)
        let languageModel = quizLanguageModel(quizGenerationModel: quizGenerationModel, apiKey: apiKey)
        // 使えるか (isAvailable) は LanguageModel プロトコルの要件に無く、型ごとに持つため、モデルの種類で分けて聞く
        switch quizGenerationModel {
        case .onDevice:
            return (isModelAvailable: isOnDeviceModelAvailable, acceptsImages: languageModel.capabilities.contains(.vision))
        case .privateCloudCompute:
            return (
                // PCC の型でない値は返らないが、返った時は使えないことにする (使えるか分からないモデルで生成を試さないため)
                isModelAvailable: isPrivateCloudComputeAvailable(
                    hasEntitlement: hasEntitlement(entitlementName: privateCloudComputeEntitlementName),
                    isLanguageModelAvailable: (languageModel as? PrivateCloudComputeLanguageModel)?.isAvailable ?? false
                ),
                acceptsImages: languageModel.capabilities.contains(.vision)
            )
        case .openAI, .gemini:
            // キーが無い時 (nil) は空のキーと同じく使えないとする (要求のヘッダーに入れるキーが無いため)
            return (isModelAvailable: !(apiKey?.isEmpty ?? true), acceptsImages: languageModel.capabilities.contains(.vision))
        case .claudeHaiku, .claudeOpus:
            return (isModelAvailable: currentClaudeUnavailableReason() == nil, acceptsImages: languageModel.capabilities.contains(.vision))
        }
    #else
        // この SDK (iOS 26) には LanguageModel プロトコルと画像の入力が無いため、端末内のモデルに文字列を渡すほかは使えないと答える
        switch quizGenerationModel {
        case .onDevice:
            return (isModelAvailable: isOnDeviceModelAvailable, acceptsImages: false)
        case .privateCloudCompute, .openAI, .gemini, .claudeHaiku, .claudeOpus:
            return (isModelAvailable: false, acceptsImages: false)
        }
    #endif
}

/// このビルドとこの端末で、配るビルドが問いを作るモデルと作り直すモデル (`releasedQuizGenerationModels`) を返す。
func currentReleasedQuizGenerationModels() -> (model: QuizGenerationModel, fallbackModels: [QuizGenerationModel]) {
    #if compiler(>=6.4)
        releasedQuizGenerationModels(
            isClaudeAvailable: currentClaudeUnavailableReason() == nil,
            hasEntitlement: hasEntitlement(entitlementName: privateCloudComputeEntitlementName),
            isPrivateCloudComputeLanguageModelAvailable: PrivateCloudComputeLanguageModel().isAvailable,
            isOnDeviceModelAvailable: SystemLanguageModel.default.availability == .available
        )
    #else
        // この SDK (iOS 26) には LanguageModel プロトコルが無く Claude と PCC を使えないため、端末内のモデルだけを使う
        (model: .onDevice, fallbackModels: [])
    #endif
}

// Foundation Models の LanguageModel プロトコル・PrivateCloudComputeLanguageModel・画像を渡す Attachment は iOS 27 の SDK (Xcode 27。Swift 6.4 以降) にしか無い。
// CodeQL の Swift の解析 (.github/workflows/codeql.yml) は macos-26 の runner の Xcode 26 でアプリをビルドするため、コンパイラの版で分ける
// (bannzai/poppo の Xcode 26.6 のビルドの実測: 「cannot find type 'LanguageModel' in scope」 https://github.com/bannzai/poppo/actions/runs/44748277599 )。
// 配るビルドとテストは Xcode 27 で作る (.github/workflows/ci.yml・ios-deploy.yml の runner は xcode-27) ため、#else の側は配らない。
#if compiler(>=6.4)
    /// OpenAI の API の接続先
    private let openAIBaseURL = URL(string: "https://api.openai.com/v1")!

    /// 問いを作る OpenAI のモデルの名前。OpenAI の値段の表で、廃止の予定が無いモデルのうち最も安いもの
    /// (bannzai/poppo の返信案と同じ値。入力 $0.10・出力 $0.50。100 万トークンあたり。https://developers.openai.com/api/docs/pricing を 2026-11-21 に poppo のセッションが読んだ値)。
    /// 開発者が比べる時に、モデルの違いより作り方の違いを見るため、最初は安いモデルにしている
    private let openAIModelName = "gpt-6-luna"

    /// Gemini API の、OpenAI 互換の接続先 ( https://ai.google.dev/gemini-api/docs/openai )
    private let geminiBaseURL = URL(string: "https://generativelanguage.googleapis.com/v1beta/openai")!

    /// 問いを作る Gemini のモデルの名前。Gemini の値段の表で最も安い現行のモデル
    /// (bannzai/poppo の返信案と同じ値。入力 $0.30・出力 $2.50。100 万トークンあたり。https://ai.google.dev/gemini-api/docs/pricing を 2026-11-20 に poppo のセッションが読んだ値)
    private let geminiModelName = "gemini-3.5-flash-lite"

    /// `quizGenerationModel` が指す Foundation Models のモデルを返す。モデルの種類と Foundation Models の型の対応は、この関数だけに置く。
    ///
    /// `apiKey` は、API キーが要るモデル (OpenAI・Gemini) に使う、保存してある API キー (保存していない時は nil。要求を送る時に失敗する)。
    /// Claude は API キーを使わず、App Attest で呼ぶ (bannzai/poppo の `Poppo/ChatReading/ReplyGeneration.swift` と同じ形)。
    /// client ID が無い間は空の client ID で作る (`quizGenerationModelState` が使えないと答え、要求を送らないため)。
    func quizLanguageModel(quizGenerationModel: QuizGenerationModel, apiKey: String?) -> any LanguageModel {
        switch quizGenerationModel {
        case .onDevice:
            SystemLanguageModel.default
        case .privateCloudCompute:
            PrivateCloudComputeLanguageModel()
        case .openAI:
            ChatCompletionsLanguageModel(
                baseURL: openAIBaseURL,
                modelName: openAIModelName,
                apiKey: apiKey
            )
        case .gemini:
            ChatCompletionsLanguageModel(
                baseURL: geminiBaseURL,
                modelName: geminiModelName,
                apiKey: apiKey
            )
        case .claudeHaiku:
            // Claude の値段の表で最も安い現行のモデル (入力 $0.10・出力 $0.50。100 万トークンあたり、依頼が 10 万トークンまでの値段。
            // https://platform.claude.com/docs/en/about-claude/pricing を 2026-12-14 に読んだ値)。配るビルドで使う (owner の 2026-12-20 の決定)
            ClaudeLanguageModel(name: .haiku5_5, auth: .appAttest(clientID: claudeAppAttestClientID ?? ""))
        case .claudeOpus:
            // Claude の Opus の現行のモデル (入力 $4・出力 $20。出典は上の Haiku と同じ)。値段の高いモデルで質がどれだけ上がるかを比べるため
            ClaudeLanguageModel(name: .opus5_5, auth: .appAttest(clientID: claudeAppAttestClientID ?? ""))
        }
    }

    /// `languageModel` で動き、`instructions` の指示を持つ、新しいセッションを返す。
    ///
    /// 存在型の `any LanguageModel` を、`LanguageModelSession` の init が求める具体的なモデルの型に開くために、引数を `some LanguageModel` で受ける。
    func makeLanguageModelSession(languageModel: some LanguageModel, instructions: String) -> LanguageModelSession {
        LanguageModelSession(model: languageModel, instructions: instructions)
    }

    /// Chat Completions の形の API (`{接続先}/chat/completions`) で動くモデル。OpenAI と、Gemini の OpenAI 互換の接続先で共有する。
    ///
    /// bannzai/poppo の `Poppo/ChatReading/ChatCompletionsLanguageModel.swift` と同じ形。提供元ごとの違いは、接続先・モデルの名前・API キーの 3 つだけ。
    /// API キーはメモリの中にだけ持つ (保存先から読んで渡す)。
    nonisolated struct ChatCompletionsLanguageModel: LanguageModel, Hashable {
        /// 接続先。この後ろに `chat/completions` を付けた URL へ要求を送る
        let baseURL: URL
        /// 提供元でのモデルの名前 (要求の `model` に入れる値)
        let modelName: String
        /// 要求の Authorization に入れる API キー。保存していない時は nil
        let apiKey: String?

        /// このモデルでできること。出力の形の指定 (@Generable の型での生成) だけで、画像は受け付けない (画像を送る形を実装していないため)
        var capabilities: LanguageModelCapabilities {
            LanguageModelCapabilities([.guidedGeneration])
        }

        /// 実行側 (Executor) を作る時に渡す設定。接続先・モデルの名前・API キーが同じなら同じ実行側を使えるため、自分自身を渡す
        var executorConfiguration: ChatCompletionsLanguageModel {
            self
        }

        /// ChatCompletionsLanguageModel への要求を、Chat Completions の API へ送って応答を返す実行側
        nonisolated struct Executor: LanguageModelExecutor {
            /// 実行側を作る。自動で作られる init は引数が無く、LanguageModelExecutor が求める init(configuration:) にならないため書く。
            /// 要求に使う値は respond の model から読むため、configuration は持たない
            init(configuration: ChatCompletionsLanguageModel) {}

            /// request の会話と出力の形を model の接続先へ送り、返った文を channel へ流す。
            ///
            /// request.transcript の指示と依頼の文 (読んだ本文を含む) が、model の接続先 (端末の外) へ送られる。
            /// API キーを保存していない時・提供元が 200 番台以外を返した時・応答に文が無い時は ChatCompletionsError を投げる
            nonisolated(nonsending) func respond(
                to request: LanguageModelExecutorGenerationRequest,
                model: ChatCompletionsLanguageModel,
                streamingInto channel: LanguageModelExecutorGenerationChannel
            ) async throws {
                guard let apiKey = model.apiKey, !apiKey.isEmpty else {
                    throw ChatCompletionsError.missingAPIKey
                }
                var urlRequest = URLRequest(url: model.baseURL.appending(path: "chat/completions"))
                urlRequest.httpMethod = "POST"
                urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
                urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
                urlRequest.httpBody = try chatCompletionsRequestBody(request: request, modelName: model.modelName)
                let (responseBodyData, urlResponse) = try await URLSession.shared.data(for: urlRequest)
                // tokenCount は 0: 文の断片ごとのトークンの数は応答に無く、使ったトークンの数は下の updateUsage で渡すため
                await channel.send(
                    .response(
                        action: .appendText(
                            try chatCompletionsContent(statusCode: (urlResponse as? HTTPURLResponse)?.statusCode, responseBodyData: responseBodyData),
                            tokenCount: 0
                        )
                    )
                )
                if let usage = chatCompletionsUsage(responseBodyData: responseBodyData) {
                    await channel.send(
                        .response(
                            action: .updateUsage(
                                // 0: キャッシュ分と考える過程の内訳は読まない (費用は入力と出力の合計の数だけで求め、内訳は出力の合計に含まれるため)
                                input: .init(totalTokenCount: usage.inputTokenCount, cachedTokenCount: 0),
                                output: .init(totalTokenCount: usage.outputTokenCount, reasoningTokenCount: 0)
                            )
                        )
                    )
                }
            }
        }
    }

    /// Chat Completions の API で問いを作れなかった理由。どの値も、API キーと読んだ本文を持たない
    nonisolated enum ChatCompletionsError: Error, Equatable, LocalizedError {
        /// API キーを保存していない
        case missingAPIKey
        /// 提供元が 200 番台以外を返した。statusCode は HTTP の status code (HTTP の応答でなかった時は nil)
        case unexpectedStatus(statusCode: Int?)
        /// 応答に文が無い
        case noContent

        /// クイズの画面に出す、失敗の説明 (API キーと応答の本文を持たない)
        var errorDescription: String? {
            switch self {
            case .missingAPIKey:
                "API キーが保存されていない"
            case .unexpectedStatus(let statusCode):
                // 応答の本文は足さない: OpenAI は API キーが違う時の本文に、送ったキーの一部を入れるため (bannzai/poppo の同じ型のコメント)。
                // HTTP の応答でなかった時は status code が無いため、数の代わりに unknown と出す (開発者が HTTP の失敗と見分けられるようにするため)
                "HTTP status \(statusCode.map { String($0) } ?? "unknown")"
            case .noContent:
                "応答に文が無い"
            }
        }
    }

    /// Chat Completions の API の応答 (HTTP の status code `statusCode` と本文 `responseBodyData`) から、モデルが書いた文を返す。
    ///
    /// `statusCode` は HTTP の応答でなかった時は nil。200 番台以外か nil の時は `ChatCompletionsError.unexpectedStatus`、
    /// 応答の候補が無いか文が null の時は `ChatCompletionsError.noContent`、本文が応答の形の JSON でない時は JSON の読み取りの error を投げる。
    nonisolated func chatCompletionsContent(statusCode: Int?, responseBodyData: Data) throws -> String {
        guard let statusCode, (200..<300).contains(statusCode) else {
            throw ChatCompletionsError.unexpectedStatus(statusCode: statusCode)
        }
        guard let content = try JSONDecoder().decode(ChatCompletionsResponse.self, from: responseBodyData).choices.first?.message.content else {
            throw ChatCompletionsError.noContent
        }
        return content
    }

    /// Chat Completions の API の応答の本文 `responseBodyData` から、使ったトークンの数を返す。応答にトークンの数が無いか、本文を読めない時は nil。
    ///
    /// 出力のトークンの数は、全部の数 (`total_tokens`) から入力の数 (`prompt_tokens`) を引いた数にする。考える過程のトークン (OpenAI の reasoning・Gemini の thinking) も
    /// 出力の値段で課金されるが、Gemini の OpenAI 互換の接続先が考える過程のトークンを `completion_tokens` に含めるかを確かめていないため、全部の数から求める。
    /// 全部の数が無い時は `completion_tokens` にする。品質チェックが問い 1 問の費用を求めるのに使う (`LanguageModelSession.usage`)。
    nonisolated func chatCompletionsUsage(responseBodyData: Data) -> (inputTokenCount: Int, outputTokenCount: Int)? {
        guard let usage = (try? JSONDecoder().decode(ChatCompletionsResponse.self, from: responseBodyData))?.usage else {
            return nil
        }
        return (inputTokenCount: usage.promptTokens, outputTokenCount: usage.totalTokens.map { $0 - usage.promptTokens } ?? usage.completionTokens)
    }

    /// Chat Completions の API の応答のうち、このアプリが読む部分
    private nonisolated struct ChatCompletionsResponse: Decodable {
        /// モデルが作った応答の候補。先頭の 1 つだけを使う
        let choices: [Choice]
        /// 使ったトークンの数。提供元が返さない時は nil
        let usage: Usage?

        /// 使ったトークンの数
        nonisolated struct Usage: Decodable {
            /// 入力のトークンの数
            let promptTokens: Int
            /// 出力のトークンの数
            let completionTokens: Int
            /// 入力と出力を合わせたトークンの数。提供元が返さない時は nil
            let totalTokens: Int?

            /// API の JSON のキー
            enum CodingKeys: String, CodingKey {
                case promptTokens = "prompt_tokens"
                case completionTokens = "completion_tokens"
                case totalTokens = "total_tokens"
            }
        }

        /// 応答の候補 1 つ
        nonisolated struct Choice: Decodable {
            /// モデルが書いた発言
            let message: Message
        }

        /// モデルが書いた発言
        nonisolated struct Message: Decodable {
            /// 発言の文。出力の形を指定した要求では、その形の JSON。モデルが答えなかった時は nil
            let content: String?
        }
    }

    /// request (Foundation Models が実行側に渡す要求) を、Chat Completions の API へ送る本文の JSON にして返す。
    ///
    /// modelName は提供元でのモデルの名前。会話は `messages` に、出力の形 (request.schema) がある時は `response_format` の JSON schema に入れる
    nonisolated func chatCompletionsRequestBody(request: LanguageModelExecutorGenerationRequest, modelName: String) throws -> Data {
        var body: [String: Any] = [
            "model": modelName,
            "messages": chatCompletionsMessages(transcript: request.transcript),
        ]
        if let schema = request.schema {
            body["response_format"] =
                [
                    "type": "json_schema",
                    "json_schema": [
                        "name": schema.name,
                        // strict: 出力を schema どおりに限らせる (Foundation Models が応答の文を @Generable の型として読むため。
                        // https://platform.openai.com/docs/guides/structured-outputs の strict の説明)
                        "strict": true,
                        "schema": removingVendorExtensionKeys(jsonSchema: try JSONSerialization.jsonObject(with: JSONEncoder().encode(schema))),
                    ] as [String: Any],
                ] as [String: Any]
        }
        return try JSONSerialization.data(withJSONObject: body)
    }

    /// transcript (Foundation Models の会話の記録) を、Chat Completions の API の `messages` の並びにして返す。
    ///
    /// 指示は system、依頼の文は user、モデルの応答は assistant の発言にする。文でない部分 (画像など) は入れない
    /// (ChatCompletionsLanguageModel は画像を受け付けないと宣言しているため)
    nonisolated func chatCompletionsMessages(transcript: Transcript) -> [[String: String]] {
        transcript.compactMap { entry in
            switch entry {
            case .instructions(let instructions):
                ["role": "system", "content": joinedText(segments: instructions.segments)]
            case .prompt(let prompt):
                ["role": "user", "content": joinedText(segments: prompt.segments)]
            case .response(let response):
                ["role": "assistant", "content": joinedText(segments: response.segments)]
            default:
                nil
            }
        }
    }

    /// segments (会話の記録の 1 つの発言の中身) のうち、文の部分を順につないで返す
    nonisolated func joinedText(segments: [Transcript.Segment]) -> String {
        segments.compactMap { segment in
            if case .text(let textSegment) = segment {
                textSegment.content
            } else {
                nil
            }
        }.joined()
    }

    /// jsonSchema (JSONSerialization の値で表した JSON schema) から、名前が `x-` で始まるキーワードを取り除いて返す。
    ///
    /// Foundation Models の GenerationSchema は JSON にすると、JSON schema に無い `x-order` (プロパティの順) を含む
    /// (bannzai/poppo の macOS 27 での実測。https://github.com/bannzai/poppo/issues/39 の PR の本文)。
    /// 提供元には JSON schema のキーワードだけを送る。プロパティの名前 (`properties`・`$defs` の直下のキー) は `x-` で始まっても残す
    nonisolated func removingVendorExtensionKeys(jsonSchema: Any) -> Any {
        switch jsonSchema {
        case let dictionary as [String: Any]:
            return dictionary.filter { !$0.key.hasPrefix("x-") }.reduce(into: [String: Any]()) { result, keyword in
                if ["properties", "$defs"].contains(keyword.key), let namedSchemas = keyword.value as? [String: Any] {
                    result[keyword.key] = namedSchemas.mapValues { removingVendorExtensionKeys(jsonSchema: $0) }
                } else {
                    result[keyword.key] = removingVendorExtensionKeys(jsonSchema: keyword.value)
                }
            }
        case let array as [Any]:
            return array.map { removingVendorExtensionKeys(jsonSchema: $0) }
        default:
            return jsonSchema
        }
    }
#endif
