import Foundation
import Testing

@testable import Doquiz

/// 実物の端末内のモデルで、問いの作成と答えの判定を動かすテスト。
///
/// `make test-real-reading` で動かす。iOS Simulator の端末内のモデルは Mac の Apple Intelligence を使うため、
/// CI の runner で応答するかは確かめておらず、環境変数 `DOQUIZ_RUNS_REAL_READING_TESTS` が無い時は飛ばす。
@Suite(.enabled(if: ProcessInfo.processInfo.environment["DOQUIZ_RUNS_REAL_READING_TESTS"] == "1"))
@MainActor
struct RealOnDeviceModelTests {
    /// 他のモデルに切り替わらない、端末内のモデルだけのクイズの作成と判定。
    private func makeOnDeviceQuizEngine() -> FoundationModelsQuizEngine {
        var quizEngine = FoundationModelsQuizEngine(fallbackQuizGenerationModels: [])
        quizEngine.quizGenerationModel = .onDevice
        return quizEngine
    }

    /// 青空文庫の見本の本文を先頭から 800 文字ずつに分けた、`pageCount` ページ分の本文を返す。
    private func sampleReadingPageTexts(pageCount: Int) -> [String] {
        (0..<pageCount).map { pageIndex in
            String(sampleReadingAozoraBooks.flatMap { sampleReadingCorrectBodyPageTexts(book: $0) }.joined(separator: "\n").dropFirst(pageIndex * 800).prefix(800))
        }
    }

    /// 端末内のモデルが作った問いは検査で捨てられることが多いため、採った問いの数ではなく、モデルが本文から問いを作って返したことを確かめる。
    @Test func 端末内のモデルが本文から問いを作って返す() async throws {
        var quizEngine = makeOnDeviceQuizEngine()
        var questionTexts: [String] = []
        quizEngine.recordQuestionAttempt = { attempt in
            switch attempt {
            case .accepted(let question), .rejected(let question, _):
                questionTexts.append(question.text)
            case .failed:
                break
            }
        }
        _ = try await quizEngine.makeQuestions(
            currentReadingPageTexts: [
                "ある日の事でございます。御釈迦様は極楽の蓮池のふちを、独りでぶらぶら御歩きになっていらっしゃいました。池の中に咲いている蓮の花は、みんな玉のようにまっ白で、そのまん中にある金色の蕊からは、何とも云えない好い匂が、絶間なくあたりへ溢れて居ります。極楽は丁度朝なのでございましょう。"
            ],
            previousReadingPageTexts: [],
            questionKinds: QuestionKind.allCases,
            questionGuidance: nil
        )
        #expect(questionTexts.contains { !$0.isEmpty })
    }

    /// 模範の答えと同じ答えを合っている、別の場所の答えを合っていないと判定する。
    @Test(arguments: [("極楽の蓮池のふち", true), ("地獄の血の池の底", false)])
    func 端末内のモデルが答えを判定する(answerText: String, isCorrect: Bool) async throws {
        #expect(
            try await makeOnDeviceQuizEngine().judgeWithModel(
                question: Question(
                    id: UUID(),
                    createdDateTime: Date(),
                    kind: .written,
                    text: "御釈迦様はどこを歩いていたか。",
                    choices: [],
                    modelAnswer: "極楽の蓮池のふち",
                    evidenceQuote: "御釈迦様は極楽の蓮池のふちを、独りでぶらぶら御歩きになっていらっしゃいました。",
                    readingSession: nil
                ),
                answerText: answerText
            ) == isCorrect
        )
    }

    /// 800 文字の本文を 10 ページ読むと、本文を等分した 10 問の半分以上でモデルが問いを返し、検査を通った問いが 2 問以上残る。
    /// 検査で捨てる割合とモデルの失敗は毎回変わるため、10 問の全部が返ることは確かめない
    /// (2026-12-29 に iOS 27.0 の Simulator で同じ本文を 3 回動かした実測では、10 問のうち残ったのは 3 回とも 2 問)。
    @Test func 十ページ読むと端末内のモデルが問いを返す() async throws {
        var quizEngine = makeOnDeviceQuizEngine()
        var returnedQuestionCount = 0
        quizEngine.recordQuestionAttempt = { attempt in
            switch attempt {
            case .accepted, .rejected:
                returnedQuestionCount += 1
            case .failed:
                break
            }
        }
        let pageTexts = sampleReadingPageTexts(pageCount: 10)
        try #require(pageTexts.allSatisfy { $0.count == 800 })

        #expect(
            try await quizEngine.makeQuestions(
                currentReadingPageTexts: pageTexts,
                previousReadingPageTexts: pageTexts,
                questionKinds: QuestionKind.allCases,
                questionGuidance: nil
            ).count >= 2
        )

        #expect(returnedQuestionCount >= 5)
    }

    /// 開発者メニューの「ページの画像」と「端末内のモデル」の組み合わせで、モデルがページの画像から問いを作って返す。
    /// モデルは 1 問を作り終えずに失敗することがあるため、3 ページから 3 問を頼み、1 問以上返ることを確かめる。
    @Test func 端末内のモデルがページの画像から問いを作って返す() async throws {
        let pageTexts = sampleReadingPageTexts(pageCount: 3)
        var quizEngine = makeOnDeviceQuizEngine()
        quizEngine.quizGenerationInput = .pageImage
        // 文字の大きさと枠は、800 文字の 1 ページが切れずに画像 1 枚に収まる値 (3 ページとも 35 行で全文が枠に入ることを、同じ字と枠の組版で 2026-12-29 に実測)
        quizEngine.currentReadingPageImages = pageTexts.map { pageText in
            renderTextImage(
                text: pageText,
                isVertical: false,
                fontSize: 26,
                originInImage: CGPoint(x: 60, y: 100),
                frameSize: CGSize(width: 660, height: 1400)
            )
        }
        var returnedQuestionTexts: [String] = []
        quizEngine.recordQuestionAttempt = { attempt in
            switch attempt {
            case .accepted(let question), .rejected(let question, _):
                returnedQuestionTexts.append(question.text)
            case .failed:
                break
            }
        }

        // 返った問いが検査で全部捨てられ、残りの問いを作れなかった時は error が投げられる。確かめるのは問いが返ったことだけのため、error では落とさない
        _ = try? await quizEngine.makeQuestions(
            currentReadingPageTexts: pageTexts,
            previousReadingPageTexts: [],
            questionKinds: [.written],
            questionGuidance: nil
        )

        #expect(returnedQuestionTexts.contains { !$0.isEmpty })
    }
}
