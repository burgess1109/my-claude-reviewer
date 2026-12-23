# my-claude-reviewer

把「拉下 MR／PR 的分支、執行 Claude Code 的 code-review、把建議貼回去」這段流程自動化的 Docker image。用你自己的 Claude 訂閱，在本機或自己使用的 CI 上執行。

## 定位與使用前提

這是給開發者**個人**使用的 review 輔助工具，不是團隊共用的 review 機器人：

- 使用的是你自己的 Claude 訂閱 token，審查的用量計入你的訂閱額度。
- 產生的內容是輔助，採用前請自行判斷。
- 你的程式碼會被送到 Claude 進行審查。請自行確認這符合所屬專案的規範，以及 Claude 訂閱條款允許的使用方式。

## 快速開始（本機）

1. 取得 Claude 訂閱 token（效期一年，只會顯示一次）：

   ```bash
   claude setup-token
   ```

2. 準備一組 Git 平台的 access token，需要讀取 repo 與留言的權限。

3. 設定環境變數後，傳入 MR 或 PR 的網址：

   ```bash
   export CLAUDE_CODE_OAUTH_TOKEN=<上一步的 token>
   export REVIEW_PLATFORM_TOKEN=<Git 平台的 token>

   docker run --rm \
     -e CLAUDE_CODE_OAUTH_TOKEN -e REVIEW_PLATFORM_TOKEN \
     ghcr.io/burgess1109/my-claude-reviewer:latest \
     https://gitlab.com/group/project/-/merge_requests/42
   ```

容器會自行 clone 程式碼、審查，並在該 MR 留下一則留言。想先看內容而不留言，加上 `-e REVIEW_DRY_RUN=true`。

支援的網址格式：

- GitHub：`https://<host>/<owner>/<repo>/pull/<編號>`
- GitLab（含自架與子群組）：`https://<host>/<專案路徑>/-/merge_requests/<編號>`

## 參數

| 變數 | 必填 | 預設值 | 說明 |
|---|---|---|---|
| `CLAUDE_CODE_OAUTH_TOKEN` | 是 | | `claude setup-token` 產生的 token |
| `REVIEW_PLATFORM_TOKEN` | 留言時必填 | | Git 平台的 token。未設定時 GitHub 會改用 `GITHUB_TOKEN`，GitLab 會改用 `GITLAB_TOKEN` |
| `REVIEW_MODEL` | 否 | `sonnet` | `fable`、`opus`、`sonnet`、`haiku`，或完整的模型 ID（`claude-...`） |
| `REVIEW_EFFORT` | 否 | `medium` | 審查等級：`low`、`medium`、`high`、`xhigh`、`max` |
| `REVIEW_LANGUAGE` | 否 | `zh-TW` | review 內容的語系代碼，例如 `en`、`zh-CN`、`ja` |
| `REVIEW_DRY_RUN` | 否 | `false` | `true` 時只把內容輸出到標準輸出，不留言，也不需要平台 token |
| `REVIEW_PLATFORM` | 否 | | `github` 或 `gitlab`。只有 Drone、Woodpecker 無法自動判定平台時需要 |
| `REVIEW_PR_NUMBER` | 否 | | GitHub Actions 取不到 PR 編號時使用 |
| `REVIEW_CLONE_URL` | 否 | | 本機模式覆寫 clone 用的網址 |

參數不合規定時會在呼叫 Claude 之前失敗並說明原因，不會消耗用量。

Drone 與 Woodpecker 可以用 `settings` 傳入，對應的名稱是 `claude_token`、`platform_token`、`model`、`effort`、`language`、`platform`、`dry_run`。同時設定兩種名稱時，以上表的環境變數為準。

### 審查等級

審查由 Claude Code 內建的 code-review skill 執行，等級越高找得越多，用量也越高：

| 等級 | 特性 |
|---|---|
| `low` | 少量、把握度高的問題。不檢查專案的 `CLAUDE.md` 規則 |
| `medium` | 預設值。會檢查是否違反專案的 `CLAUDE.md` 規則 |
| `high`、`xhigh` | 回報更多問題，部分把握度較低 |
| `max` | 最徹底，會啟動多個子代理，用量最高 |

不支援 `ultra`（雲端審查需要手動啟動，無法自動化）。

#### 實測數字

在容器內對同一個小型 MR（兩個 Python 檔、約 110 行新增，刻意放入 14 個問題，並附上三條 `CLAUDE.md` 規則）以 `sonnet` 執行，Claude Code 2.1.353：

| 等級 | findings | 耗時 | 估算用量 | 需要額外的工具權限 |
|---|---|---|---|---|
| `low` | 4 | 8 秒 | US$0.03–0.06 | 否 |
| `medium` | 10–11 | 16 秒 | US$0.04 | 否 |
| `high` | 10–11 | 20 秒 | US$0.05 | 否 |

