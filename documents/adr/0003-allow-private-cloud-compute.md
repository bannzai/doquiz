# 0003. 配るビルドの問いを Private Cloud Compute と Claude で作る

## Status

Superseded by [0005](0005-use-claude-haiku-in-released-build.md)

[0002](0002-on-device-only-infrastructure.md) を置き換える。

## Context

- 0002 は、owner の 2026-11-18 の決定を「本文を端末の外に出さない」と記録し、そこから「Private Cloud Compute (PCC。Apple のサーバーで動く Apple のモデル) を使わない」と決めていた
- 2026-12-14 に owner が、この記録は間違いだと書いた。「配るビルドで本文を PCC に送ることを許すか」への答えの原文: 「許す。というか記録が間違い。Appleの外側に行かないことが大事なのであってPCCを使うことは容認しています」 ( https://github.com/bannzai/doquiz/issues/195 )
- 同じ日に owner は、外部のモデルを開発用に使うことと費用を許した。「Claude API をどこまで使うか」への答えの原文: 「開発者メニューで切り替えられるようにする。本番と同等で使えるようにする。まだモデルを決めてないのでとりあえず開発では自由に使えるようにする。費用も容認。それで各APIでどれが質が良いか。っていうバランスをとること」
- 同じ日の 15:21 に owner は、配るビルドのモデルを決めた。返信の全文: 「# 回答: doquiz の問いを作るモデル: PCC と Claude API をどこまで使うかを決める / 1. 配るビルドで、本文を Apple の PCC に送って問いを作ることを許しますか？ → 測るのを待たず、配るビルドの既定を PCC にする / 2. Claude API を、どこまで使いますか？ → 配るビルドでも Claude で問いを作る」 ( https://github.com/bannzai/doquiz/issues/195#issuecomment-7689780929 )。13:22 の発言と違う所は、この返信を正とする
- 端末内のモデルで作って利用者に出る問いは、直した後も 65.5% が悪い問いだった ( https://github.com/bannzai/doquiz/issues/195 の本文に書かれた計測。 https://github.com/bannzai/doquiz/pull/194 )。ほかのモデルと比べて選ぶ必要がある

## Decision

| 項目 | 決定 |
| --- | --- |
| 本文の行き先 (配るビルド) | Apple の PCC に渡す。Claude で問いを作る時は本文が Anthropic へ送られる (owner の 2026-12-14 15:21 の決定)。ほかの外のサーバー・サービスへは送らない |
| クイズの生成と判定 (配るビルド) | 既定を PCC にし、使えない時と上限に当たった時は端末内のモデルで行う (2026-12-16 に https://github.com/bannzai/doquiz/issues/196 で実装した。途中で失敗した時の扱いと判定のモデルは `documents/DIRECTION.md` の 2026-12-16 の行)。Claude でも問いを作る。Claude は決定は済んでいて実装がまだで、実装は別の issue で行う |
| 配るビルドで Claude を呼ぶ形 | 未決 (キーをアプリに入れない App Attest の形か、中継のサーバーか)。利用者ごとの費用の試算と上限を owner が決めてから実装する |
| PCC と Claude の使い分け (配るビルド) | 未決 |
| 外部のモデル (Claude・OpenAI・Gemini) の開発用の利用 | 開発用のビルドの開発者メニューと品質チェックの macOS アプリで自由に選べる。今の配るビルドは選択を読まず、API キーを持たない (PCC と端末内のモデルだけを使う) |
| Claude の API キーの置き場 | アプリ (開発用のビルドと品質チェックの macOS アプリを含む) に置かない。アプリは API キーを持たず App Attest で Claude を呼ぶ (bannzai/poppo と同じ形)。API キーは 1Password に置き、使うのはアプリの外の処理だけ (owner の 2026-12-14 19:59 の決定。 https://github.com/bannzai/doquiz/issues/195#issuecomment-7696515688 ) |

上の表のほかの決定 (サーバーを持たない (Claude を呼ぶ形を中継のサーバーにすると決めた時は変わる)、CloudKit で同期しない、取り込んだ画像を保存しない、認証を持たない、iCloud バックアップに本文が入ることを許す、配信、課金) と「決めていないこと」は、owner が触れていないため、0002 の表と文のまま引き継ぐ。

## Consequences

- 端末内のモデル・PCC・外部のモデルを同じ本文で比べて、Claude のモデルと PCC との使い分けを選べる
- 配るビルドで PCC を使う実装 ( https://github.com/bannzai/doquiz/issues/196 ) で、プライバシーポリシー・利用規約・読書を始める前の同意の文・読書中の画面・購入の画面・紹介のページ・App Store の説明文とスクリーンショットの「本文をサーバーに送りません」を、本文が Apple のサーバーへ送られることがあり、Apple の外へは送らないという文に直した。配るビルドで Claude を使う実装では、Anthropic へ送ることをこれらの文と App Store のプライバシーの申告に足す
- PCC と App Attest (Claude を呼ぶ形) を使うには、それぞれアプリの Bundle ID の capability・provisioning profile・entitlement のファイルの 3 つが要る。App Attest にはさらに、Claude Console で作る client ID が要る。entitlement のファイルを先に足すと、配布のビルドの署名が profile と合わなくなる恐れがあるため、capability と profile を先に直す
- 開発者が外部のモデルを選ぶと、開発者の端末の本文がそのモデルの提供元へ送られ、利用量に応じた費用がかかる
- 配るビルドで Claude を呼ぶ形とサーバーの有無を決めた時、Anthropic のほかの Apple の外へ本文を送る処理を配るビルドに足す時、CloudKit の同期を有効にする時は、owner の決定を `documents/DIRECTION.md` の「決めたこと」に書き、この ADR を置き換える新しい ADR を書く
