import Foundation
import FoundationModels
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

    /// 800 文字の本文を 10 ページ読んだ時、本文を等分した 10 問のどれも、モデルが一度に受け取れる量を超えて失敗しない。
    /// 検査で捨てる割合は毎回変わるため、残る問いの数は確かめない。
    @Test func 十ページ読んでも問いごとの本文がモデルの受け取れる量に収まる() async throws {
        var quizEngine = makeOnDeviceQuizEngine()
        var returnedQuestionCount = 0
        var errors: [any Error] = []
        quizEngine.recordQuestionAttempt = { attempt in
            switch attempt {
            case .accepted, .rejected:
                returnedQuestionCount += 1
            case .failed(let error):
                errors.append(error)
            }
        }
        let pageTexts = (0..<10).map { pageIndex in
            String(sampleReadingAozoraBooks.flatMap { sampleReadingCorrectBodyPageTexts(book: $0) }.joined(separator: "\n").dropFirst(pageIndex * 800).prefix(800))
        }
        try #require(pageTexts.allSatisfy { $0.count == 800 })

        _ = try await quizEngine.makeQuestions(
            currentReadingPageTexts: pageTexts,
            previousReadingPageTexts: pageTexts,
            questionKinds: QuestionKind.allCases,
            questionGuidance: nil
        )

        #expect(returnedQuestionCount + errors.count == 10)
        #expect(returnedQuestionCount >= 2)
        #expect(
            errors.allSatisfy { error in
                if case .contextSizeExceeded = error as? LanguageModelError { false } else { true }
            },
            "\(errors)"
        )
    }

    /// 開発者メニューの「ページの画像」と「端末内のモデル」の組み合わせで、モデルがページの画像から問いを作って返す。
    @Test func 端末内のモデルがページの画像から問いを作って返す() async throws {
        let pageText = "ある日の事でございます。御釈迦様は極楽の蓮池のふちを、独りでぶらぶら御歩きになっていらっしゃいました。"
        var quizEngine = makeOnDeviceQuizEngine()
        quizEngine.quizGenerationInput = .pageImage
        quizEngine.currentReadingPageImages = [
            renderTextImage(
                text: pageText,
                isVertical: false,
                fontSize: 40,
                originInImage: CGPoint(x: 60, y: 200),
                frameSize: CGSize(width: 660, height: 1300)
            )
        ]
        var returnedQuestionTexts: [String] = []
        quizEngine.recordQuestionAttempt = { attempt in
            switch attempt {
            case .accepted(let question), .rejected(let question, _):
                returnedQuestionTexts.append(question.text)
            case .failed:
                break
            }
        }

        _ = try await quizEngine.makeQuestions(
            currentReadingPageTexts: [pageText],
            previousReadingPageTexts: [],
            questionKinds: [.written],
            questionGuidance: nil
        )

        #expect(returnedQuestionTexts.contains { !$0.isEmpty })
    }
}
