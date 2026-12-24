# claude-code-statusline

Claude Code の下に、いつも 3 行だけ出します。

![3 行の statusline](https://github.com/user-attachments/assets/fd96760c-d9e6-4f2c-9688-fb2848a7060a)

| 行 | 見えるもの |
|---|---|
| 1 | **だれ**: プラン、モデル、版 |
| 2 | **どこ**: フォルダ、ブランチ |
| 3 | **どれだけ**: コンテキスト、金額、利用枠 |

ふだんは眺めるだけで大丈夫です。**赤くなったところだけ**見てください。

## 入れ方

macOS 専用です。

**1. ダウンロードする**

```sh
brew install jq
git clone https://github.com/ist-j-ichikawa/claude-code-statusline.git ~/src/claude-code-statusline
```

**2. `~/.claude/settings.json` に足す**

```json
{
  "statusLine": {
    "type": "command",
    "command": "/bin/bash ~/src/claude-code-statusline/statusline-command.sh",
    "refreshInterval": 30
  }
}
```

ほかの設定があれば、`"statusLine"` の部分だけを足します。やめるときは、そこを消します。

更新するとき:

```sh
git -C ~/src/claude-code-statusline pull
```

## 通信

利用枠とプラン名を出すために、5 分に 1 回 `api.anthropic.com` に問い合わせます。Keychain にある Claude Code のログイン情報を使います。ほかには送りません。

止めるには、環境変数 `CLAUDE_STATUSLINE_NO_NET=1` を設定します。

---

色がおかしいときは、24-bit カラーに対応した端末で試してください。 · [変更履歴](CHANGELOG.md) · MIT
