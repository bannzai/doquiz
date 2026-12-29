import CoreGraphics
import DoquizClaude
import Foundation
import FoundationModels
import Synchronization
import Testing

@testable import Doquiz

/// 問いの作り方 (入力とモデル) の選び方・選べない理由・画像の入力の問いの割り当てと、選んだ組み合わせが問いを作る処理に渡ることを、実物のモデルを呼ばずに確かめる。
@MainActor struct QuizGenerationTests {
    /// 配るビルド (開発者メニューが無いビルド) では、開発者メニューのあるビルドで画像の入力と OpenAI を保存した端末でも、
    /// 本文の文字列と、配るビルドのモデル (`releasedQuizGenerationModels` が返す値) で作る。
    @Test func 配るビルドは保存した値を見ずに本文の文字列と配るビルドのモデルで作る() {
        for releasedQuizGenerationModel in [QuizGenerationModel.claudeHaiku, .privateCloudCompute, .onDevice] {
            let selection = quizGenerationSelection(
                storedInput: .pageImage,
                storedModel: .openAI,
                hasDeveloperMenu: false,
                releasedQuizGenerationModels: (model: releasedQuizGenerationModel, fallbackModels: []),
                hasAgreedToScreenCapture: true
            )

            #expect(selection.input == .pageText)
            #expect(selection.model == releasedQuizGenerationModel)
        }
    }

    /// 作り直すモデル (既定値を持たない) だけを渡して作った `FoundationModelsQuizEngine` の既定は、本文の文字列と端末内のモデルで、ページの画像を持たない。
    @Test func 作り直すモデルだけを渡して作った実物のクイズは本文の文字列と端末内のモデルを使う() {
        let quizEngine = FoundationModelsQuizEngine(fallbackQuizGenerationModels: [])

        #expect(quizEngine.quizGenerationInput == .pageText)
        #expect(quizEngine.quizGenerationModel == .onDevice)
        #expect(quizEngine.currentReadingPageImages.isEmpty)
    }

    /// 開発者メニューのあるビルドでは、保存した値で作り、保存していない値は本文の文字列と端末内のモデルにする。配るビルドのモデルが Claude でも使わない。
    @Test func 開発者メニューのあるビルドは保存した値で作り保存していない値は既定にする() {
        let storedSelection = quizGenerationSelection(
            storedInput: .pageImage,
            storedModel: .privateCloudCompute,
            hasDeveloperMenu: true,
            releasedQuizGenerationModels: (model: .onDevice, fallbackModels: []),
            hasAgreedToScreenCapture: true
        )
        let partlyStoredSelection = quizGenerationSelection(
            storedInput: nil,
            storedModel: .gemini,
            hasDeveloperMenu: true,
            releasedQuizGenerationModels: (model: .claudeHaiku, fallbackModels: [.onDevice]),
            hasAgreedToScreenCapture: true
        )
        let notStoredSelection = quizGenerationSelection(
            storedInput: nil,
            storedModel: nil,
            hasDeveloperMenu: true,
            releasedQuizGenerationModels: (model: .claudeHaiku, fallbackModels: [.onDevice]),
            hasAgreedToScreenCapture: true
        )
        #expect(notStoredSelection.input == .pageText)
        #expect(notStoredSelection.model == .onDevice)

        #expect(storedSelection.input == .pageImage)
        #expect(storedSelection.model == .privateCloudCompute)
        #expect(partlyStoredSelection.input == .pageText)
        #expect(partlyStoredSelection.model == .gemini)
    }