- 三個等級都沒有被拒絕的工具呼叫，現有的工具範圍已足夠。
- `low` 只回報把握度最高的幾項；`medium` 與 `high` 都找到全部的主要問題，並會引用 `CLAUDE.md` 的規則。在這麼小的變更上，`medium` 與 `high` 的差距落在模型每次執行的變動範圍內。
- 同一個 MR 重複執行，findings 的數量與估算用量都會略有不同。
- 數字會隨變更的大小與模型而增加，以上只代表小型變更。`xhigh` 與 `max` 尚未實測。

### 語系

Review 的內文由 Claude 以 `REVIEW_LANGUAGE` 指定的語言撰寫，任何語系代碼都可以。留言中的固定文字（區塊標題、欄位名稱）內建繁體中文（`zh-TW`）與英文（`en`），其他語系會顯示英文。

## 補充專案的審查重點

這個工具沒有自己的準則設定。要讓審查注意專案特有的規則，寫在被審查專案的 `CLAUDE.md` 即可，例如：

```md
# 審查重點
- 診斷訊息一律使用 logging，不可使用 print()。
- 資料庫查詢必須透過 repository 層。
```

`medium` 以上的等級會檢查變更是否違反這些規則。`CLAUDE.md` 讀取的是 MR／PR 來源分支上的版本。

## 留言內容

工具依 code-review 回報的結構化結果，以固定格式產生一則留言：

- 依性質分成「這次變更造成的問題」、「既有問題」、「小問題」三個區塊，區塊內依嚴重程度排序。
- 每一項列出檔案與行號、標題、說明與失敗情境。
- 沒有發現問題時，留言會說明沒有發現需要修改的地方。
- 結尾註明審查等級、模型、估算用量與被審查的 commit。
- GitHub 的留言有長度上限，超過時留言會被截斷並註明，完整內容可在執行紀錄中看到。

**估算用量**是以 API 定價換算的美元金額，用來讓你掌握這次審查消耗了多少額度。使用訂閱時不會實際被收取這筆費用。

## 在 CI 中使用

`examples/` 有各情境可直接套用的設定：

| 情境 | 範例 | 驗證狀態 |
|---|---|---|
| 本機執行 | [`examples/local.sh`](examples/local.sh) | 已實測（gitlab.com 的 MR 與 github.com 的 PR，2026-12） |
| GitHub Actions | [`examples/github-actions.yml`](examples/github-actions.yml) | 已實測（github.com 的私有 repo，2026-12） |
| GitLab CI | [`examples/gitlab-ci.yml`](examples/gitlab-ci.yml) | 已實測（gitlab.com 的代管 runner，2026-12） |
| Drone | [`examples/drone.yml`](examples/drone.yml) | 未實測 |
| Woodpecker | [`examples/woodpecker.yml`](examples/woodpecker.yml) | 未實測 |

「已實測」表示在真實環境中完成審查並成功留言。「未實測」表示該情境只通過以模擬環境變數進行的自動化測試，尚未在真實環境執行過。

下列行為只通過自動化測試，尚未在真實環境驗證：

- 自架的 GitLab 與 GitHub Enterprise Server。
- GitHub Enterprise Cloud 的 `*.ghe.com` 主機（API 位址依 GitHub 文件使用 `https://api.<tenant>.ghe.com`）。
- GitLab 上斜線指令的轉義：實測的 MR 沒有產生含行首斜線指令的 findings。
- `xhigh` 與 `max` 等級。

共同的注意事項：

- **需要完整的 clone**。工具要和目標分支比較，淺層 clone 會導致失敗，各範例都已設定。
- **只在 MR／PR 的流程中執行**。其他事件觸發時會自動略過並以成功狀態結束。
- **Drone 與 Woodpecker 的 Git 平台**：依序以 `platform` 設定、CI 回報的 forge 類型、repo 主機名稱（`github.com`、`gitlab.com`）判定。自架的 GitLab 或 GitHub Enterprise 搭配 Drone 時需要明確指定 `platform`。
- 目前只支援 GitHub 與 GitLab 的留言，不支援 Gitea、Forgejo、Bitbucket。

## 安全與風險

被審查的程式碼由 MR／PR 的作者控制，這個工具做了下列處理：

