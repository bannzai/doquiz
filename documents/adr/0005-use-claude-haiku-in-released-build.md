# 0005. 配るビルドの問いを Claude Haiku で作る

## Status

Accepted

[0003](0003-allow-private-cloud-compute.md) を置き換える。

## Context

- 0003 は、配るビルドの既定を Private Cloud Compute (PCC) とし、Claude を呼ぶ形と、PCC と Claude の使い分けを未決にしていた
- 6 つのモデルを同じ本文で比べた結果 ( https://github.com/bannzai/doquiz/pull/260 )、悪い問いの割合は Claude Haiku 6.0%・PCC 11.5%・端末内のモデル 58.9% で、1 問あたりの費用は Claude Haiku $0.00056 だった
- 2026-12-20 に owner が、配るビルドの既定を「Claude Haiku に変える」と決めた。補足の原文は「Haikuにするか。精度悪いし。決定でよろしく」 ( https://github.com/bannzai/doquiz/issues/264 )
- 2026-12-14 に owner が、アプリは API キーを持たず App Attest で Claude を呼ぶと決めている。2026-12-17 に、利用者 1 人あたりの Claude の費用を Haiku の費用に収めると決めている (`documents/DIRECTION.md`)

## Decision

| 項目 | 決定 |
| --- | --- |
| クイズの生成と判定 (配るビルド) | Claude Haiku・PCC・端末内のモデルの順に、使えるものを使う。途中で失敗した時は、問い 1 問・判定 1 回を同じ順で作り直す。作り直すのは、Claude では本文に関わる失敗 (安全の検査・拒否・長すぎる本文・出力の形が合わない) と中止のほかの失敗、PCC では利用の上限・通信・サービスの失敗だけにする (`documents/DIRECTION.md` の 2026-12-16 と 2026-12-21 の行) |
| 配るビルドで Claude を呼ぶ形 | App Attest で端末から直接呼ぶ。中継のサーバーを持たない |
| 本文の行き先 (配るビルド) | 本文・問い・回答を Anthropic か Apple の PCC に渡す。ほかの外のサーバー・サービスへは送らない |
| 同意 | Anthropic へ送ることを書いた説明に同意するまで、端末内のモデルだけを使う。前の説明への同意は引き継がない |
| 端末内のモデルが使えない端末 | Claude も PCC も使わない。読書を始められる端末は変わらない |

外部のモデルの開発用の利用、Claude の API キーの置き場と、0003 が 0002 から引き継いだ決定 (サーバーを持たない、CloudKit で同期しない、取り込んだ画像を保存しない、認証を持たない、iCloud バックアップに本文が入ることを許す、配信、課金) は変えない。

## Consequences

- 「本文を Apple の外に送らない」とは言えなくなる。同意の説明・画面・プライバシーポリシー・利用規約・紹介のページ・App Store の説明文と、App Store のプライバシーの回答を合わせて直した
- 利用量に応じて Claude の費用がかかる
- App Attest は simulator で使えないため、実物の Claude で問いができることは実機でしか確かめられない
- 本文の送り先を足す時と、サーバーを足す時と、CloudKit の同期を有効にする時は、owner の決定を `documents/DIRECTION.md` の「決めたこと」に書き、この ADR を置き換える新しい ADR を書く
