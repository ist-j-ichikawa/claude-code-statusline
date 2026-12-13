# claude-code-statusline

Claude Code の statusline を 3 行で描く bash スクリプト 1 本です。macOS 専用で、ダークテーマを前提にしています。

![3 行の statusline](https://github.com/user-attachments/assets/5cd659a7-8803-4d57-aacf-e1b9c68279eb)

## 3 行の中身

色を外すと、次のように出ます。値が無い要素は出しません。Claude Code は行を右端で切るので、左の要素ほど狭い画面でも残ります。

```
acme-web-43  Anthropic(Max)  Opus 5.5  xhigh  v2.1.346  0f3a9c2e-5b7d-4e21-9c4a-8d2f6e1b3a70
~/dev/acme-web  🌲fix-auth  merge  !1  ↑2 ↓1
⣿⣿⣦   52%  $3.46  cache 5m 19:42 miss 19:37 tools_changed +2 -1  5h:⣿⣤    31% 21:40  week:⣿⣿    40% Sat 16:00  Fable:⣿⣿⣀   44%
```

**1 行目: どのセッションか**

- `acme-web-43` は宛名（セッション間メッセージの宛先）です。名前を付けなくても自動で付きます。セッション名と同じなら出しません。
- `Anthropic(Max)` は課金先とプランです。Bedrock、Vertex、Foundry では課金先だけを出します。
- `Opus 5.5` はモデルです。最新より古い版はグレーになります。その後ろに reasoning effort と、fast モードなら `fast` が付きます。
- `v2.1.346` は Claude Code の版です。最新版より古いと赤、追いついていれば薄く出します。
- 末尾の薄い文字列は session id です。会話ログ `~/.claude/projects/<dir>/<id>.jsonl` を引く鍵で、メッセージの宛先には使えません。

**2 行目: どこを触っているか**

- パス、worktree の名前（`🌲`）、ブランチです。detached HEAD では `HEAD@1a2b3c4` を赤で出します。
- worktree の中では、パスは worktree に入る前のディレクトリになります（`/cd` で worktree の外に出ると、今のディレクトリに戻ります）。Claude Code が worktree に作ったブランチ（`worktree-fix-auth`）は `🌲` と重なるので出さず、別のブランチに切り替えると出します。
- 進行中の git 操作（`merge`、`rebase 1/2`、`am`、`cherry-pick`、`revert`、`bisect`）を赤で出します。
- `!1` は conflict のあるファイルの数、`↑2 ↓1` は upstream に対する ahead と behind です。

**3 行目: どれだけ使ったか**

- `52%` はコンテキストの使用率です。auto-compact の窓に対する値で、`/context` と同じ数になります（Claude Code 2.1.336 から）。80% 以上で黄、90% 以上で赤になります。
- `$3.46` はセッションの課金額です。API の単価で計算した額なので、サブスクリプションでは請求額ではありません。
- `cache 5m 19:42` はプロンプトキャッシュの TTL と切れる時刻です。miss の直後 5 分は `miss 19:37 tools_changed +2 -1` のように時刻と原因が付きます。放置して切れると `cold 5m` になります。
- `5h:`、`week:`、`Fable:`（モデル別）は利用枠の使用率とリセット時刻です。`week:` とモデル別は 0% なら出しません。90% 以上の枠は赤になります。

Claude Code が常に画面に出しているもの（PR の状態、セッション名、vim モード、変更行数）は重ねて出しません。

## インストール

Claude Code に次の 1 文を貼ると、下の「手順」どおりに入れてくれます。

```
https://github.com/ist-j-ichikawa/claude-code-statusline の README の「手順」に従って、この statusline をインストールして。~/.claude/settings.json のほかの設定は消さないで、最後に「確かめる」のコマンドで 3 行出ることを見せて。
```

### 手順

上から順に実行します。何度実行しても同じ結果になります。

**1. 要るものを確かめる**（macOS の `/bin/bash`、`jq`、`git`）

```sh
uname -s            # Darwin
command -v jq git   # 2 行とも出れば OK。jq が無ければ brew install jq
```

**2. 取ってくる**（別の場所に置くなら、以下の `~/src/claude-code-statusline` を読み替えます）

```sh
[ -d ~/src/claude-code-statusline ] || git clone https://github.com/ist-j-ichikawa/claude-code-statusline.git ~/src/claude-code-statusline
```

**3. settings に足す**

`statusLine` だけを書き込み、ほかの設定は残します。以前の版で入れた `subagentStatusLine` は消します。書き込む直前の内容は `settings.json.bak` に残ります。settings が JSON のオブジェクトとして読めなければ、何も変えずに止まります。

```sh
f="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
d="$HOME/src/claude-code-statusline"
[ -s "$f" ] || echo '{}' > "$f"
jq -e 'type == "object"' "$f" >/dev/null && cp "$f" "$f.bak" && jq --arg d "$d" '
  .statusLine = {"type": "command", "command": ("/bin/bash " + $d + "/statusline-command.sh"), "refreshInterval": 30}
  | del(.subagentStatusLine)
' "$f.bak" > "$f"
```

**4. 確かめる**

```sh
printf '%s' '{"model":{"id":"claude-opus-5-5","display_name":"Opus 5.5"},"workspace":{"current_dir":"'"$PWD"'"},"context_window":{"used_percentage":42}}' \
  | /bin/bash ~/src/claude-code-statusline/statusline-command.sh
```

モデル名、パス、コンテキストの 3 行が出れば動いています。Claude Code は次の描画から新しい statusline を使います。

### 更新と削除

- 更新: `git -C ~/src/claude-code-statusline pull`。settings は変わりません。
- 削除: settings から消したあと、clone したディレクトリとキャッシュ（`${TMPDIR:-/tmp}/claude-statusline-v2-<UID>/`）を手で消します。

  ```sh
  f="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
  jq 'del(.statusLine, .subagentStatusLine)' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
  ```

### おすすめの設定

- トップレベルに `"timeFormat": "24-hour"` を足すと、Claude Code とこの statusline の時刻表記が揃います。既定の `auto` は locale に従うので、`en_US` 系では Claude Code だけが 12 時間表記になります。この statusline は `timeZone` と `timeFormat` に従います。
- `refreshInterval` の単位は秒です。30 で足ります。
- vim モードを使うなら、`statusLine.hideVimModeIndicator` は付けないでください。この statusline は vim モードを出さないので、付けると `-- INSERT --` がどこにも出なくなります。

## 読むものと通信先

- **毎回読むもの**: stdin のセッションの JSON、settings の `timeZone` と `timeFormat`、Claude Code が書いた `sessions/*.json`（宛名）と `cache/changelog.md`（最新の版）、今いるリポジトリの `git status`（ロックを取らず 1 回だけ）。起動する外部コマンドは `jq` 1 個と `git` 1 個です。`timeZone` か `24-hour-utc` を設定すると `jq` が 1 個増えます。
- **5 分に 1 回、背景で取るもの**: プラン名とモデル別の枠は stdin に来ないので、Keychain の OAuth 資格情報を読み（無ければ `.credentials.json`）、`https://api.anthropic.com/api/oauth/usage` に問い合わせます。外と通信するのはここだけです。描画はこの取得を待ちません。トークンは curl に標準入力で渡し、コマンドラインにもキャッシュにも出しません。
- **キャッシュ**: 結果は `${TMPDIR:-/tmp}/claude-statusline-v2-<UID>/` に置きます。ディレクトリは持ち主だけが入れる `700` です。24 時間取れなかった値は出しません。
- Bedrock、Vertex、Foundry では Keychain も `/usage` も使いません。
- `CLAUDE_STATUSLINE_NO_NET=1` を入れると、Keychain の読みと `/usage` への問い合わせを止めます。キャッシュに残った値は読みます。

## 参考: フッターのリンクのバッジ

statusline の機能ではありません。Claude Code の `footerLinksRegexes` は、会話に出た URL を正規表現で拾ってプロンプトの下にバッジとして出します。バッジは最大 5 個で新しいものが古いものを押し出すので、GitHub の PR と issue だけを入れています。ユーザーの `~/.claude/settings.json` に書きます（project の settings では読まれません）。

<details>
<summary>実際に使っている設定</summary>

```json
{
  "footerLinksRegexes": [
    {
      "type": "regex",
      "pattern": "https://github\\.com/(?<owner>[A-Za-z0-9][A-Za-z0-9-]*)/(?<repo>[\\w.-]+)/pull/(?<num>\\d+)",
      "url": "https://github.com/{owner}/{repo}/pull/{num}",
      "label": "PR #{num}"
    },
    {
      "type": "regex",
      "pattern": "https://github\\.com/(?<owner>[A-Za-z0-9][A-Za-z0-9-]*)/(?<repo>[\\w.-]+)/issues/(?<num>\\d+)",
      "url": "https://github.com/{owner}/{repo}/issues/{num}",
      "label": "issue #{num}"
    }
  ]
}
```

</details>

## 版

`2.x` がこの README の 3 行の実装です。5 行の `1.x` は `v1.90.0` で凍結しました。変更点は [CHANGELOG.md](CHANGELOG.md) にあります。

## ライセンス

MIT
