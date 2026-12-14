import Foundation
import FoundationModels
import Testing

@testable import Doquiz

// LanguageModel プロトコルが iOS 27 の SDK にしか無いため、コンパイラの版で分ける (理由は QuizLanguageModel.swift の同じ条件のコメント)
#if compiler(>=6.4)
    /// Claude の Messages API へ送る要求の形と、返ってきた応答から文と問いを取り出す所を、API を呼ばずに偽の応答で確かめる。
    @MainActor struct ClaudeMessagesLanguageModelTests {
        /// 指示・依頼の文 `promptText`・出力の形 `schema` (nil なら形を指定しない) を持つ、Foundation Models が実行側に渡す要求を作る。
        private func makeRequest(promptText: String, schema: GenerationSchema?) -> LanguageModelExecutorGenerationRequest {
            LanguageModelExecutorGenerationRequest(
                id: UUID(),
                transcript: Transcript(entries: [
                    .instructions(Transcript.Instructions(segments: [.text(Transcript.TextSegment(content: "問いを作る指示"))], toolDefinitions: [])),
                    .prompt(Transcript.Prompt(segments: [.text(Transcript.TextSegment(content: promptText))])),
                ]),
                enabledTools: [],
                schema: schema,
                generationOptions: GenerationOptions(),
                contextOptions: ContextOptions(),
                metadata: [:]
            )
        }

        /// 要求の本文の JSON を、辞書にして返す。
        private func requestBody(schema: GenerationSchema?) throws -> [String: Any] {
            try #require(
                JSONSerialization.jsonObject(
                    with: claudeMessagesRequestBody(request: makeRequest(promptText: "本文と依頼", schema: schema), modelName: "test-model")
                ) as? [String: Any]
            )
        }

        /// jsonSchema に出てくるキーワードを、入れ子の中まで全部集めて返す。
        private func allKeys(jsonSchema: Any) -> Set<String> {
            switch jsonSchema {
            case let dictionary as [String: Any]:
                dictionary.reduce(into: Set(dictionary.keys)) { $0.formUnion(allKeys(jsonSchema: $1.value)) }
            case let array as [Any]:
                array.reduce(into: Set()) { $0.formUnion(allKeys(jsonSchema: $1)) }
            default:
                []
            }
        }

        /// 要求は Messages API の接続先へ POST し、キーは `x-api-key` のヘッダーにだけ入れ、本文には入れない。
        @Test func 要求はキーをヘッダーにだけ入れてMessagesAPIへ送る() throws {
            let urlRequest = try claudeMessagesURLRequest(request: makeRequest(promptText: "本文", schema: nil), modelName: "test-model", apiKey: "secret-test-key")

            #expect(urlRequest.url?.absoluteString == "https://api.anthropic.com/v1/messages")
            #expect(urlRequest.httpMethod == "POST")
            #expect(urlRequest.value(forHTTPHeaderField: "x-api-key") == "secret-test-key")
            #expect(urlRequest.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
            #expect(urlRequest.value(forHTTPHeaderField: "Content-Type") == "application/json")
            #expect(!String(decoding: try #require(urlRequest.httpBody), as: UTF8.self).contains("secret-test-key"))
        }

        /// 指示は `system`、依頼は user の発言にする。出力の形が無い時は `output_config` を付けず、この API の版で無くなった値も送らない。
        @Test func 指示をsystemに依頼をuserの発言にする() throws {
            let body = try requestBody(schema: nil)

            #expect(Set(body.keys) == ["model", "max_tokens", "system", "messages"])
            #expect(body["model"] as? String == "test-model")
            #expect(body["system"] as? String == "問いを作る指示")
            #expect(body["messages"] as? [[String: String]] == [["role": "user", "content": "本文と依頼"]])
            #expect(try #require(body["max_tokens"] as? Int) > 0)
        }

        /// 問いの出力の形と判定の出力の形は、Claude が受け付けないキーワード (`minItems`・`maxItems`・`x-` で始まるもの) を除いて `output_config.format` に入れ、
        /// どの object も決めたプロパティのほかを認めない。
        @Test(arguments: [
            GeneratedChoiceQuestion.generationSchema, GeneratedQuestion.generationSchema, GeneratedJudgement.generationSchema, GeneratedParaphraseAwareJudgement.generationSchema,
            GeneratedContradictionJudgement.generationSchema, GeneratedQuestionGrade.generationSchema,
        ])
        func 出力の形をClaudeが受け付ける形にして入れる(schema: GenerationSchema) throws {
            let format = try #require((try requestBody(schema: schema) as NSDictionary).value(forKeyPath: "output_config.format") as? [String: Any])
            #expect(format["type"] as? String == "json_schema")
            let jsonSchema = try #require(format["schema"] as? [String: Any])
            #expect(jsonSchema["type"] as? String == "object")
            #expect(jsonSchema["additionalProperties"] as? Bool == false)
            #expect(allKeys(jsonSchema: jsonSchema).isDisjoint(with: ["minItems", "maxItems", "x-order"]))
        }

        /// 四択の問いの誤りの選択肢の数 (3) は、数の指定から `description` の文に移って残る。
        @Test func 誤りの選択肢の数をdescriptionの文で伝える() throws {
            #expect(
                try #require(
                    (try requestBody(schema: GeneratedChoiceQuestion.generationSchema) as NSDictionary)
                        .value(forKeyPath: "output_config.format.schema.properties.wrongChoices.description") as? String
                ).contains("3 個以上。3 個以下")
            )
        }

        /// 配列の数の指定は元の `description` の後ろに移し、数の指定が無い配列は変えない。`minItems` という名前のプロパティは残す。
        @Test func 配列の数の指定だけを文に移す() throws {
            #expect(
                describingArrayCounts(
                    jsonSchema: [
                        "type": "object",
                        "properties": [
                            "minItems": ["type": "string"],
                            "counted": ["type": "array", "description": "選択肢", "minItems": 2, "maxItems": 4] as [String: Any],
                            "countedWithoutDescription": ["type": "array", "maxItems": 4] as [String: Any],
                            "free": ["type": "array", "description": "自由"],
                        ] as [String: Any],
                    ] as [String: Any]
                ) as? NSDictionary == [
                    "type": "object",
                    "properties": [
                        "minItems": ["type": "string"],
                        "counted": ["type": "array", "description": "選択肢。2 個以上。4 個以下"],
                        "countedWithoutDescription": ["type": "array", "description": "4 個以下"],
                        "free": ["type": "array", "description": "自由"],
                    ],
                ] as NSDictionary
            )
        }

        /// 応答は、考えた過程の部分を飛ばして文の部分だけを順につなぎ、その文から問いを読める。
        @Test func 偽の応答から考えた過程を除いて問いを取り出す() throws {
            let generatedQuestion = try GeneratedQuestion(
                GeneratedContent(
                    json: claudeMessagesText(
                        statusCode: 200,
                        responseBodyData: Data(
                            #"""
                            {"id":"msg_1","type":"message","role":"assistant","model":"claude-haiku-5-5","stop_reason":"end_turn",
                             "content":[{"type":"thinking","thinking":"考えた過程","signature":"s"},
                             {"type":"text","text":"{\"evidenceQuote\":\"猫は窓から逃げた\",\"questionText\":\"猫はどこから逃げたか\","},
                             {"type":"text","text":"\"modelAnswer\":\"窓\"}"}],
                             "usage":{"input_tokens":1,"output_tokens":1}}
                            """#.utf8)
                    )
                )
            )
            #expect(generatedQuestion.evidenceQuote == "猫は窓から逃げた")
            #expect(generatedQuestion.questionText == "猫はどこから逃げたか")
            #expect(generatedQuestion.modelAnswer == "窓")
        }

        /// 最後まで答えていない応答 (断った・長さの上限・理由が無い) は、途中の文があっても使わず、止まった理由を投げる。
        @Test(arguments: [("\"refusal\"", "refusal"), ("\"max_tokens\"", "max_tokens"), ("null", nil)] as [(String, String?)])
        func 最後まで答えていない応答は投げる(stopReasonJSON: String, stopReason: String?) {
            #expect(throws: ClaudeMessagesError.incompleteResponse(stopReason: stopReason)) {
                try claudeMessagesText(
                    statusCode: 200,
                    responseBodyData: Data(#"{"stop_reason":\#(stopReasonJSON),"content":[{"type":"text","text":"途中"}]}"#.utf8)
                )
            }
        }

        /// 考えた過程だけの応答と、部分の無い応答は、文が無いことを投げる。
        @Test func 文の無い応答は投げる() {
            for contentJSON in [#"[{"type":"thinking","thinking":"考えた過程"}]"#, "[]", #"[{"type":"text","text":""}]"#] {
                #expect(throws: ClaudeMessagesError.noText) {
                    try claudeMessagesText(statusCode: 200, responseBodyData: Data(#"{"stop_reason":"end_turn","content":\#(contentJSON)}"#.utf8))
                }
            }
        }

        /// 200 番台の前後の status code と HTTP でない応答では、本文を読まずに status code を投げる。200 番台の端は文を返す。
        @Test func 応答は200番台の時だけ読む() throws {
            let responseBodyData = Data(#"{"stop_reason":"end_turn","content":[{"type":"text","text":"文"}]}"#.utf8)

            #expect(try claudeMessagesText(statusCode: 200, responseBodyData: responseBodyData) == "文")
            #expect(try claudeMessagesText(statusCode: 299, responseBodyData: responseBodyData) == "文")
            for statusCode in [199, 300, 401, 529, nil] {
                #expect(throws: ClaudeMessagesError.unexpectedStatus(statusCode: statusCode)) {
                    try claudeMessagesText(statusCode: statusCode, responseBodyData: responseBodyData)
                }
            }
        }

        /// 失敗の説明は、status code か止まった理由だけを出す。
        @Test func 失敗の説明は理由だけを出す() {
            #expect(ClaudeMessagesError.missingAPIKey.errorDescription == "API キーが保存されていない")
            #expect(ClaudeMessagesError.unexpectedStatus(statusCode: 401).errorDescription == "HTTP status 401")
            #expect(ClaudeMessagesError.unexpectedStatus(statusCode: nil).errorDescription == "HTTP status unknown")
            #expect(ClaudeMessagesError.incompleteResponse(stopReason: "refusal").errorDescription == "Claude が最後まで答えなかった (refusal)")
            #expect(ClaudeMessagesError.incompleteResponse(stopReason: nil).errorDescription == "Claude が最後まで答えなかった (unknown)")
            #expect(ClaudeMessagesError.noText.errorDescription == "応答に文が無い")
        }

        /// API キーが無いか空の時は、要求を送らずに、答えの判定が失敗する。
        @Test(arguments: [nil, ""] as [String?])
        func キーが無いと答えを判定できない(apiKey: String?) async {
            await #expect {
                try await FoundationModelsQuizEngine(quizGenerationModel: .claudeHaiku, apiKey: apiKey).judgeWithModel(
                    question: Question(
                        id: UUID(),
                        createdDateTime: Date(),
                        kind: .written,
                        text: "問い",
                        choices: [],
                        modelAnswer: "答え",
                        evidenceQuote: "本文",
                        readingSession: nil
                    ),
                    answerText: "答え"
                )
            } throws: { error in
                // LanguageModelSession が実行側の error を包んで投げるかは確かめていないため、包んだ error の説明に含まれる場合も当たりとする
                (error as? ClaudeMessagesError) == .missingAPIKey || String(describing: error).contains("missingAPIKey")
            }
        }
    }
#endif
