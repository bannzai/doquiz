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
}
