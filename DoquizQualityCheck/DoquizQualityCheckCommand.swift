import Foundation

/// 品質チェックの macOS アプリの入口。画面を出さず、コマンドとして起動して報告を書き出す。
///
/// 使い方と bannzai-mbp-3 で動かす手順は `documents/quality-check-macos.md`。
@main
enum DoquizQualityCheckCommand {
    /// 起動の引数で品質チェックを動かし、終わったらプロセスを終える。
    static func main() async {
        #if DEBUG
            exit(await runQualityCheckCommand(arguments: Array(CommandLine.arguments.dropFirst())))
        #else
            // 共有する部品 (録画から問いまでを通しで動かす関数など) は開発用のビルドにしか無いため、Release ではビルドだけ通して動かさない。
            FileHandle.standardError.write(Data("DoquizQualityCheck は Debug の構成でビルドしてください\n".utf8))
            exit(2)
        #endif
    }
}
