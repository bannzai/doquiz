// GitHub Actions の OIDC の ID トークンを、doquiz の Workload Identity Federation の rule (`benchmark.mjs` の `federation`) で
// Claude の API のアクセストークンに交換し、標準出力に書く (改行を付けない)。
// 品質チェックの macOS アプリが本文から Claude で問いを作る時に、環境変数 ANTHROPIC_AUTH_TOKEN で渡す
// (`.github/workflows/quality-check-corpus-claude.yml`)。アクセストークンは短い時間で切れるため、呼ぶ側は読書のまとまりごとに交換し直す。
// 冪等ではない: 呼ぶたびに新しいアクセストークンを交換する。
import { oidcFederationProvider } from "@anthropic-ai/sdk/lib/credentials/oidc-federation";
import { federation, fetchGitHubIdentityToken } from "./benchmark.mjs";

const { token } = await oidcFederationProvider({
  identityTokenProvider: fetchGitHubIdentityToken,
  ...federation,
  baseURL: "https://api.anthropic.com",
  fetch,
})();
process.stdout.write(token);
