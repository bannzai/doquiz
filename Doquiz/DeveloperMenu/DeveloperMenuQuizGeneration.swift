#if DEBUG
    import FoundationModels
    import SwiftUI

    /// 開発者メニューの、問いの作り方 (入力とモデル) を選ぶ section と、外部のモデルの API キーを保存する section。
    ///
    /// 選んだ組み合わせは UserDefaults に保存し、本の画面が読書を終えた後のクイズを作る時に同じ値を読む (`quizGenerationSelection`)。
    /// 選べない組み合わせ (`quizGenerationUnavailableReason` が理由を返す組み合わせ) の行は、理由を出して押せなくする。
    struct DeveloperMenuQuizGenerationSections: View {
        /// 開発者メニューで最後に実行した操作が失敗した時のエラーの内容。API キーの保存と削除の失敗を入れる。
        @Binding var failureDescription: String?
        /// 問いを作るモデルの API キーの保存先。アプリの入口 (`DoquizApp`) が、UI テストの起動ではメモリの中、それ以外では Keychain を渡す。
        @Environment(QuizModelAPIKeyStore.self) private var quizModelAPIKeyStore
        /// 開発者メニューで選んだ、問いを作る時の入力。値が無い時の扱いは `quizGenerationSelection`。
        @AppStorage(developerMenuQuizGenerationInputKey) private var storedQuizGenerationInput: QuizGenerationInput?
        /// 開発者メニューで選んだ、問いを作るモデル。値が無い時の扱いは `quizGenerationSelection`。
        @AppStorage(developerMenuQuizGenerationModelKey) private var storedQuizGenerationModel: QuizGenerationModel?
        /// 開発者メニューで選んだ、問いを作るモデルへの指示の文の候補。値が無い時の扱いは `promptCandidateSelection`。
        @AppStorage(developerMenuQuestionPromptCandidateKey) private var storedQuestionPromptCandidate: QuestionPromptCandidate?
        /// 開発者メニューで選んだ、答えを判定するモデルへの指示の文の候補。値が無い時の扱いは `promptCandidateSelection`。
        @AppStorage(developerMenuJudgementPromptCandidateKey) private var storedJudgementPromptCandidate: JudgementPromptCandidate?
        /// 端末内のモデルが使えるかの確かめ方。端末内のモデルを選べるかを、アプリの入口の画面 (`ContentView`) と同じ値で決めるために読む。
        /// 既定を `.real` にしているのは、開発者メニューの同じ値の既定 (`DeveloperMenuView`) と合わせるため。
        @AppStorage(developerMenuQuizAvailabilityKey) private var quizAvailability = DeveloperMenuQuizAvailability.real
        /// モデルごとの、今使えるかと、画像を受け付けると宣言しているか。画面を開いた時・API キーを保存か削除した時・端末内のモデルの確かめ方を変えた時に読み直す。
        /// 最初は空 (画面を開いた時に読むまで、どのモデルも使えない・画像を受け付けないとして扱い、読む前に使えない組み合わせを選ばせないため)。
        @State private var quizGenerationModelStates: [QuizGenerationModel: (isModelAvailable: Bool, acceptsImages: Bool)] = [:]
        /// API キーの入力欄に入れている文。提供元ごとに持ち、保存したら空にする。
        /// 最初は空 (保存したキーを入力欄に読み戻さず、入れ直す時だけ打つため)。
        @State private var enteredAPIKeyTexts: [QuizModelAPIKeyProvider: String] = [:]

        var body: some View {
            Section {
                ForEach(QuizGenerationInput.allCases, id: \.self) { selectableQuizGenerationInput in
                    selectionRow(
                        title: quizGenerationInputLabel(quizGenerationInput: selectableQuizGenerationInput),
                        isSelected: currentQuizGenerationSelection.input == selectableQuizGenerationInput,
                        unavailableReason: unavailableReason(
                            quizGenerationInput: selectableQuizGenerationInput,
                            quizGenerationModel: currentQuizGenerationSelection.model
                        ),
                        accessibilityIdentifier: "developer_menu_quiz_generation_input_\(selectableQuizGenerationInput.rawValue)",
                        select: {
                            storedQuizGenerationInput = selectableQuizGenerationInput
                        }
                    )
                }
            } header: {
                Text(verbatim: "問いを作る時の入力")
            } footer: {
                Text(verbatim: "ページの画像は 読書を始めた時に選んでいた時だけ メモリに持つ (保存しない)")
            }
            Section {
                ForEach(QuizGenerationModel.allCases, id: \.self) { selectableQuizGenerationModel in
                    selectionRow(
                        title: quizGenerationModelLabel(quizGenerationModel: selectableQuizGenerationModel),
                        isSelected: currentQuizGenerationSelection.model == selectableQuizGenerationModel,
                        // モデルの行は、本文の文字列の入力で作れるかで決める (画像を受け付けないことでモデルの行まで押せなくすると、
                        // 画像の入力を選んだまま端末内のモデルが使えなくなった時に、どの行も押せず作れる組み合わせへ戻れないため)
                        unavailableReason: unavailableReason(
                            quizGenerationInput: .pageText,
                            quizGenerationModel: selectableQuizGenerationModel
                        ),
                        accessibilityIdentifier: "developer_menu_quiz_generation_model_\(selectableQuizGenerationModel.rawValue)",
                        select: {
                            // 状態をまだ読んでいないモデルは画像を受け付けないとして扱う (理由は unavailableReason と同じ)
                            storedQuizGenerationInput = quizGenerationInputAfterSelectingModel(
                                currentInput: currentQuizGenerationSelection.input,
                                acceptsImages: quizGenerationModelStates[selectableQuizGenerationModel]?.acceptsImages ?? false
                            )
                            storedQuizGenerationModel = selectableQuizGenerationModel
                        }
                    )
                }
            } header: {
                Text(verbatim: "問いを作るモデル")
            } footer: {
                Text(verbatim: "端末内のモデルのほかを選ぶと 読んだ本文か画像が そのモデルの提供元のサーバーへ送られる\n答えの判定も 選んだモデルで行う")
            }
            Section {
                ForEach(QuestionPromptCandidate.allCases, id: \.self) { selectableQuestionPromptCandidate in
                    selectionRow(
                        title: selectableQuestionPromptCandidate.rawValue,
                        isSelected: currentPromptCandidateSelection.question == selectableQuestionPromptCandidate,
                        unavailableReason: nil,
                        accessibilityIdentifier: "developer_menu_question_prompt_candidate_\(selectableQuestionPromptCandidate.rawValue)",
                        select: {
                            storedQuestionPromptCandidate = selectableQuestionPromptCandidate
                        }
                    )
                }
            } header: {
                Text(verbatim: "問いを作る指示の文の候補")
            } footer: {
                Text(verbatim: "配るビルドは \(releasedQuestionPromptCandidate.rawValue) だけを使う")
            }
            Section {
                ForEach(JudgementPromptCandidate.allCases, id: \.self) { selectableJudgementPromptCandidate in
                    selectionRow(
                        title: selectableJudgementPromptCandidate.rawValue,
                        isSelected: currentPromptCandidateSelection.judgement == selectableJudgementPromptCandidate,
                        unavailableReason: nil,
                        accessibilityIdentifier: "developer_menu_judgement_prompt_candidate_\(selectableJudgementPromptCandidate.rawValue)",
                        select: {
                            storedJudgementPromptCandidate = selectableJudgementPromptCandidate
                        }
                    )
                }
            } header: {
                Text(verbatim: "答えを判定する指示の文の候補")
            } footer: {
                Text(verbatim: "配るビルドは \(releasedJudgementPromptCandidate.rawValue) だけを使う\n選んだモデル (PCC を含む) で使う")
            }
            Section {
                ForEach(QuizModelAPIKeyProvider.allCases, id: \.self) { quizModelAPIKeyProvider in
                    apiKeyRows(quizModelAPIKeyProvider: quizModelAPIKeyProvider)
                }
            } header: {
                Text(verbatim: "API キー")
            } footer: {
                Text(verbatim: "キーは この端末の Keychain にだけ保存する")
            }
            .onAppear {
                refreshQuizGenerationModelStates()
            }
            .onChange(of: quizAvailability) {
                refreshQuizGenerationModelStates()
            }
        }

        /// 今選んでいる入力とモデル (開発者メニューのあるビルドの `quizGenerationSelection`)。
        private var currentQuizGenerationSelection: (input: QuizGenerationInput, model: QuizGenerationModel) {
            quizGenerationSelection(
                storedInput: storedQuizGenerationInput,
                storedModel: storedQuizGenerationModel,
                hasDeveloperMenu: hasDeveloperMenu
            )
        }

        /// 今選んでいる指示の文の候補 (開発者メニューのあるビルドの `promptCandidateSelection`)。
        private var currentPromptCandidateSelection: (question: QuestionPromptCandidate, judgement: JudgementPromptCandidate) {
            promptCandidateSelection(
                storedQuestionPromptCandidate: storedQuestionPromptCandidate,
                storedJudgementPromptCandidate: storedJudgementPromptCandidate,
                hasDeveloperMenu: hasDeveloperMenu
            )
        }

        /// 入力 `quizGenerationInput` とモデル `quizGenerationModel` の組み合わせを選べない理由。選べる時は nil。
        /// モデルの状態をまだ読んでいない時は、使えない・画像を受け付けないとして扱う (読む前に押して、使えない組み合わせを選ばないようにするため)。
        private func unavailableReason(quizGenerationInput: QuizGenerationInput, quizGenerationModel: QuizGenerationModel) -> String? {
            quizGenerationUnavailableReason(
                quizGenerationInput: quizGenerationInput,
                quizGenerationModel: quizGenerationModel,
                isModelAvailable: quizGenerationModelStates[quizGenerationModel]?.isModelAvailable ?? false,
                acceptsImages: quizGenerationModelStates[quizGenerationModel]?.acceptsImages ?? false
            )
        }

        /// モデルごとの状態を読み直す。端末内のモデルが使えるかは、開発者メニューで偽の値を選んでいればその値、選んでいなければ実物の値にする。
        private func refreshQuizGenerationModelStates() {
            quizGenerationModelStates = Dictionary(
                uniqueKeysWithValues: QuizGenerationModel.allCases.map { quizGenerationModel in
                    (
                        quizGenerationModel,
                        quizGenerationModelState(
                            quizGenerationModel: quizGenerationModel,
                            isOnDeviceModelAvailable: isOnDeviceModelAvailable,
                            apiKey: quizModelAPIKeyStore.loadedAPIKey(quizGenerationModel: quizGenerationModel)
                        )
                    )
                }
            )
        }

        /// 端末内のモデルが使えるか。開発者メニューの「端末内のモデルが使えるか」で偽の値を選んでいればその値、選んでいなければ実物の値。
        private var isOnDeviceModelAvailable: Bool {
            guard let fakeAvailability = developerMenuFakeQuizAvailability(developerMenuQuizAvailability: quizAvailability) else {
                return SystemLanguageModel.default.isAvailable
            }
            guard case .available = fakeAvailability else {
                return false
            }
            return true
        }

        /// 選べる値 1 つの行。選んでいる値には印を付け、選べない時は理由を出して押せなくする。
        private func selectionRow(
            title: String,
            isSelected: Bool,
            unavailableReason: String?,
            accessibilityIdentifier: String,
            select: @escaping () -> Void
        ) -> some View {
            Button(action: select) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: title)
                        if let unavailableReason {
                            Text(verbatim: unavailableReason)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark")
                    }
                }
            }
            .disabled(unavailableReason != nil)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityIdentifier(accessibilityIdentifier)
        }

        /// `quizModelAPIKeyProvider` の API キーを保存しているか。API キーを使うモデルは、キーを保存している時だけ使えるため、最後に読んだモデルの状態で答える。
        private func hasSavedAPIKey(quizModelAPIKeyProvider: QuizModelAPIKeyProvider) -> Bool {
            quizGenerationModelStates.contains { quizGenerationModel, state in
                Doquiz.quizModelAPIKeyProvider(quizGenerationModel: quizGenerationModel) == quizModelAPIKeyProvider && state.isModelAvailable
            }
        }

        /// `quizModelAPIKeyProvider` の API キーの入力欄に入れている文を返す。
        private func enteredAPIKeyText(quizModelAPIKeyProvider: QuizModelAPIKeyProvider) -> String {
            // まだ何も入れていない入力欄は空で始まるため、空文字にする
            enteredAPIKeyTexts[quizModelAPIKeyProvider] ?? ""
        }

        /// `quizModelAPIKeyProvider` の API キーの入力欄・保存・削除の行と、保存しているかの行。
        @ViewBuilder
        private func apiKeyRows(quizModelAPIKeyProvider: QuizModelAPIKeyProvider) -> some View {
            SecureField(
                text: Binding(
                    get: { enteredAPIKeyText(quizModelAPIKeyProvider: quizModelAPIKeyProvider) },
                    set: { enteredAPIKeyTexts[quizModelAPIKeyProvider] = $0 }
                ),
                label: {
                    Text(verbatim: "\(quizModelAPIKeyProviderLabel(quizModelAPIKeyProvider: quizModelAPIKeyProvider)) の API キー")
                }
            )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .accessibilityIdentifier("developer_menu_api_key_field_\(quizModelAPIKeyProvider.rawValue)")
            HStack {
                Button {
                    failureDescription = developerMenuFailureDescription(operation: {
                        try quizModelAPIKeyStore.save(
                            quizModelAPIKey(enteredText: enteredAPIKeyText(quizModelAPIKeyProvider: quizModelAPIKeyProvider)),
                            quizModelAPIKeyProvider
                        )
                    })
                    enteredAPIKeyTexts[quizModelAPIKeyProvider] = nil
                    refreshQuizGenerationModelStates()
                } label: {
                    Text(verbatim: "保存する")
                }
                .buttonStyle(.borderless)
                .disabled(quizModelAPIKey(enteredText: enteredAPIKeyText(quizModelAPIKeyProvider: quizModelAPIKeyProvider)).isEmpty)
                .accessibilityIdentifier("developer_menu_save_api_key_\(quizModelAPIKeyProvider.rawValue)")
                Spacer()
                Button(role: .destructive) {
                    failureDescription = developerMenuFailureDescription(operation: {
                        try quizModelAPIKeyStore.delete(quizModelAPIKeyProvider)
                    })
                    refreshQuizGenerationModelStates()
                } label: {
                    Text(verbatim: "消す")
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("developer_menu_delete_api_key_\(quizModelAPIKeyProvider.rawValue)")
            }
            HStack {
                Text(verbatim: "\(quizModelAPIKeyProviderLabel(quizModelAPIKeyProvider: quizModelAPIKeyProvider)) のキー")
                Spacer()
                Text(verbatim: hasSavedAPIKey(quizModelAPIKeyProvider: quizModelAPIKeyProvider) ? "保存済み" : "保存していない")
                    .accessibilityIdentifier("developer_menu_api_key_state_\(quizModelAPIKeyProvider.rawValue)")
            }
        }
    }
#endif