    /// テストは開発用のビルド (DEBUG) で動くため、実物のクイズは問いを作った組み合わせの文を返す。
    @Test func 開発用のビルドの実物のクイズは組み合わせの文を返す() {
        #expect(FoundationModelsQuizEngine(fallbackQuizGenerationModels: []).quizGenerationLabelText == "本文の文字列 × 端末内のモデル")
        #expect(
            FoundationModelsQuizEngine(quizGenerationInput: .pageImage, quizGenerationModel: .privateCloudCompute, fallbackQuizGenerationModels: [])
                .quizGenerationLabelText
                == "ページの画像 × PCC"
        )
    }

    /// モデルが使えない時は、モデルの種類ごとの理由を返す (画像を受け付けるかより先に見る)。
    @Test func モデルが使えない時はモデルの種類ごとの理由を返す() {
        // Claude の理由は今のビルド (CI のビルドは Claude の client ID を持たない) で決まるため、無い間だけを確かめる。
        // ある時の理由は、引数で条件を渡す claudeUnavailableReason のテストが確かめる
        guard claudeAppAttestClientID == nil else { return }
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
        #expect(
            quizGenerationUnavailableReason(quizGenerationInput: .pageText, quizGenerationModel: .claudeHaiku, isModelAvailable: false, acceptsImages: false)
                == "Claude を呼ぶ client ID (App Attest) がまだ無い"
        )
        #expect(
            quizGenerationUnavailableReason(quizGenerationInput: .pageText, quizGenerationModel: .claudeOpus, isModelAvailable: false, acceptsImages: false)
                == "Claude を呼ぶ client ID (App Attest) がまだ無い"
        )
    }

    /// Info.plist の値から client ID を読む時は、空でない文字列だけを client ID とし、無い時・空の時・文字列でない時は nil を返す。
    @Test func clientIDはInfoPlistの空でない文字列だけを読む() {
        #expect(claudeAppAttestClientIDFromInfoDictionary(infoDictionaryValue: "clid_test") == "clid_test")
        #expect(claudeAppAttestClientIDFromInfoDictionary(infoDictionaryValue: "") == nil)
        #expect(claudeAppAttestClientIDFromInfoDictionary(infoDictionaryValue: nil) == nil)
        #expect(claudeAppAttestClientIDFromInfoDictionary(infoDictionaryValue: 123) == nil)
    }

    /// アプリの Info.plist の client ID の値は、ビルド設定で置き換わっている (置き換える前の `$(...)` のままではない。値そのものはテストの出力に出さない)。
    @Test func アプリのInfoPlistのclientIDはビルド設定で置き換わっている() {
        let clientIDInfoDictionaryValue = Bundle.main.object(forInfoDictionaryKey: claudeAppAttestClientIDInfoDictionaryKey) as? String
        #expect(clientIDInfoDictionaryValue != nil)
        #expect(clientIDInfoDictionaryValue?.contains("$") == false)
    }

    /// Info.plist の client ID の鍵は、ビルド設定 `CLAUDE_APP_ATTEST_CLIENT_ID` を参照し、`Doquiz.xcconfig` がその設定を空で宣言してから `Secrets.xcconfig` を読み込む。
    /// CI のビルドは値が空のため、上の置き換えのテストだけでは、鍵や設定の名前を打ち間違えて配るビルドで Claude を選べなくなっても通る。
    /// xcconfig は後に書いた代入が前の代入を上書きするため、`#include?` より後ろに client ID の代入が 1 行でもあると Secrets.xcconfig の client ID が上書きされる
    @Test func infoPlistのclientIDはxcconfigのビルド設定を参照する() throws {
        let repositoryRootURL = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "..")
        #expect(
            try #require(
                try PropertyListSerialization.propertyList(
                    from: Data(contentsOf: repositoryRootURL.appending(path: "Doquiz-Info.plist")),
                    format: nil
                ) as? [String: Any]
            )[claudeAppAttestClientIDInfoDictionaryKey] as? String == "$(CLAUDE_APP_ATTEST_CLIENT_ID)"
        )
        let xcconfigLines = try String(contentsOf: repositoryRootURL.appending(path: "Doquiz.xcconfig"), encoding: .utf8)
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let includeSecretsLineIndex = try #require(xcconfigLines.firstIndex(of: "#include? \"Secrets.xcconfig\""))
        #expect(xcconfigLines[..<includeSecretsLineIndex].contains("CLAUDE_APP_ATTEST_CLIENT_ID ="))
        #expect(!xcconfigLines[includeSecretsLineIndex...].contains { $0.wholeMatch(of: #/CLAUDE_APP_ATTEST_CLIENT_ID\s*(\[.*\])?\s*=.*/#) != nil })
    }

    /// Claude を App Attest で呼べない理由は、client ID・entitlement・端末が App Attest を使えるか、の順に最初に欠けたものを返し、3 つそろった時だけ nil を返す。
    @Test func claudeを呼べない理由は欠けた条件を返す() {
        #expect(claudeUnavailableReason(clientID: nil, hasEntitlement: true, isAppAttestSupported: true) == "Claude を呼ぶ client ID (App Attest) がまだ無い")
        #expect(claudeUnavailableReason(clientID: nil, hasEntitlement: false, isAppAttestSupported: false) == "Claude を呼ぶ client ID (App Attest) がまだ無い")
        #expect(
            claudeUnavailableReason(clientID: "clid_test", hasEntitlement: false, isAppAttestSupported: true)
                == "App Attest を使う許可 (entitlement) がこのビルドに付いていない"
        )
        #expect(claudeUnavailableReason(clientID: "clid_test", hasEntitlement: true, isAppAttestSupported: false) == "この端末は App Attest を使えない")
        #expect(claudeUnavailableReason(clientID: "clid_test", hasEntitlement: true, isAppAttestSupported: true) == nil)
    }

    /// Claude のモデルが使えないと渡された時は、App Attest で呼べない理由があればその理由を返し、呼ぶための条件がそろっている時は一般の文を返す。
    @Test func claudeが使えない理由は条件がそろっている時に一般の文を返す() {
        #expect(claudeModelUnavailableReason(claudeUnavailableReason: nil) == "Claude が使えない")
        #expect(
            claudeModelUnavailableReason(claudeUnavailableReason: "この端末は App Attest を使えない") == "この端末は App Attest を使えない"
        )
    }

    /// 署名から読んだ entitlement の値は、鍵が無い (nil) 時と false の時は付いていない、true の時と Bool でない値 (App Attest の環境の名前の文字列) の時は付いているとする。
    @Test func entitlementの値はnilとfalseだけを付いていないとする() {
        #expect(!hasEntitlement(entitlementValue: nil))
        #expect(!hasEntitlement(entitlementValue: false))
        #expect(hasEntitlement(entitlementValue: true))
        #expect(hasEntitlement(entitlementValue: "production"))
        #expect(hasEntitlement(entitlementValue: "development"))
        // SecTaskCopyValueForEntitlement が返す CoreFoundation の Bool の値でも、Swift の Bool と同じに読む
        #expect(!hasEntitlement(entitlementValue: kCFBooleanFalse as Any))
        #expect(hasEntitlement(entitlementValue: kCFBooleanTrue as Any))
    }

    /// Claude は API キーを使わないため、API キーを渡しても、client ID が無い間 (今のビルド) は使えない。
    @Test func claudeはAPIキーがあってもclientIDが無い間は使えない() {
        // client ID を足した時は、テストを動かす端末で App Attest を使えるかで結果が変わるため、無い間だけを確かめる
        guard claudeAppAttestClientID == nil else { return }
        #expect(!quizGenerationModelState(quizGenerationModel: .claudeHaiku, isOnDeviceModelAvailable: true, apiKey: "key").isModelAvailable)
        #expect(!quizGenerationModelState(quizGenerationModel: .claudeOpus, isOnDeviceModelAvailable: true, apiKey: "key").isModelAvailable)
        #expect(!usesAPIKey(quizGenerationModel: .claudeHaiku))
        #expect(!usesAPIKey(quizGenerationModel: .claudeOpus))
    }

    /// iOS のビルドが持つとする entitlement の名前の固定値は、アプリの署名に入れる `Doquiz/Doquiz.entitlements` の PCC と App Attest の鍵と同じ。
    @Test func iOSのentitlementの固定値はentitlementsのファイルと同じ() throws {
        let entitlementsFileKeys = Set(
            try #require(
                try PropertyListSerialization.propertyList(
                    from: Data(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../Doquiz/Doquiz.entitlements")),
                    format: nil
                ) as? [String: Any]
            ).keys
        )
        for entitlementName in [privateCloudComputeEntitlementName, appAttestEntitlementName] {
            #expect(entitlementsFileKeys.contains(entitlementName) == iOSEntitlementNames.contains(entitlementName))
            #expect(hasEntitlement(entitlementName: entitlementName) == iOSEntitlementNames.contains(entitlementName))
        }
    }

    /// iOS のビルドは App Attest の entitlement を production の環境で持つ。
    /// 上の固定値とファイルが一致するテストは、両方から App Attest を消しても通り、CI のビルドは client ID が無いため Claude の理由も client ID で先に返る
    @Test func iOSのビルドはAppAttestのentitlementをproductionで持つ() throws {
        #expect(hasEntitlement(entitlementName: appAttestEntitlementName))
        #expect(
            try #require(
                try PropertyListSerialization.propertyList(
                    from: Data(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../Doquiz/Doquiz.entitlements")),
                    format: nil
                ) as? [String: Any]
            )[appAttestEntitlementName] as? String == "production"
        )
    }

    /// PCC は、entitlement があり、かつモデルが使えると答えた時だけ使える。片方だけの時は使えない。
    @Test func pccはentitlementとモデルの両方がそろった時だけ使える() {
        #expect(isPrivateCloudComputeAvailable(hasEntitlement: true, isLanguageModelAvailable: true))
        #expect(!isPrivateCloudComputeAvailable(hasEntitlement: true, isLanguageModelAvailable: false))
        #expect(!isPrivateCloudComputeAvailable(hasEntitlement: false, isLanguageModelAvailable: true))
        #expect(!isPrivateCloudComputeAvailable(hasEntitlement: false, isLanguageModelAvailable: false))
    }

    /// PCC が使えない理由は、entitlement が無い時と、entitlement があっても使えない時 (Apple Intelligence が使えない等) で分ける。
    @Test func pccが使えない理由はentitlementの有無で分ける() {
        #expect(privateCloudComputeUnavailableReason(hasEntitlement: false) == "PCC を使う許可 (entitlement) がこのビルドに付いていない")
        #expect(privateCloudComputeUnavailableReason(hasEntitlement: true) == "PCC が使えない")
    }

    /// iOS のアプリは、署名の有無に関わらず PCC の entitlement を固定値で「ある」と扱うため (`iOSEntitlementNames`)、PCC が使えない時の理由は entitlement ではなく「PCC が使えない」になる。
    @Test func pccのentitlementがあるビルドではpccが使えない理由はentitlementでない() {
        #expect(hasEntitlement(entitlementName: privateCloudComputeEntitlementName))
        #expect(
            quizGenerationUnavailableReason(
                quizGenerationInput: .pageText,
                quizGenerationModel: .privateCloudCompute,
                isModelAvailable: false,
                acceptsImages: true
            ) == "PCC が使えない"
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

    /// 画像の入力のまま画像を受け付けないモデルを選ぶと、入力は本文の文字列に変わる。画像を受け付けるモデルと、本文の文字列の入力では変わらない。
    @Test func 画像を受け付けないモデルを選ぶと入力は本文の文字列に変わる() {
        #expect(quizGenerationInputAfterSelectingModel(currentInput: .pageImage, acceptsImages: false) == .pageText)
        #expect(quizGenerationInputAfterSelectingModel(currentInput: .pageImage, acceptsImages: true) == .pageImage)
        #expect(quizGenerationInputAfterSelectingModel(currentInput: .pageText, acceptsImages: false) == .pageText)
    }

    /// 本文を分ける文字数は、端末内のモデルが受け取れる量の半分。端末内のモデルのほかを選んでいて 0 以下になる時は、空の結果を返さずに投げる。
    /// 端末内のモデルを選んでいる時は 0 でも投げない (配るビルドの振る舞いを変えないため)。
    @Test func 本文を分ける文字数が0になる時はほかのモデルでは投げる() throws {
        #expect(try pageTextCharacterLimit(onDeviceContextSize: 4096, quizGenerationModel: .openAI) == 2048)
        #expect(try pageTextCharacterLimit(onDeviceContextSize: 2, quizGenerationModel: .gemini) == 1)
        #expect(try pageTextCharacterLimit(onDeviceContextSize: 0, quizGenerationModel: .onDevice) == 0)
        #expect(throws: QuizGenerationUnavailableError.self) {
            try pageTextCharacterLimit(onDeviceContextSize: 1, quizGenerationModel: .privateCloudCompute)
        }
        #expect(throws: QuizGenerationUnavailableError.self) {
            try pageTextCharacterLimit(onDeviceContextSize: 0, quizGenerationModel: .openAI)
        }
    }

    /// 読書を始めた時の入力が本文の文字列の時は、ページを足しても画像を持たない。
    @Test func 本文の文字列の入力ではページの画像を持たない() throws {
        #expect(
            keptPageImages(currentReadingPageImages: [], capturedImage: try makeImage(width: 1), quizGenerationInputAtReadingStart: .pageText)
                .isEmpty
        )
    }

    /// 読書を始めた時の入力がページの画像の時は、足したページの画像を読んだ順に持つ。
    @Test func ページの画像の入力では足したページの画像を読んだ順に持つ() throws {
        #expect(
            keptPageImages(
                currentReadingPageImages: keptPageImages(
                    currentReadingPageImages: [],
                    capturedImage: try makeImage(width: 1),
                    quizGenerationInputAtReadingStart: .pageImage
                ),
                capturedImage: try makeImage(width: 2),
                quizGenerationInputAtReadingStart: .pageImage
            ).map(\.width) == [1, 2]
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

    /// 問いの数がページの数より多い時は、同じページを続けて使い、ページの位置は範囲を超えない。
    @Test func 問いの数がページの数より多い時は同じページを続けて使う() {
        // 1 ページで 1601 文字 (問い 3 問) にする。
        #expect(
            planPageImageQuestions(currentReadingPageTexts: [String(repeating: "あ", count: 1601)], questionKinds: [.written]).map(\.pageIndex)
                == [0, 0, 0]
        )
        // 2 ページで 1601 文字 (問い 3 問) にする。
        #expect(
            planPageImageQuestions(
                currentReadingPageTexts: [String(repeating: "あ", count: 800), String(repeating: "い", count: 800)],
                questionKinds: [.written]
            ).map(\.pageIndex) == [0, 0, 1]
        )
    }

    /// 本文が空か、問いの種類が選ばれていない時は、画像の入力の問いを作らない。
    @Test func 本文か問いの種類が無い時は画像の入力の問いを作らない() {
        #expect(planPageImageQuestions(currentReadingPageTexts: [], questionKinds: [.written]).isEmpty)
        #expect(planPageImageQuestions(currentReadingPageTexts: ["本文"], questionKinds: []).isEmpty)
    }

    #if compiler(>=6.4)
        /// 選んだモデルの種類ごとに、そのモデルの Foundation Models の型 (OpenAI と Gemini はそれぞれの提供元の接続先、Claude は公式の package の 2 つのモデル) を作る。
        @Test func 選んだモデルの種類ごとにそのモデルの型を作る() throws {
            #expect(quizLanguageModel(quizGenerationModel: .onDevice, apiKey: "test-key") is SystemLanguageModel)
            #expect(
                quizLanguageModel(quizGenerationModel: .privateCloudCompute, apiKey: "test-key")
                    is PrivateCloudComputeLanguageModel
            )
            let openAILanguageModel = try #require(
                quizLanguageModel(quizGenerationModel: .openAI, apiKey: "test-key") as? ChatCompletionsLanguageModel
            )
            let geminiLanguageModel = try #require(
                quizLanguageModel(quizGenerationModel: .gemini, apiKey: "test-key") as? ChatCompletionsLanguageModel
            )
            #expect(openAILanguageModel.baseURL.host() == "api.openai.com")
            #expect(openAILanguageModel.apiKey == "test-key")
            #expect(geminiLanguageModel.baseURL.host() == "generativelanguage.googleapis.com")
            #expect(geminiLanguageModel.apiKey == "test-key")
            let claudeHaikuLanguageModel = try #require(quizLanguageModel(quizGenerationModel: .claudeHaiku, apiKey: "test-key") as? ClaudeLanguageModel)
            #expect(claudeHaikuLanguageModel.model.id == "claude-haiku-5-5")
            // Claude は画像を受け付けると宣言する (公式の package が画像を送る形を持つため)
            #expect(claudeHaikuLanguageModel.capabilities.contains(.vision))
            #expect((quizLanguageModel(quizGenerationModel: .claudeOpus, apiKey: "test-key") as? ClaudeLanguageModel)?.model.id == "claude-opus-5-5")
            // OpenAI と Gemini は画像を受け付けないと宣言する (画像を送る形を実装していないため)
            #expect(!openAILanguageModel.capabilities.contains(.vision))
        }

        /// 本文の文字列の入力では、モデルへの依頼に今回の本文が文字列で入り、画像は入らない。モデルが返した問いを検査して返す。
        @Test func 本文の文字列の入力ではモデルに本文を文字列で渡す() async throws {
            let fakeLanguageModel = FakeQuizLanguageModel(acceptsImages: true, evidenceQuote: "一枚目の本文")

            // 問いを作る処理は MainActor の外へ値を返すため、#expect の中で呼ばずに一度受ける (Swift 6 の region isolation の検査が通らない)
            let questions = try await makePageTextQuestions(
                quizGenerationModel: .privateCloudCompute,
                makeLanguageModelSession: { _ in makeLanguageModelSession(languageModel: fakeLanguageModel, instructions: questionInstructions(questionPromptCandidate: releasedQuestionPromptCandidate)) },
                currentReadingPageTexts: ["一枚目の本文"],
                previousReadingPageTexts: [],
                questionKinds: [.written],
                questionGuidance: nil,
                questionPromptCandidate: releasedQuestionPromptCandidate,
                characterLimit: 1000
            )

            #expect(questions.map(\.evidenceQuote) == ["一枚目の本文"])
            let promptSegments = try #require(fakeLanguageModel.recordedPromptSegments().first)
            #expect(fakeLanguageModel.recordedPromptSegments().count == 1)
            #expect(joinedText(segments: promptSegments).contains("今回読んだ本文:\n一枚目の本文"))
            #expect(!promptSegments.contains { if case .attachment = $0 { true } else { false } })
        }

        /// 本文の文字列の入力で、問い 1 問ごとの結果 (`recordQuestionAttempt`) が、検査で捨てた問いと理由まで届く。
        /// モデルが返す引用は本文に無いため、問いは 0 問になり、捨てた理由は本文に無い引用になる。
        @Test func 本文の文字列の入力では捨てた問いと理由が問いごとの結果に届く() async throws {
            let fakeLanguageModel = FakeQuizLanguageModel(acceptsImages: true, evidenceQuote: "本文に無い引用")
            let questionAttemptLabels = Mutex<[String]>([])

            // 理由は上のテストと同じ
            let questions = try await makePageTextQuestions(
                quizGenerationModel: .privateCloudCompute,
                makeLanguageModelSession: { _ in makeLanguageModelSession(languageModel: fakeLanguageModel, instructions: questionInstructions(questionPromptCandidate: releasedQuestionPromptCandidate)) },
                currentReadingPageTexts: ["一枚目の本文"],
                previousReadingPageTexts: [],
                questionKinds: [.written],
                questionGuidance: nil,
                questionPromptCandidate: releasedQuestionPromptCandidate,
                characterLimit: 1000,
                recordQuestionAttempt: { questionAttempt in
                    questionAttemptLabels.withLock { $0.append(questionAttemptLabel(questionAttempt: questionAttempt)) }
                }
            )

            #expect(questions.isEmpty)
            #expect(questionAttemptLabels.withLock { $0 } == ["捨てた 本文に無い引用 evidenceQuoteNotInReadingText"])
        }

        /// 画像の入力では、問い 1 問ごとにページの画像 1 枚を添えてモデルを呼び、作った問いは、そのページの本文で検査する。
        /// 1 問目は根拠の引用がある 1 ページ目、2 問目は引用が無い 2 ページ目に割り当たるため、1 問目だけが残り、問いごとの結果には捨てた 2 問目も届く。
        @Test func 画像の入力では問いごとにページの画像を1枚渡しそのページの本文で検査する() async throws {
            let fakeLanguageModel = FakeQuizLanguageModel(acceptsImages: true, evidenceQuote: "根拠の文")
            let questionAttemptLabels = Mutex<[String]>([])

            // 理由は上のテストと同じ
            let questions = try await makePageImageQuestions(
                quizGenerationModel: .onDevice,
                makeLanguageModelSession: { makeLanguageModelSession(languageModel: fakeLanguageModel, instructions: questionInstructions(questionPromptCandidate: releasedQuestionPromptCandidate)) },
                acceptsImages: fakeLanguageModel.capabilities.contains(.vision),
                // 2 ページを改行でつないで 1600 文字 (問い 2 問) にする。
                currentReadingPageTexts: ["根拠の文" + String(repeating: "あ", count: 796), String(repeating: "い", count: 799)],
                currentReadingPageImages: [try makeImage(width: 1), try makeImage(width: 2)],
                questionKinds: [.written],
                questionGuidance: nil,
                questionPromptCandidate: releasedQuestionPromptCandidate,
                recordQuestionAttempt: { questionAttempt in
                    questionAttemptLabels.withLock { $0.append(questionAttemptLabel(questionAttempt: questionAttempt)) }
                }
            )

            #expect(questions.map(\.evidenceQuote) == ["根拠の文"])
            // 問いごとの結果は、通った 1 問目と、2 ページ目の本文に引用が無く捨てた 2 問目
            #expect(questionAttemptLabels.withLock { $0 } == ["通った 根拠の文", "捨てた 根拠の文 evidenceQuoteNotInReadingText"])
            let recordedPromptSegments = fakeLanguageModel.recordedPromptSegments()
            #expect(recordedPromptSegments.count == 2)
            // 1 問目は 1 ページ目 (幅 1)、2 問目は 2 ページ目 (幅 2) の画像を、1 枚ずつ添える
            #expect(
                recordedPromptSegments.map { promptSegments in
                    promptSegments.compactMap { segment -> Int? in
                        guard case .attachment(let attachmentSegment) = segment, case .image(let imageAttachment) = attachmentSegment.content else {
                            return nil
                        }
                        return imageAttachment.cgImage.width
                    }
                } == [[1], [2]])
            #expect(recordedPromptSegments.allSatisfy { !joinedText(segments: $0).contains("今回読んだ本文:") })
        }

        /// 画像の入力でも、要約の正誤は、アプリが選んだ向きの頼む文をモデルに渡し、その向きの答えを付ける (issue https://github.com/bannzai/doquiz/issues/242 )。
        @Test func 画像の入力でも要約の正誤は選んだ向きで頼んで答えを付ける() async throws {
            let fakeLanguageModel = FakeQuizLanguageModel(
                acceptsImages: true,
                evidenceQuote: "猫は魚を好む。",
                responseJSON: #"{"evidenceQuote":"猫は魚を好む。","matchingStatement":"猫は魚が好きだ。","contradictingStatement":"猫は魚が嫌いだ。"}"#
            )

            // 理由は上のテストと同じ
            let questions = try await makePageImageQuestions(
                quizGenerationModel: .onDevice,
                makeLanguageModelSession: { makeLanguageModelSession(languageModel: fakeLanguageModel, instructions: questionInstructions(questionPromptCandidate: .balancedSummaryAnswer)) },
                acceptsImages: true,
                currentReadingPageTexts: ["猫は魚を好む。"],
                currentReadingPageImages: [try makeImage()],
                questionKinds: [.summaryTrueFalse],
                questionGuidance: nil,
                questionPromptCandidate: .balancedSummaryAnswer,
                chooseSummaryStatementTruth: { .contradicting }
            )

            #expect(questions.map(\.text) == ["猫は魚が嫌いだ。"])
            #expect(questions.map(\.modelAnswer) == ["誤り"])
            #expect(
                fakeLanguageModel.recordedPromptSegments().map { joinedText(segments: $0) }
                    .map { $0.hasPrefix(makeSummaryStatementRequest(summaryStatementTruth: .contradicting)) } == [true]
            )
        }

        /// 画像を受け付けないモデルで画像の入力を選んでいる時は、モデルを呼ばずに作れない理由を投げる (文字列の入力へ黙って切り替えない)。
        @Test func 画像を受け付けないモデルでは画像の入力の問いを作らずに理由を投げる() async throws {
            let fakeLanguageModel = FakeQuizLanguageModel(acceptsImages: false, evidenceQuote: "本文")

            await #expect {
                // 作った問いを MainActor の外へ返さないため、結果を捨てる (Swift 6 の region isolation の検査が通らない)
                _ = try await makePageImageQuestions(
                    quizGenerationModel: .onDevice,
                    makeLanguageModelSession: { makeLanguageModelSession(languageModel: fakeLanguageModel, instructions: questionInstructions(questionPromptCandidate: releasedQuestionPromptCandidate)) },
                    acceptsImages: fakeLanguageModel.capabilities.contains(.vision),
                    currentReadingPageTexts: ["本文"],
                    currentReadingPageImages: [try makeImage()],
                    questionKinds: [.written],
                    questionGuidance: nil,
                    questionPromptCandidate: releasedQuestionPromptCandidate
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
                    quizGenerationModel: .onDevice,
                    makeLanguageModelSession: { makeLanguageModelSession(languageModel: fakeLanguageModel, instructions: questionInstructions(questionPromptCandidate: releasedQuestionPromptCandidate)) },
                    acceptsImages: true,
                    currentReadingPageTexts: ["一枚目の本文", "二枚目の本文"],
                    currentReadingPageImages: [try makeImage()],
                    questionKinds: [.written],
                    questionGuidance: nil,
                    questionPromptCandidate: releasedQuestionPromptCandidate
                )
            } throws: { error in
                guard let mismatchError = error as? QuizPageImageCountMismatchError else {
                    return false
                }
                return mismatchError.pageTextCount == 2 && mismatchError.pageImageCount == 1
            }
            #expect(fakeLanguageModel.recordedPromptSegments().isEmpty)
        }

        /// OpenAI のモデルは、API キーが無い時は要求を送らずに `ChatCompletionsError.missingAPIKey` を投げ、問いを作れずに失敗する。
        ///
        /// 実物のクイズ (`FoundationModelsQuizEngine`) を通さないのは、1 回に渡す本文の文字数の上限が端末内のモデルの `contextSize` で決まり、
        /// CI の Simulator ではその値で問いが 1 問も決まらず、モデルが呼ばれないため (このテストの前の版の CI の実測: 投げずに空の問いを返した)。
        @Test func openAIのモデルはAPIキーが無いと問いを作れない() async throws {
            await #expect {
                // 作った問いを MainActor の外へ返さないため、結果を捨てる (Swift 6 の region isolation の検査が通らない)
                _ = try await makePageTextQuestions(
                    quizGenerationModel: .privateCloudCompute,
                    makeLanguageModelSession: { _ in
                        makeLanguageModelSession(
                            languageModel: quizLanguageModel(quizGenerationModel: .openAI, apiKey: nil),
                            instructions: questionInstructions(questionPromptCandidate: releasedQuestionPromptCandidate)
                        )
                    },
                    currentReadingPageTexts: ["本文"],
                    previousReadingPageTexts: [],
                    questionKinds: [.written],
                    questionGuidance: nil,
                    questionPromptCandidate: releasedQuestionPromptCandidate,
                    characterLimit: 1000
                )
            } throws: { error in
                // LanguageModelSession が実行側の error を包んで投げるかは確かめていないため、包んだ error の説明に含まれる場合も当たりとする
                (error as? ChatCompletionsError) == .missingAPIKey || String(describing: error).contains("missingAPIKey")
            }
        }

        /// API キーが空の文字の時も、キーが無い時と同じく、要求を送らずに `ChatCompletionsError.missingAPIKey` を投げる。
        @Test func openAIのモデルはAPIキーが空だと問いを作れない() async throws {
            await #expect {
                // 作った問いを MainActor の外へ返さないため、結果を捨てる (Swift 6 の region isolation の検査が通らない)
                _ = try await makePageTextQuestions(
                    quizGenerationModel: .privateCloudCompute,
                    makeLanguageModelSession: { _ in
                        makeLanguageModelSession(
                            languageModel: quizLanguageModel(quizGenerationModel: .gemini, apiKey: ""),
                            instructions: questionInstructions(questionPromptCandidate: releasedQuestionPromptCandidate)
                        )
                    },
                    currentReadingPageTexts: ["本文"],
                    previousReadingPageTexts: [],
                    questionKinds: [.written],
                    questionGuidance: nil,
                    questionPromptCandidate: releasedQuestionPromptCandidate,
                    characterLimit: 1000
                )
            } throws: { error in
                // 理由は上のテストと同じ
                (error as? ChatCompletionsError) == .missingAPIKey || String(describing: error).contains("missingAPIKey")
            }
        }

        /// 実物のクイズは、選んだ入力で問いの作り方を選ぶ。画像の入力と OpenAI (画像を受け付けない) を選ぶと、画像の入力の処理に進み、作れない理由を投げる。
        /// 同じ OpenAI でも本文の文字列の入力では、この理由を投げない (本文の文字列の処理に進むため)。
        @Test func 実物のクイズは選んだ入力の処理に進む() async throws {
            await #expect {
                // 作った問いを MainActor の外へ返さないため、結果を捨てる (Swift 6 の region isolation の検査が通らない)
                _ = try await FoundationModelsQuizEngine(quizGenerationInput: .pageImage, quizGenerationModel: .openAI, fallbackQuizGenerationModels: [], apiKey: "key")
                    .makeQuestions(currentReadingPageTexts: ["本文"], previousReadingPageTexts: [], questionKinds: [.written], questionGuidance: nil)
            } throws: { error in
                (error as? QuizGenerationUnavailableError)?.reason == "このモデルは画像を受け付けない"
            }
            // OpenAI の本文の文字列の処理に進むと、API キーが無いか、CI の Simulator では本文を分ける文字数が決まらずに投げる。どちらも画像の理由ではない
            await #expect {
                // 理由は上と同じ
                _ = try await FoundationModelsQuizEngine(quizGenerationInput: .pageText, quizGenerationModel: .openAI, fallbackQuizGenerationModels: [], apiKey: nil)
                    .makeQuestions(currentReadingPageTexts: ["本文"], previousReadingPageTexts: [], questionKinds: [.written], questionGuidance: nil)
            } throws: { error in
                (error as? QuizGenerationUnavailableError)?.reason != "このモデルは画像を受け付けない"
            }
        }

        /// 実物のクイズの答えの判定は、選んだモデルで行う。OpenAI を選び API キーが無い時は、要求を送らずに失敗する。
        @Test func 実物のクイズは選んだモデルで答えを判定する() async throws {
            await #expect {
                try await FoundationModelsQuizEngine(quizGenerationModel: .openAI, fallbackQuizGenerationModels: [], apiKey: nil).judgeWithModel(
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
                // 理由は「openAIのモデルはAPIキーが無いと問いを作れない」と同じ
                (error as? ChatCompletionsError) == .missingAPIKey || String(describing: error).contains("missingAPIKey")
            }
        }

        /// 端末内のモデルのほかを選んだ実物のクイズは、端末内のモデルが使えるかに関わらず、使えると返す (「読書を始める」を止めないため)。
        @Test func 端末内のモデルのほかを選んだクイズは使えると返す() {
            for quizGenerationModel in QuizGenerationModel.allCases where quizGenerationModel != .onDevice {
                guard case .available = FoundationModelsQuizEngine(quizGenerationModel: quizGenerationModel, fallbackQuizGenerationModels: []).availability else {
                    Issue.record("\(quizGenerationModel) が使えると返さなかった")
                    continue
                }
            }
        }

        /// Chat Completions へ送る出力の形から、`x-` で始まるキーワードだけを取り除き、`properties`・`$defs` の直下の名前は `x-` で始まっても残す。
        @Test func 出力の形からxで始まるキーワードだけを取り除く() throws {
            let jsonSchema = try #require(
                removingVendorExtensionKeys(
                    jsonSchema: [
                        "type": "object",
                        "x-order": ["x-name", "title"],
                        "properties": [
                            "x-name": ["type": "string", "x-order": []],
                            "title": ["type": "string"],
                        ],
                        "$defs": ["x-item": ["type": "array", "items": [["x-hint": "a", "type": "string"]]]],
                    ] as [String: Any]) as? [String: Any]
            )

            #expect(Set(jsonSchema.keys) == ["type", "properties", "$defs"])
            let properties = try #require(jsonSchema["properties"] as? [String: Any])
            #expect(Set(properties.keys) == ["x-name", "title"])
            #expect(Set(try #require(properties["x-name"] as? [String: Any]).keys) == ["type"])
            // #require は入れ子にできない (macro の再帰展開のエラーになる) ため、段ごとに受ける
            let definitions = try #require(jsonSchema["$defs"] as? [String: Any])
            let itemDefinition = try #require(definitions["x-item"] as? [String: Any])
            #expect(try #require(itemDefinition["items"] as? [[String: Any]]).map { Set($0.keys) } == [["type"]])
        }

        /// Chat Completions の応答は、200 番台の時だけ先頭の候補の文を返し、200 番台の前後の status code と HTTP でない応答では、status code を持った失敗を投げる。
        @Test func chatCompletionsの応答は200番台の時だけ文を返す() throws {
            let responseData = Data(#"{"choices":[{"message":{"content":"一つ目"}},{"message":{"content":"二つ目"}}]}"#.utf8)

            #expect(try chatCompletionsContent(statusCode: 200, responseBodyData: responseData) == "一つ目")
            #expect(try chatCompletionsContent(statusCode: 299, responseBodyData: responseData) == "一つ目")
            #expect(throws: ChatCompletionsError.unexpectedStatus(statusCode: 199)) {
                try chatCompletionsContent(statusCode: 199, responseBodyData: responseData)
            }
            #expect(throws: ChatCompletionsError.unexpectedStatus(statusCode: 300)) {
                try chatCompletionsContent(statusCode: 300, responseBodyData: responseData)
            }
            #expect(throws: ChatCompletionsError.unexpectedStatus(statusCode: nil)) {
                try chatCompletionsContent(statusCode: nil, responseBodyData: responseData)
            }
        }

        /// 使ったトークンの数は、入力が `prompt_tokens`、出力が `total_tokens` から入力を引いた数 (考える過程のトークンを含めるため) になり、
        /// `total_tokens` が無い時は `completion_tokens`、`usage` が無い時と本文を読めない時は nil になる。
        @Test func chatCompletionsの応答から使ったトークンの数を読む() {
            let usage = chatCompletionsUsage(
                responseBodyData: Data(#"{"choices":[],"usage":{"prompt_tokens":100,"completion_tokens":20,"total_tokens":150}}"#.utf8)
            )
            #expect(usage?.inputTokenCount == 100)
            #expect(usage?.outputTokenCount == 50)
            let usageWithoutTotal = chatCompletionsUsage(responseBodyData: Data(#"{"choices":[],"usage":{"prompt_tokens":100,"completion_tokens":20}}"#.utf8))
            #expect(usageWithoutTotal?.inputTokenCount == 100)
            #expect(usageWithoutTotal?.outputTokenCount == 20)
            #expect(chatCompletionsUsage(responseBodyData: Data(#"{"choices":[{"message":{"content":"文"}}]}"#.utf8)) == nil)
            #expect(chatCompletionsUsage(responseBodyData: Data("not json".utf8)) == nil)
        }

        /// 応答の候補が無い時と、先頭の候補の文が null の時は、文が無いことを投げる。
        @Test func chatCompletionsの応答に文が無い時は投げる() {
            #expect(throws: ChatCompletionsError.noContent) {
                try chatCompletionsContent(statusCode: 200, responseBodyData: Data(#"{"choices":[]}"#.utf8))
            }
            #expect(throws: ChatCompletionsError.noContent) {
                try chatCompletionsContent(statusCode: 200, responseBodyData: Data(#"{"choices":[{"message":{"content":null}}]}"#.utf8))
            }
        }

        /// 失敗の説明は status code だけを出し、HTTP でない応答では unknown と出す (応答の本文を混ぜない)。
        @Test func chatCompletionsの失敗の説明はstatusCodeだけを出す() {
            #expect(ChatCompletionsError.unexpectedStatus(statusCode: 401).errorDescription == "HTTP status 401")
            #expect(ChatCompletionsError.unexpectedStatus(statusCode: nil).errorDescription == "HTTP status unknown")
            #expect(ChatCompletionsError.missingAPIKey.errorDescription == "API キーが保存されていない")
            #expect(ChatCompletionsError.noContent.errorDescription == "応答に文が無い")
        }

        /// 会話の記録は、指示を system、依頼を user、応答を assistant の発言にし、文の部分だけをつなぐ。
        @Test func chatCompletionsの発言は指示をsystemに依頼をuserに応答をassistantにする() throws {
            #expect(
                chatCompletionsMessages(
                    transcript: Transcript(entries: [
                        .instructions(Transcript.Instructions(segments: [.text(Transcript.TextSegment(content: "指示"))], toolDefinitions: [])),
                        .prompt(
                            Transcript.Prompt(segments: [
                                .text(Transcript.TextSegment(content: "依頼の")),
                                .text(Transcript.TextSegment(content: "文")),
                            ])
                        ),
                        .response(Transcript.Response(assetIDs: [], segments: [.text(Transcript.TextSegment(content: "応答"))])),
                    ])
                ) == [["role": "system", "content": "指示"], ["role": "user", "content": "依頼の文"], ["role": "assistant", "content": "応答"]]
            )
        }

        /// 要求の本文は、モデルの名前と発言を入れ、出力の形がある時だけ response_format (strict の json_schema。x- で始まるキーワードを除く) を付ける。
        @Test func chatCompletionsの要求は出力の形がある時だけresponseFormatを付ける() throws {
            let transcript = Transcript(entries: [
                .prompt(Transcript.Prompt(segments: [.text(Transcript.TextSegment(content: "依頼"))]))
            ])
            let withoutSchemaBody = try #require(
                try JSONSerialization.jsonObject(
                    with: chatCompletionsRequestBody(
                        request: LanguageModelExecutorGenerationRequest(
                            id: UUID(),
                            transcript: transcript,
                            enabledTools: [],
                            generationOptions: GenerationOptions(),
                            contextOptions: ContextOptions(),
                            metadata: [:]
                        ),
                        modelName: "test-model"
                    )
                ) as? [String: Any]
            )
            #expect(withoutSchemaBody["model"] as? String == "test-model")
            #expect(withoutSchemaBody["messages"] as? [[String: String]] == [["role": "user", "content": "依頼"]])
            #expect(withoutSchemaBody["response_format"] == nil)

            let withSchemaBody = try #require(
                try JSONSerialization.jsonObject(
                    with: chatCompletionsRequestBody(
                        request: LanguageModelExecutorGenerationRequest(
                            id: UUID(),
                            transcript: transcript,
                            enabledTools: [],
                            schema: GeneratedQuestion.generationSchema,
                            generationOptions: GenerationOptions(),
                            contextOptions: ContextOptions(),
                            metadata: [:]
                        ),
                        modelName: "test-model"
                    )
                ) as? [String: Any]
            )
            let responseFormat = try #require(withSchemaBody["response_format"] as? [String: Any])
            #expect(responseFormat["type"] as? String == "json_schema")
            let jsonSchemaFormat = try #require(responseFormat["json_schema"] as? [String: Any])
            #expect(jsonSchemaFormat["strict"] as? Bool == true)
            #expect(!String(describing: try #require(jsonSchemaFormat["schema"])).contains("x-order"))
        }

        /// OpenAI と Gemini は、API キーを保存している時だけ使える。空のキーは保存していない時と同じに扱う。
        @Test func openAIとGeminiはAPIキーがある時だけ使える() {
            #expect(quizGenerationModelState(quizGenerationModel: .openAI, isOnDeviceModelAvailable: true, apiKey: "key").isModelAvailable)
            #expect(!quizGenerationModelState(quizGenerationModel: .openAI, isOnDeviceModelAvailable: true, apiKey: nil).isModelAvailable)
            #expect(!quizGenerationModelState(quizGenerationModel: .gemini, isOnDeviceModelAvailable: true, apiKey: "").isModelAvailable)
            #expect(!quizGenerationModelState(quizGenerationModel: .gemini, isOnDeviceModelAvailable: true, apiKey: "key").acceptsImages)
        }

        /// 端末内のモデルが使えるかは、渡した値 (開発者メニューの偽の値を含めて呼び出し側が決めた値) をそのまま返す。
        @Test func 端末内のモデルが使えるかは渡した値を返す() {
            #expect(quizGenerationModelState(quizGenerationModel: .onDevice, isOnDeviceModelAvailable: true, apiKey: nil).isModelAvailable)
            #expect(!quizGenerationModelState(quizGenerationModel: .onDevice, isOnDeviceModelAvailable: false, apiKey: "key").isModelAvailable)
        }
    #endif

    /// Keychain の保存先は、保存すると同じモデルのキーだけが読め、同じ値を何度保存しても結果は同じで (2 回目は更新)、消すと読めなくなる。
    @Test func apiキーはKeychainに保存すると読めて消すと読めない() throws {
        let fakeKeychain = FakeAPIKeyKeychain()
        let quizModelAPIKeyStore = fakeKeychain.store()

        #expect(try quizModelAPIKeyStore.load(.gemini) == nil)
        try quizModelAPIKeyStore.save("first-key", .gemini)
        try quizModelAPIKeyStore.save("second-key", .gemini)
        #expect(try quizModelAPIKeyStore.load(.gemini) == "second-key")
        #expect(try quizModelAPIKeyStore.load(.openAI) == nil)
        #expect(fakeKeychain.storedAccessibility["gemini"] == (kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String))

        try quizModelAPIKeyStore.delete(.gemini)
        try quizModelAPIKeyStore.delete(.gemini)
        #expect(try quizModelAPIKeyStore.load(.gemini) == nil)
    }

    /// Keychain の操作が失敗した時は、結果のコードを持った error を投げる。読めなかったキーは、保存していないキーと同じに扱う。
    @Test func keychainの操作が失敗した時は結果のコードを投げる() {
        let fakeKeychain = FakeAPIKeyKeychain()
        fakeKeychain.failureStatus = errSecMissingEntitlement
        let quizModelAPIKeyStore = fakeKeychain.store()

        #expect(throws: QuizModelAPIKeyKeychainError(status: errSecMissingEntitlement)) {
            try quizModelAPIKeyStore.save("key", .openAI)
        }
        #expect(throws: QuizModelAPIKeyKeychainError(status: errSecMissingEntitlement)) {
            try quizModelAPIKeyStore.load(.openAI)
        }
        #expect(throws: QuizModelAPIKeyKeychainError(status: errSecMissingEntitlement)) {
            try quizModelAPIKeyStore.delete(.openAI)
        }
        #expect(quizModelAPIKeyStore.loadedAPIKey(quizGenerationModel: .openAI) == nil)
    }

    /// Keychain が成功を返しても値が読めない時は errSecDecode を投げる。上書きの更新が失敗した時は、その結果のコードを投げる。
    @Test func keychainの値が読めない時と更新が失敗した時は投げる() throws {
        let fakeKeychain = FakeAPIKeyKeychain()
        let quizModelAPIKeyStore = fakeKeychain.store()
        try quizModelAPIKeyStore.save("first-key", .openAI)
        fakeKeychain.returnsUndecodableData = true
        #expect(throws: QuizModelAPIKeyKeychainError(status: errSecDecode)) {
            try quizModelAPIKeyStore.load(.openAI)
        }

        fakeKeychain.updateFailureStatus = errSecInteractionNotAllowed
        #expect(throws: QuizModelAPIKeyKeychainError(status: errSecInteractionNotAllowed)) {
            try quizModelAPIKeyStore.save("second-key", .openAI)
        }
    }

    /// メモリの中の保存先は、最初はキーが無く、保存したモデルのキーだけが読め、消すと読めなくなる。
    @Test func メモリの中の保存先は保存したキーだけを読める() throws {
        let quizModelAPIKeyStore = makeInMemoryQuizModelAPIKeyStore()

        #expect(quizModelAPIKeyStore.loadedAPIKey(quizGenerationModel: .openAI) == nil)
        try quizModelAPIKeyStore.save("openai-key", .openAI)
        #expect(quizModelAPIKeyStore.loadedAPIKey(quizGenerationModel: .openAI) == "openai-key")
        #expect(quizModelAPIKeyStore.loadedAPIKey(quizGenerationModel: .gemini) == nil)
        try quizModelAPIKeyStore.delete(.openAI)
        #expect(quizModelAPIKeyStore.loadedAPIKey(quizGenerationModel: .openAI) == nil)
    }

    /// 幅 `width`・高さ 1 の画像を作る。どのページの画像を添えたかを幅で見分けるため、中身は決めない。
    /// 既定の幅 1 は、どのページの画像かを見分けないテストで使う最小の大きさ。
    private func makeImage(width: Int = 1) throws -> CGImage {
        try #require(
            CGContext(
                data: nil,
                width: width,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )?.makeImage()
        )
    }
}

