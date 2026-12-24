# claude-code-statusline

Claude Code の statusline を 3 行で出します。macOS 専用で、24-bit カラーの端末向けです。

![3 行の statusline](https://github.com/user-attachments/assets/fd96760c-d9e6-4f2c-9688-fb2848a7060a)

1. **どのセッションか**: プラン、モデル、effort、Claude Code の版、session id
2. **どこを触っているか**: パス、ブランチ、進行中の git 操作
3. **どれだけ使ったか**: コンテキスト、金額、キャッシュの期限、利用枠

赤くなったら、残りが少ないか、対応が要る合図です。

## インストール

`jq` が要ります（`brew install jq`）。ターミナルに貼ってください。

```sh
d=~/src/claude-code-statusline
f="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
[ -d "$d" ] || git clone https://github.com/ist-j-ichikawa/claude-code-statusline.git "$d"
[ -s "$f" ] || echo '{}' > "$f"
jq -e 'type == "object"' "$f" >/dev/null && cp "$f" "$f.bak" &&
  jq --arg c "/bin/bash $d/statusline-command.sh" \
    '.statusLine = {type: "command", command: $c, refreshInterval: 30}' "$f.bak" > "$f"
```

ほかの設定は残り、元の内容は `settings.json.bak` に入ります。

- **更新**: `git -C ~/src/claude-code-statusline pull`
- **削除**: `settings.json` の `statusLine` を消す

## 通信

プラン名と利用枠を出すために、Keychain にある Claude Code の認証情報を読み、5 分に 1 回 `api.anthropic.com` に問い合わせます。ほかの通信はしません。止めるには `CLAUDE_STATUSLINE_NO_NET=1` を設定します。

---

[変更履歴](CHANGELOG.md) · MIT
