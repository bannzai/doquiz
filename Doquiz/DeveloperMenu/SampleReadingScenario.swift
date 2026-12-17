#if DEBUG
    import Foundation

    /// 台本の 1 場面。doquiz と読書アプリの間を移る画面と、読書の画面のどこを開いているか。
    nonisolated enum SampleReadingScenarioScene: Hashable {
        /// doquiz の本の画面に似た画面。
        case doquizBook
        /// iOS の画面収録の案内に似た表示 (doquiz の本の画面の上に出る)。
        case screenRecordingPrompt
        /// ホーム画面に似た画面。
        case homeScreen
        /// 読書アプリの本の一覧に似た画面。
        case library
        /// めくる形の見た目で、`index` ページ目 (0 から数える) を開いている。
        case page(index: Int)
        /// めくる形の見た目で、`from` ページ目から `to` ページ目へめくる途中 (`progress` の割合だけめくった所) で止まっている。指で払いかけて止めた時の画面。
        case pageTurn(from: Int, to: Int, progress: Double)
        /// スクロールの形の見た目で、本文の先頭から画面の高さの `screens` 倍だけ送った所を開いている (本文の終わりより先は終わりで止まる)。
        case scroll(screens: Double)
        /// スクロールの形の見た目で、本文の終わりまで送った所を開いている。
        case scrollEnd
        /// doquiz に戻った画面に似た画面 (読書を終えた後)。
        case doquizReturn
    }

    /// 台本の場面の上に重ねる表示。
    nonisolated enum SampleReadingScenarioOverlay: String, CaseIterable, Hashable {
        /// 読書アプリのメニュー (触ると上下に出るバーと進み具合)。
        case readingAppMenu
        /// 語を長押しした時の辞書の表示。
        case dictionary
        /// 文を選んだ時のハイライトのメニュー。
        case highlightMenu
        /// iOS の集中モード (おやすみモード) の通知に似た表示。owner が実機で読んだ時に、問いが「おやすみモード」について作られた (issue #166) ため入れる。
        case focusNotification
        /// メッセージのアプリの通知に似た表示。本文に似た文 (句読点のある文・本文と同じ語) が、本文でないのに取り込まれるかを見つけるため。
        case messageNotification
        /// カレンダーの予定の通知に似た表示。
        case calendarNotification
    }

    /// 台本の 1 歩。`scene` を `overlay` を重ねて `seconds` 秒出す。
    nonisolated struct SampleReadingScenarioStep: Hashable {
        /// 出す場面。
        let scene: SampleReadingScenarioScene
        /// 場面に重ねる表示。無い時は nil。
        let overlay: SampleReadingScenarioOverlay?
        /// 出しておく秒数。
        let seconds: Double
    }

    /// 台本の読み方。録画ごとに 1 つを選ぶ。
    nonisolated enum SampleReadingScenarioBehavior: String, CaseIterable, Codable {
        /// doquiz の本の画面 → 画面収録の案内 → おやすみモードの通知が出たホーム画面 → 本の一覧 → 読む → doquiz に戻る、の読書の前後を通す。
        case journey
        /// 1 ページ 1 秒未満で続けてめくり、最後まで行ったら速く戻る (owner の「パラパラめくった」)。
        case rapidFlip
        /// 1 ページずつ落ち着いて読む。ほかの読み方と比べる基準。
        case steadyRead
        /// 2 ページ進んで 1 ページ戻る、を繰り返す。
        case backAndForth
        /// ページごとに、メニュー・辞書・ハイライト・通知のどれかを重ねる。
        case overlays
        /// ページごとに、めくりかけて途中で止めてから、めくり終える。
        case halfTurn
        /// 読む途中で、ホーム画面 (メッセージの通知つき) と doquiz に移り、本の一覧から開き直して続きを読む。
        case appSwitch
        /// スクロールの形で、速く払って先へ飛んで戻ることを混ぜて読む。
        case scrollFlick
        /// 1 ページ 1 秒を少し超える速さで、最後まで続けてめくる (owner の「パラパラめくった」に近く、1 秒未満のページとして比べる対象から外れない速さ)。
        case moderateFlip
        /// 読書の前後を通し、1 ページを数十秒かけて読み、途中で表示を重ね、別のアプリに移り、読み終えたら最初に戻って読み直す。7 ページの本で約 10 分
        /// (owner の「もっと長いやつ一個あっていい。10分くらいのやつあるだろうし」。2026-12-07)。
        case longRead

        /// 開発者メニューに出す名前。
        var displayName: String {
            switch self {
            case .journey:
                "doquiz から読んで戻る"
            case .rapidFlip:
                "速くめくる"
            case .steadyRead:
                "1 ページずつ読む"
            case .backAndForth:
                "進んで戻る"
            case .overlays:
                "メニューや通知を重ねる"
            case .halfTurn:
                "めくりかけて止める"
            case .appSwitch:
                "途中で別のアプリに移る"
            case .scrollFlick:
                "速く払って飛ぶ"
            case .moderateFlip:
                "1 秒強でめくる"
            case .longRead:
                "約 10 分かけて長く読む"
            }
        }
    }

    /// 本文のページを開いた時の歩。`overlay` を重ねて `seconds` 秒。
    /// - Parameters:
    ///   - pageIndex: 開くページの位置 (めくる形の見た目だけで使う。スクロールの形の歩は `sampleReadingScrollStops` が作る)
    ///   - seconds: 出しておく秒数
    ///   - overlay: 重ねる表示
    nonisolated private func sampleReadingPageStep(pageIndex: Int, seconds: Double, overlay: SampleReadingScenarioOverlay? = nil) -> SampleReadingScenarioStep {
        SampleReadingScenarioStep(scene: .page(index: pageIndex), overlay: overlay, seconds: seconds)
    }

    /// スクロールの形で、本文の先頭から終わりまでを止まりながら送る歩。止まる所は画面の高さの 0.45 倍ずつで、どの行も止まった画面のどれかに入る
    /// (送る量が画面の半分より少なければ、隣の止まった画面が重なるため)。本文の終わりより先の止まる所は、再生する時に飛ばす (`SampleReadingAppLookView`)。
    /// 10 画面分まで用意するのは、見本の本が 14pt の字で 1 画面の何倍になっても終わりまで届くようにするため (最も長いビジネス書が 20pt の字で約 4 画面)。
    /// - Parameters:
    ///   - seconds: 止まる秒数
    ///   - overlays: 止まる所ごとに重ねる表示 (前から順に、止まる所の 2 つ目から使う)。重ねる時は、重ねない画面を `seconds` 秒出してから、重ねた画面を同じ秒数出す
    nonisolated private func sampleReadingScrollStops(seconds: Double, overlays: [SampleReadingScenarioOverlay] = []) -> [SampleReadingScenarioStep] {
        (0...22).flatMap { stopIndex -> [SampleReadingScenarioStep] in
            let scene = SampleReadingScenarioScene.scroll(screens: Double(stopIndex) * 0.45)
            let plainStep = SampleReadingScenarioStep(scene: scene, overlay: nil, seconds: stopIndex == 0 ? 4 : seconds)
            guard stopIndex >= 1, stopIndex <= overlays.count else {
                return [plainStep]
            }
            return [plainStep, SampleReadingScenarioStep(scene: scene, overlay: overlays[stopIndex - 1], seconds: seconds)]
        } + [SampleReadingScenarioStep(scene: .scrollEnd, overlay: nil, seconds: 4)]
    }

    /// スクロールの形で、止まる所 1 つに止まる秒数。
    ///
    /// 1.5 秒にしたのは、取り込みが 1 秒ごとに画面を取り出す (`readingPauseAfterEachImage`) ため、スクロールの動き (0.35 秒) が終わった後に
    /// 1 秒以上止まり (1.5 - 0.35 = 1.15)、止まる所ごとに落ち着いた画面が 1 枚は取り込まれるようにするため。
    nonisolated let sampleReadingScrollStopSeconds = 1.5

    /// 読書の前の画面 (doquiz の本の画面 → 画面収録の案内 → おやすみモードの通知が出たホーム画面 → 本の一覧) の歩。
    /// 台本の画面は録画が始まった合図を受けてから再生する (`SampleReadingAppLookView`) ため、録画の遅れ (0.6〜10.2 秒。run 47541867721) はここでは吸収しない。
    /// 最初の歩を 4 秒にするのは、録画を正解と比べるテストが最初に取り出す画面 (1 秒ごと) に、最初の場面が落ち着いた画面で入るようにし、
    /// 合図が来ずに待ちの上限 (`sampleReadingRecordingStartedTimeout`) で始めた時にも数秒は残すため。
    /// 画面収録の案内・ホーム画面・本の一覧の 3 秒は、1 秒ごとに取り出す画面に、場面が切り替わる動きの後の落ち着いた画面が 2 枚は入る長さ。
    nonisolated private let sampleReadingBeforeReadingSteps = [
        SampleReadingScenarioStep(scene: .doquizBook, overlay: nil, seconds: 4),
        SampleReadingScenarioStep(scene: .screenRecordingPrompt, overlay: nil, seconds: 3),
        SampleReadingScenarioStep(scene: .homeScreen, overlay: .focusNotification, seconds: 3),
        SampleReadingScenarioStep(scene: .library, overlay: nil, seconds: 3),
    ]

    /// 本文のページが `pageCount` ページある本を、`layout` の並べ方で `behavior` の読み方で読む台本の歩。読む順。
    ///
    /// 最初の歩と最後の歩は 4 秒以上にする。最初は最初の場面が落ち着いた画面を録画の最初に入れるため (`sampleReadingBeforeReadingSteps`)、
    /// 最後は終わりの合図 (最後の歩の後に書く) の前に、最後の画面が落ち着いたフレームを録画に入れるため。
    /// 1 秒未満の歩 (0.4 秒) は、取り込みが 1 秒ごとに画面を取り出す (`readingPauseAfterEachImage`) 間に 2 回以上めくる速さ。
    /// スクロールの形は、どの読み方でも本文の終わりまでを止まりながら送り (`sampleReadingScrollStops`)、読み方に応じた動きを足す。
    /// めくる形にしか無い読み方 (めくりかけて止める・約 10 分かけて長く読む) をスクロールの形で選んだ時と、スクロールの形にしか無い読み方をめくる形で選んだ時は、1 ページずつ読む台本にする。
    nonisolated func sampleReadingScenarioSteps(layout: SampleReadingAppLayout, pageCount: Int, behavior: SampleReadingScenarioBehavior) -> [SampleReadingScenarioStep] {
        let lastPageIndex = pageCount - 1
        if layout == .scrolling {
            switch behavior {
            case .journey:
                return sampleReadingBeforeReadingSteps + sampleReadingScrollStops(seconds: sampleReadingScrollStopSeconds)
                    + [SampleReadingScenarioStep(scene: .doquizReturn, overlay: nil, seconds: 4)]
            case .overlays:
                return sampleReadingScrollStops(seconds: sampleReadingScrollStopSeconds, overlays: SampleReadingScenarioOverlay.allCases)
            case .scrollFlick, .rapidFlip:
                // 止まる所の間に、0.4 秒だけ先へ飛んで戻る歩を挟む (速く払って行き過ぎ、読まずに戻る動き)。
                // 3 つごとにするのは、飛ぶ歩の間に止まる所を 2 つ挟み、飛んだ後に読み直す画面を録画に入れるため。
                // 1.6 画面先にするのは、止まる所 (0.45 画面ずつ) を 3 つ以上越え、飛んだ先の画面が前後の止まる所の画面と重ならないようにするため
                // (1.6 - 0.45 × 2 = 0.7 で、画面の半分より多くずれる)
                return sampleReadingScrollStops(seconds: sampleReadingScrollStopSeconds).enumerated().flatMap { stepIndex, step -> [SampleReadingScenarioStep] in
                    guard case .scroll(let screens) = step.scene, stepIndex % 3 == 1 else {
                        return [step]
                    }
                    return [SampleReadingScenarioStep(scene: .scroll(screens: screens + 1.6), overlay: nil, seconds: 0.4), step]
                }
            case .appSwitch:
                return sampleReadingScrollStops(seconds: sampleReadingScrollStopSeconds).enumerated().flatMap { stepIndex, step -> [SampleReadingScenarioStep] in
                    stepIndex == 3
                        ? [
                            SampleReadingScenarioStep(scene: .homeScreen, overlay: .messageNotification, seconds: 2.5),
                            SampleReadingScenarioStep(scene: .doquizBook, overlay: nil, seconds: 2),
                            SampleReadingScenarioStep(scene: .library, overlay: .calendarNotification, seconds: 2),
                            step,
                        ]
                        : [step]
                }
            case .steadyRead, .backAndForth, .halfTurn, .moderateFlip, .longRead:
                return sampleReadingScrollStops(seconds: sampleReadingScrollStopSeconds)
            }
        }
        switch behavior {
        case .journey:
            // 2 秒は、1 秒ごとに取り出す画面にページが落ち着いた画面が 1 枚は入る長さ (めくる動き 0.35 秒の後に 1.65 秒止まる) のうち、読書の前後を含む台本を短くするための短い方
            return sampleReadingBeforeReadingSteps
                + (0...lastPageIndex).map { sampleReadingPageStep(pageIndex: $0, seconds: 2, overlay: $0 == 2 ? .focusNotification : nil) }
                + [SampleReadingScenarioStep(scene: .doquizReturn, overlay: nil, seconds: 4)]
        case .rapidFlip:
            // 最初のページを開いた後、最後まで 0.4 秒ずつめくり、最後のページで 3 秒止まってから 2 ページ目まで 0.4 秒ずつ戻る
            return [sampleReadingPageStep(pageIndex: 0, seconds: 4)]
                + (1..<lastPageIndex).map { sampleReadingPageStep(pageIndex: $0, seconds: 0.4) }
                + [sampleReadingPageStep(pageIndex: lastPageIndex, seconds: 3)]
                + (2..<lastPageIndex).reversed().map { sampleReadingPageStep(pageIndex: $0, seconds: 0.4) }
                + [sampleReadingPageStep(pageIndex: 1, seconds: 4)]
        case .steadyRead, .scrollFlick:
            // 2.5 秒は、ほかの読み方と比べる基準として、1 秒ごとに取り出す画面にページが落ち着いた画面が 2 枚は入る長さ (めくる動き 0.35 秒の後に 2.15 秒止まる)
            return (0...lastPageIndex).map { sampleReadingPageStep(pageIndex: $0, seconds: $0 == 0 || $0 == lastPageIndex ? 4 : 2.5) }
        case .moderateFlip:
            // 1.4 秒は、めくる動き (0.35 秒) が終わった後に 1 秒以上止まり (1.4 - 0.35 = 1.05)、1 秒ごとに取り出す画面 (`readingPauseAfterEachImage`) に
            // 止まったページが 1 枚は入る速さのうち、いちばん速いもの (それより速いと、取り出す時点によってはページが動いている間の画面しか入らない)
            return (0...lastPageIndex).map { sampleReadingPageStep(pageIndex: $0, seconds: $0 == 0 || $0 == lastPageIndex ? 4 : 1.4) }
        case .backAndForth:
            // 1.2 秒は、1 秒ごとに取り出す画面に 1 枚は入るが、めくる動き (0.35 秒) の途中の画面も混ざる長さ
            let pageIndices = [0] + (1...lastPageIndex).flatMap { $0 >= 2 ? [$0, $0 - 1, $0] : [$0] }
            return pageIndices.enumerated().map { stepIndex, pageIndex in
                sampleReadingPageStep(pageIndex: pageIndex, seconds: stepIndex == 0 || stepIndex == pageIndices.count - 1 ? 4 : 1.2)
            }
        case .overlays:
            return [sampleReadingPageStep(pageIndex: 0, seconds: 4)]
                + (1...lastPageIndex).flatMap { pageIndex in
                    [
                        sampleReadingPageStep(pageIndex: pageIndex, seconds: 1),
                        sampleReadingPageStep(
                            pageIndex: pageIndex,
                            seconds: pageIndex == lastPageIndex ? 4 : 2,
                            overlay: SampleReadingScenarioOverlay.allCases[(pageIndex - 1) % SampleReadingScenarioOverlay.allCases.count]
                        ),
                    ]
                }
        case .halfTurn:
            return [sampleReadingPageStep(pageIndex: 0, seconds: 4)]
                + (1...lastPageIndex).flatMap { pageIndex in
                    [
                        // めくりかけの割合を 0.3 と 0.6 で交互に変えるのは、前のページが多く見える画面と次のページが多く見える画面の両方を入れるため
                        SampleReadingScenarioStep(
                            scene: .pageTurn(from: pageIndex - 1, to: pageIndex, progress: pageIndex % 2 == 1 ? 0.3 : 0.6), overlay: nil, seconds: 1.5
                        ),
                        sampleReadingPageStep(pageIndex: pageIndex, seconds: pageIndex == lastPageIndex ? 4 : 1.5),
                    ]
                }
        case .appSwitch:
            return [
                sampleReadingPageStep(pageIndex: 0, seconds: 4),
                sampleReadingPageStep(pageIndex: 1, seconds: 2),
                SampleReadingScenarioStep(scene: .homeScreen, overlay: .messageNotification, seconds: 2.5),
                sampleReadingPageStep(pageIndex: 1, seconds: 2),
                sampleReadingPageStep(pageIndex: 2, seconds: 2),
                SampleReadingScenarioStep(scene: .doquizBook, overlay: nil, seconds: 2),
                SampleReadingScenarioStep(scene: .library, overlay: .calendarNotification, seconds: 2),
            ]
                + (2...lastPageIndex).map { sampleReadingPageStep(pageIndex: $0, seconds: $0 == lastPageIndex ? 4 : 2) }
        case .longRead:
            // 1 回目は 1 ページ 45 秒 (読む 30 秒・表示を重ねて 5 秒・続きを読む 10 秒)、読み直しは 1 ページ 35 秒。
            // 7 ページの本で、読書の前 13 秒 + 45 × 7 + 別のアプリ 23 秒 + 戻る 0.4 × 6 + 35 × 7 + doquiz に戻る 4 秒 = 約 602 秒になり、owner の言う約 10 分になる長さ。
            // 別のアプリに移る歩の 8 秒・5 秒は、短い台本 (`.appSwitch` の 2〜2.5 秒) より長く別の画面にとどまり、取り込みが別の画面を何枚も続けて受け取る長さ。
            return sampleReadingBeforeReadingSteps
                + (0...lastPageIndex).flatMap { pageIndex -> [SampleReadingScenarioStep] in
                    [
                        sampleReadingPageStep(pageIndex: pageIndex, seconds: 30),
                        sampleReadingPageStep(
                            pageIndex: pageIndex, seconds: 5,
                            overlay: SampleReadingScenarioOverlay.allCases[pageIndex % SampleReadingScenarioOverlay.allCases.count]
                        ),
                        sampleReadingPageStep(pageIndex: pageIndex, seconds: 10),
                    ]
                        + (pageIndex == lastPageIndex / 2
                            ? [
                                SampleReadingScenarioStep(scene: .homeScreen, overlay: .messageNotification, seconds: 8),
                                sampleReadingPageStep(pageIndex: pageIndex, seconds: 5),
                                SampleReadingScenarioStep(scene: .doquizBook, overlay: nil, seconds: 5),
                                SampleReadingScenarioStep(scene: .library, overlay: .calendarNotification, seconds: 5),
                            ]
                            : [])
                }
                + (0..<lastPageIndex).reversed().map { sampleReadingPageStep(pageIndex: $0, seconds: 0.4) }
                + (0...lastPageIndex).map { sampleReadingPageStep(pageIndex: $0, seconds: 35) }
                + [SampleReadingScenarioStep(scene: .doquizReturn, overlay: nil, seconds: 4)]
        }
    }

    /// 台本を再生する時に、スクロールの歩 `step` を飛ばすかを返す。
    ///
    /// 飛ばすのは、前の歩で既に本文の終わりまで送っていて (`hasReachedScrollEnd`)、その先 (画面の高さ `screenHeight` の倍数として送る量が、
    /// 送れる量の最大 `maxScrollOffset` 以上) を指す、重ねる表示の無い歩。本文の長さが見た目の文字の大きさで変わり、台本は長い本文に合わせて止まる所を
    /// 用意しているため、短い本文では同じ終わりの画面が続く。重ねる表示のある歩は飛ばさない (本文の短い本でも、通知やメニューが本文の終わりに重なった
    /// 画面を録画に入れるため。run 47520495316 の技術書の録画は、本文が 1 画面と少しで、表示を重ねる歩が全部飛んだ)。スクロールでない歩は飛ばさない。
    nonisolated func sampleReadingScenarioSkipsScrollStep(
        step: SampleReadingScenarioStep, hasReachedScrollEnd: Bool, screenHeight: CGFloat, maxScrollOffset: CGFloat
    ) -> Bool {
        guard case .scroll(let screens) = step.scene, step.overlay == nil, hasReachedScrollEnd else {
            return false
        }
        return screens * screenHeight >= maxScrollOffset
    }

    /// 録画 1 本の台本。見た目・本・読み方の組。
    nonisolated struct SampleReadingScenarioRecording: Hashable {
        /// 見た目。
        let look: SampleReadingAppLook
        /// 読む本。
        let book: SampleReadingBook
        /// 読み方。
        let behavior: SampleReadingScenarioBehavior

        /// 録画のファイルの名前の、本の名前の所に入れる文字列。録画の workflow が、合図のログの末尾の語からファイルの名前を作るため、空白を含めない。
        /// 既存の見本の本の録画 (`sampleReadingRecordingFileName`) と見分けるため「scenario-」で始める。
        var recordingName: String {
            "scenario-\(behavior.rawValue)-\(book.id)-\(look.id)"
        }

        /// 開発者メニューに出す名前。
        var displayName: String {
            "\(behavior.displayName) / \(book.title) / \(look.displayName)"
        }

        /// 台本の歩。
        var steps: [SampleReadingScenarioStep] {
            sampleReadingScenarioSteps(layout: look.layout, pageCount: book.bodyPageMarkups.count, behavior: behavior)
        }
    }

    /// 録画する台本の一覧。録画の workflow が、この順に録画する。
    ///
    /// どの並べ方にも、読書の前後を通す読み方と速くめくる (スクロールでは速く払う) 読み方を入れ、どの見た目 (`sampleReadingAppLooks`) も 1 回以上、
    /// どの読み方も 1 回以上、どちらの本も各並べ方で 1 回以上使う。
    /// 後ろの 6 本は、原因を 1 つに決めるための組 (読書の前後を通す録画と同じ本・同じ見た目を 1 ページずつ読む基準の録画 3 本)、
    /// 1 秒強でめくる録画 2 本、縦書きで別のアプリに移る録画 1 本 (判断役 (Fable) の提案を owner が採った。2026-12-06)。
    /// 最後の 1 本は、横書きで横にめくる見た目のビジネス書を約 10 分かけて長く読む録画 (owner の指摘。2026-12-07)。
    nonisolated let sampleReadingScenarioRecordings: [SampleReadingScenarioRecording] = [
        (0, sampleReadingBusinessBook, SampleReadingScenarioBehavior.journey),
        (1, sampleReadingBusinessBook, .rapidFlip),
        (2, sampleReadingBusinessBook, .steadyRead),
        (3, sampleReadingTechnicalBook, .backAndForth),
        (4, sampleReadingBusinessBook, .overlays),
        (1, sampleReadingTechnicalBook, .halfTurn),
        (0, sampleReadingTechnicalBook, .appSwitch),
        (2, sampleReadingTechnicalBook, .rapidFlip),
        (5, sampleReadingBusinessBook, .journey),
        (6, sampleReadingTechnicalBook, .steadyRead),
        (7, sampleReadingBusinessBook, .scrollFlick),
        (8, sampleReadingTechnicalBook, .overlays),
        (5, sampleReadingTechnicalBook, .appSwitch),
        (9, sampleReadingBusinessBook, .journey),
        (10, sampleReadingBusinessBook, .rapidFlip),
        (11, sampleReadingBusinessBook, .backAndForth),
        (12, sampleReadingTechnicalBook, .overlays),
        (9, sampleReadingBusinessBook, .halfTurn),
        (10, sampleReadingTechnicalBook, .steadyRead),
        (9, sampleReadingBusinessBook, .steadyRead),
        (10, sampleReadingBusinessBook, .steadyRead),
        (5, sampleReadingBusinessBook, .steadyRead),
        (0, sampleReadingBusinessBook, .moderateFlip),
        (9, sampleReadingBusinessBook, .moderateFlip),
        (11, sampleReadingBusinessBook, .appSwitch),
        (0, sampleReadingBusinessBook, .longRead),
    ].map { SampleReadingScenarioRecording(look: sampleReadingAppLooks[$0.0], book: $0.1, behavior: $0.2) }

    /// 本文のページを開いていた秒数の下限。これより短くしか開かなかったページは、取り込まれなくてもよいページとして、合わない所に数えない。
    ///
    /// 1 秒にしたのは、取り込みが 1 秒に 1 回の画面だけを本文の抽出に渡す (`readingPauseAfterEachImage`) ため、
    /// それより短く開いたページは取り込まれるかが画面を取り出す時点で決まり、取り込めないことを誤りと決められないため。
    nonisolated let sampleReadingScenarioBriefPageSeconds = 1.0

    /// 台本の歩 `steps` で、続けて開いていた秒数の最も長いものが `sampleReadingScenarioBriefPageSeconds` 未満のページの位置。
    /// 同じページを開いた歩が続く時 (重ねた表示の切り替わり) は、秒数を足して 1 つの続きとみなす。ページでない歩 (めくりかけて止めた歩・別のアプリの画面) を挟むと続きを切り、
    /// めくりかけの歩は、どちらのページを開いた時間にも数えない。
    nonisolated func sampleReadingScenarioBriefPageIndices(steps: [SampleReadingScenarioStep]) -> Set<Int> {
        var longestSeconds: [Int: Double] = [:]
        var previousPageIndex: Int?
        var continuousSeconds = 0.0
        for step in steps {
            guard case .page(let pageIndex) = step.scene else {
                previousPageIndex = nil
                continue
            }
            continuousSeconds = pageIndex == previousPageIndex ? continuousSeconds + step.seconds : step.seconds
            longestSeconds[pageIndex] = max(longestSeconds[pageIndex] ?? 0, continuousSeconds)
            previousPageIndex = pageIndex
        }
        return Set(longestSeconds.filter { $0.value < sampleReadingScenarioBriefPageSeconds }.keys)
    }

    /// 台本の歩 `steps` で開いた本文のページの位置。スクロールの形の歩は本文の全部を送るため、`pageCount` ページの全部。
    nonisolated func sampleReadingScenarioOpenedPageIndices(steps: [SampleReadingScenarioStep], pageCount: Int) -> Set<Int> {
        steps.contains { $0.scene == .scrollEnd }
            ? Set(0..<pageCount)
            : Set(
                steps.compactMap { step in
                    if case .page(let pageIndex) = step.scene { return pageIndex }
                    return nil
                })
    }
#endif