- **不載入專案內的 Claude 設定**。MR 夾帶的 `.claude/settings.json`（hook、權限設定）不會生效。`CLAUDE.md` 仍會被讀取。
- **Claude 只能讀取、搜尋，以及執行唯讀的 git 子指令**（`diff`、`log`、`show`、`status`、`blame` 等）。不能執行其他指令、修改檔案或推送。
- **Claude 的環境變數不含 Git 平台 token**。啟動 Claude 前會移除平台 token、`PLUGIN_` 設定與其他名稱屬於憑證的變數。
- **Token 不出現在指令引數、log 或留言的固定內容中**，含 token 的暫存檔在每次請求後刪除；本機模式 clone 的程式碼在結束時清除。
- **留言中的平台指令會失效**。Findings 文字裡行首的 `/approve`、`/merge` 等會被轉義，不會被 GitLab 當成指令執行。

仍然存在、需要你自行承擔的風險：

- **Claude 訂閱 token 在 Claude 的執行環境中**，這無法避免。
- **Claude 可以讀取容器內的檔案**，包含工作目錄以外的檔案。有些 CI 會把憑證寫在 `.git/config` 或其他檔案中。
- **惡意的內容可能誘導 Claude 把讀到的資訊寫進 review**，而 review 會被留言到 MR／PR。
- **`CLAUDE.md` 來自來源分支**。MR／PR 可以修改它來影響審查的結果，例如要求忽略某類問題。
- **CI 變數可被讀取**。Token 放進 CI 變數後，能修改該專案 CI 設定的人都能取得它。

建議的使用方式：

- 只用於你信任的專案與成員發出的 MR／PR，不要用於 fork 來的 PR。
- Git 平台 token 只給必要的權限（讀取 repo、留言），並設定到期日。
- 在 CI 中使用時，只在你自己掌控的 runner 與專案上啟用。
- 審查結果是輔助，重要的判斷仍應自己確認。

## 開發

需要 Docker。測試與靜態檢查都在容器內執行，本機不需要安裝 bats 或 shellcheck。

```bash
make test    # 執行測試
make lint    # 執行 shellcheck
make build   # 建置正式 image
```

測試使用假的 `claude` 與 `curl`，不需要真實的 token。`tests/fixtures/real-medium.jsonl` 與 `tests/fixtures/real-structured.jsonl` 是從真實執行錄下並去識別化的輸出。

### 開發流程

這個專案以 [OpenSpec](https://github.com/Fission-AI/OpenSpec) 管理規格：`openspec/specs/` 是目前行為的依據，進行中與已封存的變更在 `openspec/changes/`。規格描述的是使用者看得到的行為，不是程式的寫法。

判斷要不要先提案，只問一件事：這個修改會不會讓某條規格的 Requirement 或 Scenario 需要新增、修改或刪除？

需要先提案（proposal、spec、design、tasks），再實作：

- 新增或改變參數：名稱、預設值、驗證規則。
- 新增執行情境或 Git 平台。
- 留言的結構改變：分組方式、顯示的欄位、留言的方式。
- Claude 可用的工具範圍或安全措施改變，放寬或收緊都算。
- 什麼情況略過、什麼情況失敗，以及結束狀態的改變。
- Image 的進入點行為或發布方式改變。

不需要提案，直接修改：

- 修正 bug，讓行為回到規格已經寫明的樣子。
- 重構、調整錯誤訊息的文字、補測試。
- README、範例設定、註解。
- CI 與相依套件的維護。
- 新增一個語系的留言固定文字（`templates/<語系>.json`）。
- 升級 Claude Code 的版本且行為不變時，依下方的升級步驟進行。

修正 bug 時若發現規格沒寫到或寫錯，就不是單純的修正：要連規格一起改，開一個小的變更。

不論哪一種，提交前都要通過 `make test` 與 `make lint`；規格寫到的行為要有對應的測試。

### 發布 image

Image 只在建立 `v` 開頭的版本標籤時建置並發布到 `ghcr.io/burgess1109/my-claude-reviewer`，同時更新對應的版本號（例如 `1.2.0`）與 `latest`。推送到 `main` 或發 PR 只會執行測試。

```bash
git tag v1.2.0
git push origin v1.2.0
```

### 升級 Claude Code

Claude Code 的版本固定在 `Dockerfile` 的 `CLAUDE_CODE_VERSION`。Code-review 回報結果的格式不是公開的穩定介面，升級時請：

1. 修改版本號並重新建置。
2. 以新版本對一個測試 repo 實際執行一次，確認仍能取得結構化的結果，並更新 `tests/fixtures/real-structured.jsonl`。
3. 執行 `make test`。

### 目錄

```
bin/review            進入點
lib/config.sh         參數讀取與驗證
lib/core.sh           準備比較基準、執行 code-review、解析結果
lib/render.sh         產生留言內容（lib/render.jq 是範本）
lib/context/          五種執行情境的轉接
lib/platform/         GitHub 與 GitLab 的 API
templates/            留言固定文字的各語系版本
examples/             各情境的設定範例
tests/                bats 測試
openspec/             規格與變更紀錄
```
