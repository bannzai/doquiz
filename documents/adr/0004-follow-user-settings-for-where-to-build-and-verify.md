# 0004. ビルドと動作確認をどのマシンで行うかは、このリポジトリで決めず、ユーザー設定に従う

## Status

Accepted (2026-12-19)。[0001](0001-verify-on-external-machines.md) を置き換える

## Context

- 0001 (2026-11-17) は、agent が作業用の Mac でビルド・テスト・Simulator・ブラウザを動かさず、GitHub Actions・simtunnel (private の間は Devin) で確かめると決めた。理由は作業用の Mac の負荷を避けること
- owner は 2026-12-16 に、全リポジトリの決まり (ユーザー設定) として、iOS の動作確認とビルド・テストは作業用の Mac、家の予備の Mac の順に先に使うと決めた (castle の ADR 0163)。リポジトリの AGENTS.md に古い決まりが残っていた bannzai/kingram では、agent が古い方に従い、GitHub の macOS の runner を待って作業が何時間も遅れた
- owner の指示 (2026-12-19): 「各リポジトリで、ユーザー設定と違うmacOSのポリシーが書いてある場合は削除。特別な理由がある場合はそのまま」「このリポジトリでもユーザー設定を優先すること」 ( https://github.com/bannzai/castle/issues/4575 )

## Decision

- ビルド・テスト・Simulator・ブラウザをどのマシンで動かすかを、このリポジトリの文書で決めない。ユーザー設定 (`~/.claude/CLAUDE.md`、verify skill の「実行場所の判定」、ios-simulator skill の Phase 1) に従う
- AGENTS.md の「検証方法」には、このリポジトリに固有の入口 (CI の workflow・simtunnel の caller workflow とセッション名・開発者メニュー・UI テストのスクリーンショットの取り出し方) と、場所に依らない事情だけを書く
- 場所に依らない事情として次を残す
  - リポジトリが private に変わったら GitHub-hosted の macOS runner と simtunnel を使わない (private では有料のため)
  - iOS Simulator と CI で確かめられない項目 (他のアプリの画面の取り込み、端末内モデルでのクイズ生成、実際の書籍の縦書きの OCR 精度) は、差し替えられる境界にして固定の画像と偽の生成器で確かめ、実物での確認は「ユーザー作業の一覧」issue に回す
- 品質チェックの macOS アプリ (`DoquizQualityCheck`) を本物のモデルで余った Mac (bannzai-mbp-3) で動かす決まり (`documents/quality-check-macos.md`) は変えない。GitHub Actions の macOS は仮想マシンで Apple Intelligence が使えないためで、作業用の Mac で macOS アプリを動かさないこともユーザー設定と同じ

## Consequences

- ユーザー設定が実行場所を変えた時に、このリポジトリの文書を直さずに済む
- Makefile の target (`make test` 等) を agent が実行するかは、ユーザー設定の判定で決まる
