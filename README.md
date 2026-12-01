# Type Garden for macOS

macOS 選單列桌面伴侶，將 Type Garden 與複習倒計時、Spotify 同步歌詞及微信未讀列表整合。這份程式碼對應原有的花園、城市與星空版本。

原始 Type Garden 網頁由 [Akshat Agarwal](https://x.com/art_akshat) 製作。[開啟原作](https://type-garden.vercel.app/)

## 在 Mac 上編譯

需要 macOS 12 或以上、Xcode Command Line Tools、Git 和 Python 3。把相容版本的 Type Garden 原始網頁 HTML 儲存到本機，再從本儲存庫的目錄執行以下指令。網頁有更新時，渲染補丁可能需要調整。

```sh
./build.sh /path/to/type-garden.html
open "build/Type Garden 動態歌詞花園.app"
```

原始網頁與素材由使用者在編譯時提供。預設採用本機臨時簽章。若要使用自己的憑證，可在編譯時設定 `CODE_SIGN_IDENTITY`。

## 使用

- 點 macOS 選單列的 **✿** 編輯文字、切換場景和配色、開始倒計時。
- Spotify 播放時，允許 macOS 的自動化權限即可顯示歌詞。程式會向 [LRCLIB](https://lrclib.net/) 查詢歌曲歌詞，可從選單校準時間。
- 微信預覽需啟用 macOS「輔助使用」權限。列表只在本機儲存。可用的預覽內容取決於微信及 macOS 是否提供通知內容。

`Renderer/vendor` 內的 js-yaml 隨附 MIT 授權。
