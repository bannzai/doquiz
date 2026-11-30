import Foundation

/// issue-123 の確認用の一時的な処理 (break-check ブランチだけに置き、PR には入れない)。
///
/// 起動の引数 `-issue123DelayExitOnSIGTERM <秒>` がある時は、SIGTERM を受けても止まらず、その秒数の後に終わる。
/// アプリが終わったことが XCTest に遅れて届く CI の場面を、XCTest から見て同じ形 (60 秒の時点でまだ動いている) で作るため。
private nonisolated(unsafe) var issue123SIGTERMSource: DispatchSourceSignal?

/// 起動の引数を見て、SIGTERM を受けた後に `<秒>` 待ってから終わるようにする。
func delayExitOnSIGTERMForIssue123Probe(launchArguments: [String]) {
    guard let index = launchArguments.firstIndex(of: "-issue123DelayExitOnSIGTERM"),
          launchArguments.indices.contains(index + 1),
          let seconds = Double(launchArguments[index + 1])
    else {
        return
    }
    signal(SIGTERM, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
    source.setEventHandler {
        NSLog("issue-123 probe: received SIGTERM, exiting after %.0f seconds", seconds)
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) {
            exit(0)
        }
    }
    source.resume()
    issue123SIGTERMSource = source
}