/// 問い 1 問ごとの結果 `questionAttempt` を、テストで比べる 1 行の文にして返す (例: 「捨てた <引用> <理由>」)。
nonisolated func questionAttemptLabel(questionAttempt: QuestionAttempt) -> String {
    switch questionAttempt {
    case .accepted(let question):
        "通った \(question.evidenceQuote)"
    case .rejected(let question, let rejectionReason):
        "捨てた \(question.evidenceQuote) \(rejectionReason.rawValue)"
    case .failed(let error):
        "失敗 \(error)"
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
        /// 記述の問いの代わりに返す JSON の文字列。記述の問いと違う出力の形 (`GeneratedContradictingSummary` 等) で呼ばれるテストが決める。
        // 既定で nil なのは、ほとんどのテストが記述の問いの形 (`GeneratedQuestion`) で呼ぶため
        var responseJSON: String? = nil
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

        /// 依頼を記録し、`responseJSON` か記述の問いの形 (`GeneratedQuestion`) の JSON を返す実行側。
        nonisolated struct Executor: LanguageModelExecutor {
            /// 実行側を作る。LanguageModelExecutor が init(configuration:) を求めるため書く。設定は使わない。
            init(configuration: Int) {}

            /// 依頼の会話の記録を model の入れ物に足し、`model.responseJSON` を返す。nil の時は `model.evidenceQuote` を根拠にした記述の問いを返す。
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
                            try model.responseJSON
                                ?? String(
                                    decoding: try JSONSerialization.data(withJSONObject: [
                                        "evidenceQuote": model.evidenceQuote,
                                        "questionText": "偽のモデルの問いは何か。",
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

/// Keychain の代わりに、アカウントごとの値をメモリに置く偽の Keychain。CI の Simulator の単体テストは Keychain を使えない (errSecMissingEntitlement) ため使う。
@MainActor private final class FakeAPIKeyKeychain {
    /// アカウント (モデルの生の値) ごとの保存した値。最初は空 (まだ何も保存していないため)。
    var storedData: [String: Data] = [:]
    /// アカウントごとの、保存した時の読める条件 (`kSecAttrAccessible`)。最初は空 (まだ何も保存していないため)。
    var storedAccessibility: [String: String] = [:]
    /// 設定すると、どの操作もこの結果のコードを返して失敗する。最初は nil (失敗させないため)。
    var failureStatus: OSStatus?
    /// 設定すると、更新だけがこの結果のコードを返して失敗する。最初は nil (失敗させないため)。
    var updateFailureStatus: OSStatus?
    /// true にすると、読み出しが成功を返しつつ Data でない値を返す。最初は false (保存した値を返すため)。
    var returnsUndecodableData = false

    /// この偽の Keychain を読み書きする API キーの保存先を返す。
    func store() -> QuizModelAPIKeyStore {
        makeKeychainQuizModelAPIKeyStore(
            keychainService: "test",
            keychain: KeychainOperations(
                copyMatching: { [self] query, result in
                    if let failureStatus {
                        return failureStatus
                    }
                    guard let data = storedData[account(query: query)] else {
                        return errSecItemNotFound
                    }
                    result.pointee = returnsUndecodableData ? "Data でない値" as CFString : data as CFData
                    return errSecSuccess
                },
                update: { [self] query, attributesToUpdate in
                    if let failureStatus = failureStatus ?? updateFailureStatus {
                        return failureStatus
                    }
                    storedData[account(query: query)] = (attributesToUpdate as NSDictionary)[kSecValueData as String] as? Data
                    return errSecSuccess
                },
                add: { [self] attributes in
                    if let failureStatus {
                        return failureStatus
                    }
                    guard storedData[account(query: attributes)] == nil else {
                        return errSecDuplicateItem
                    }
                    storedData[account(query: attributes)] = (attributes as NSDictionary)[kSecValueData as String] as? Data
                    storedAccessibility[account(query: attributes)] = (attributes as NSDictionary)[kSecAttrAccessible as String] as? String
                    return errSecSuccess
                }
            ),
            deleteItem: { [self] query in
                if let failureStatus {
                    return failureStatus
                }
                guard storedData.removeValue(forKey: account(query: query)) != nil else {
                    return errSecItemNotFound
                }
                return errSecSuccess
            }
        )
    }

    /// Keychain の検索の条件 `query` のアカウントを返す。
    private func account(query: CFDictionary) -> String {
        // アカウントの無い条件は、どのモデルのキーにも当たらない空のアカウントとして扱う (保存先はいつもアカウントを渡すため、テストでは起きない)
        (query as NSDictionary)[kSecAttrAccount as String] as? String ?? ""
    }
}
