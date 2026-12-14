import Foundation
import FoundationModels

// LanguageModel プロトコルが iOS 27 の SDK にしか無いため、コンパイラの版で分ける (理由は QuizLanguageModel.swift の同じ条件のコメント)
#if compiler(>=6.4)
    /// Claude の Messages API の接続先 ( https://platform.claude.com/docs/en/api/messages )
    private nonisolated let claudeMessagesURL = URL(string: "https://api.anthropic.com/v1/messages")!

    /// 要求の `anthropic-version` に入れる、API の版。2026-12-14 に読んだ時点の最新の版 ( https://platform.claude.com/docs/en/api/versioning )
    private nonisolated let claudeAPIVersion = "2026-10-21"

    /// 応答の長さの上限 (トークンの数)。考える過程 (thinking) の分もこの上限に入るため、問い 1 問の長さより大きく取る。
    /// 16000 は、Anthropic が Claude Code に入れている API の手引き (claude-api skill の「max_tokens defaults」) が、応答をまとめて受け取る要求に勧める値
    private nonisolated let claudeMaxTokens = 16000

    /// 応答を待つ上限 (秒)。応答はまとめて返り、考えている間は何も届かないため、URLSession の既定の 60 秒より長くする。
    /// 600 は Anthropic の公式の SDK の既定 (10 分) と同じ値
    private nonisolated let claudeRequestTimeoutSeconds: TimeInterval = 600

    /// Claude の Messages API で動くモデル。
    ///
    /// Anthropic の OpenAI 互換の接続先を使わず Messages API を直接呼ぶのは、出力の形の指定 (`output_config.format`) を使うため。
    /// API キーはメモリの中にだけ持つ (保存先から読んで渡す)。
    nonisolated struct ClaudeMessagesLanguageModel: LanguageModel, Hashable {
        /// Claude のモデルの名前 (要求の `model` に入れる値)
        let modelName: String
        /// 要求の `x-api-key` に入れる API キー。保存していない時は nil
        let apiKey: String?

        /// このモデルでできること。出力の形の指定 (@Generable の型での生成) だけで、画像は受け付けない (画像を送る形を実装していないため)
        var capabilities: LanguageModelCapabilities {
            LanguageModelCapabilities([.guidedGeneration])
        }

        /// 実行側 (Executor) を作る時に渡す設定。モデルの名前と API キーが同じなら同じ実行側を使えるため、自分自身を渡す
        var executorConfiguration: ClaudeMessagesLanguageModel {
            self
        }

        /// ClaudeMessagesLanguageModel への要求を、Messages API へ送って応答を返す実行側
        nonisolated struct Executor: LanguageModelExecutor {
            /// 実行側を作る。自動で作られる init は引数が無く、LanguageModelExecutor が求める init(configuration:) にならないため書く。
            /// 要求に使う値は respond の model から読むため、configuration は持たない
            init(configuration: ClaudeMessagesLanguageModel) {}

            /// request の会話と出力の形を Messages API へ送り、返った文を channel へ流す。
            ///
            /// request.transcript の指示と依頼の文 (読んだ本文を含む) が、Anthropic のサーバー (端末の外) へ送られる。
            /// API キーを保存していない時と、`claudeMessagesText` が文を返せない時は ClaudeMessagesError を投げる
            nonisolated(nonsending) func respond(
                to request: LanguageModelExecutorGenerationRequest,
                model: ClaudeMessagesLanguageModel,
                streamingInto channel: LanguageModelExecutorGenerationChannel
            ) async throws {
                guard let apiKey = model.apiKey, !apiKey.isEmpty else {
                    throw ClaudeMessagesError.missingAPIKey
                }
                let (responseBodyData, urlResponse) = try await URLSession.shared.data(
                    for: claudeMessagesURLRequest(request: request, modelName: model.modelName, apiKey: apiKey)
                )
                // tokenCount は 0: 使ったトークンの数をこのアプリは読まないため (LanguageModelSession の usage を使っていない)
                await channel.send(
                    .response(
                        action: .appendText(
                            try claudeMessagesText(statusCode: (urlResponse as? HTTPURLResponse)?.statusCode, responseBodyData: responseBodyData),
                            tokenCount: 0
                        )
                    )
                )
            }
        }
    }

    /// Claude の Messages API で問いを作れなかった理由。どの値も、API キーと読んだ本文を持たない
    nonisolated enum ClaudeMessagesError: Error, Equatable, LocalizedError {
        /// API キーを保存していない
        case missingAPIKey
        /// 200 番台以外が返った。statusCode は HTTP の status code (HTTP の応答でなかった時は nil)
        case unexpectedStatus(statusCode: Int?)
        /// 最後まで答えずに止まった。stopReason は API が返した止まった理由 (例: 答えるのを断った `refusal`・長さの上限に達した `max_tokens`。無い時は nil)
        case incompleteResponse(stopReason: String?)
        /// 応答に文が無い
        case noText

        /// クイズの画面に出す、失敗の説明 (API キーと応答の本文を持たない)
        var errorDescription: String? {
            switch self {
            case .missingAPIKey:
                "API キーが保存されていない"
            case .unexpectedStatus(let statusCode):
                // 数の代わりの unknown は、開発者が HTTP の失敗と見分けられるようにするため
                "HTTP status \(statusCode.map { String($0) } ?? "unknown")"
            case .incompleteResponse(let stopReason):
                // 理由が無い応答を、理由のある応答と見分けられるように unknown と出す
                "Claude が最後まで答えなかった (\(stopReason ?? "unknown"))"
            case .noText:
                "応答に文が無い"
            }
        }
    }

    /// request (Foundation Models が実行側に渡す要求) を Messages API へ送る、HTTP の要求にして返す。`apiKey` はヘッダーにだけ入れる。
    nonisolated func claudeMessagesURLRequest(
        request: LanguageModelExecutorGenerationRequest,
        modelName: String,
        apiKey: String
    ) throws -> URLRequest {
        var urlRequest = URLRequest(url: claudeMessagesURL, timeoutInterval: claudeRequestTimeoutSeconds)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        urlRequest.setValue(claudeAPIVersion, forHTTPHeaderField: "anthropic-version")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try claudeMessagesRequestBody(request: request, modelName: modelName)
        return urlRequest
    }

    /// request を、Messages API へ送る本文の JSON にして返す。
    ///
    /// 指示は `system` に、依頼と応答は `messages` に、出力の形 (request.schema) がある時は `output_config.format` に入れる
    /// ( https://platform.claude.com/docs/en/build-with-claude/structured-outputs )。
    /// `temperature` などの値は送らない (API の版 2026-10-21 で無くなり、送ると 400 になる)。`thinking` も送らず、モデルの既定のままにする (Opus 5.5 は止められない)
    nonisolated func claudeMessagesRequestBody(request: LanguageModelExecutorGenerationRequest, modelName: String) throws -> Data {
        let messages = chatCompletionsMessages(transcript: request.transcript)
        var body: [String: Any] = [
            "model": modelName,
            "max_tokens": claudeMaxTokens,
            "messages": messages.filter { $0["role"] != "system" },
        ]
        let instructionTexts = messages.filter { $0["role"] == "system" }.compactMap { $0["content"] }
        if !instructionTexts.isEmpty {
            body["system"] = instructionTexts.joined(separator: "\n")
        }
        if let schema = request.schema {
            body["output_config"] = [
                "format": [
                    "type": "json_schema",
                    "schema": describingArrayCounts(
                        jsonSchema: removingVendorExtensionKeys(jsonSchema: try JSONSerialization.jsonObject(with: JSONEncoder().encode(schema)))
                    ),
                ] as [String: Any]
            ]
        }
        return try JSONSerialization.data(withJSONObject: body)
    }

    /// jsonSchema (JSONSerialization の値で表した JSON schema) の配列の要素の数の指定 (`minItems`・`maxItems`) を、同じ配列の `description` の文に移して返す。
    ///
    /// Claude の出力の形の指定は、`minItems` の 0 と 1 のほかの数の指定を受け付けず 400 を返す (structured outputs の文書の JSON Schema limitations)。
    /// 数はモデルに守らせられないため、文で伝え、合わない数の問いは問いの検査で捨てる。プロパティの名前 (`properties`・`$defs` の直下のキー) が `minItems` でも変えない
    nonisolated func describingArrayCounts(jsonSchema: Any) -> Any {
        switch jsonSchema {
        case var dictionary as [String: Any]:
            let countTexts = [
                (dictionary.removeValue(forKey: "minItems") as? Int).map { "\($0) 個以上" },
                (dictionary.removeValue(forKey: "maxItems") as? Int).map { "\($0) 個以下" },
            ].compactMap { $0 }
            if !countTexts.isEmpty {
                dictionary["description"] = ([dictionary["description"] as? String].compactMap { $0 } + countTexts).joined(separator: "。")
            }
            return dictionary.reduce(into: [String: Any]()) { result, keyword in
                if ["properties", "$defs"].contains(keyword.key), let namedSchemas = keyword.value as? [String: Any] {
                    result[keyword.key] = namedSchemas.mapValues { describingArrayCounts(jsonSchema: $0) }
                } else {
                    result[keyword.key] = describingArrayCounts(jsonSchema: keyword.value)
                }
            }
        case let array as [Any]:
            return array.map { describingArrayCounts(jsonSchema: $0) }
        default:
            return jsonSchema
        }
    }

    /// Messages API の応答 (HTTP の status code `statusCode` と本文 `responseBodyData`) から、モデルが書いた文を返す。
    ///
    /// 考えた過程 (`thinking` の部分) は含めず、文の部分だけを順につなぐ。`statusCode` は HTTP の応答でなかった時は nil。
    /// 200 番台以外か nil の時は `unexpectedStatus`、最後まで答えていない時 (`stop_reason` が `end_turn` でない) は `incompleteResponse`、
    /// 文の部分が無い時は `noText`、本文が応答の形の JSON でない時は JSON の読み取りの error を投げる。
    nonisolated func claudeMessagesText(statusCode: Int?, responseBodyData: Data) throws -> String {
        guard let statusCode, (200..<300).contains(statusCode) else {
            throw ClaudeMessagesError.unexpectedStatus(statusCode: statusCode)
        }
        let response = try JSONDecoder().decode(ClaudeMessagesResponse.self, from: responseBodyData)
        guard response.stopReason == "end_turn" else {
            throw ClaudeMessagesError.incompleteResponse(stopReason: response.stopReason)
        }
        let text = response.content.filter { $0.type == "text" }.compactMap(\.text).joined()
        guard !text.isEmpty else {
            throw ClaudeMessagesError.noText
        }
        return text
    }

    /// Messages API の応答のうち、このアプリが読む部分
    private nonisolated struct ClaudeMessagesResponse: Decodable {
        /// 応答の部分の並び。考えた過程と文が別の部分で返る
        let content: [ContentBlock]
        /// 応答が止まった理由。最後まで答えた時は `end_turn`
        let stopReason: String?

        /// 応答の JSON のキー
        nonisolated enum CodingKeys: String, CodingKey {
            /// 応答の部分の並び
            case content
            /// 応答が止まった理由
            case stopReason = "stop_reason"
        }

        /// 応答の部分 1 つ
        nonisolated struct ContentBlock: Decodable {
            /// 部分の種類 (例: `thinking`・`text`)
            let type: String
            /// 文。`text` の部分だけが持つ
            let text: String?
        }
    }
#endif
