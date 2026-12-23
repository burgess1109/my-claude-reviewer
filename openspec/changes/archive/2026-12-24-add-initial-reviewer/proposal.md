# Proposal

## Why

Reviewer 目前要手動拉取 MR／PR 的分支、在本機執行 Claude Code 的 code-review skill、再把建議貼回去。MR 量增加後，這些重複步驟會不斷打斷手邊的工作。這個工具把整段流程自動化，讓開發者用自己的 Claude 訂閱，以同一個 Docker image 在本機或自己使用的 CI 上完成 review。

## What Changes

- 新增一個 Docker image，內含 Claude Code 與 review 程式。執行後會以 Claude Code 內建的 code-review skill 審查一個 MR／PR，並把結果留言回去。
- 支援五種執行情境，行為一致：
  - 本機執行：傳入 MR／PR 網址，由工具自行取得程式碼。
  - GitHub Actions、GitLab CI、Drone、Woodpecker：自動從 CI 環境取得 MR／PR 資訊。
- 支援兩個 Git 平台的留言：GitHub 與 GitLab（含自架）。
- 提供四個主要外部參數，並在呼叫 Claude 前完成驗證：
  - Claude 訂閱 token（必填）
  - 模型（預設 `sonnet`）
  - 審查等級（預設 `medium`）
  - 語系（預設 `zh-TW`）
- 留言由工具依 skill 回報的結構化 findings 以固定範本產生，並附上審查等級、模型與估算金額。
- 專案可以在自己的 `CLAUDE.md` 補充審查重點，工具本身不提供準則設定。
- 提供 dry-run：只輸出 review 內容，不留言。
- 由 repo 的 CI 自動建置並發布 image。

初版不包含：逐行留言、草稿 review、Gitea／Bitbucket 等其他 Git 平台、常駐輪詢服務、API key 或 Bedrock 認證、fork 來的 PR、自訂準則檔、`ultra` 等級的雲端審查。

## Capabilities

### New Capabilities

- `review-config`：外部參數的名稱、預設值、各情境的傳入方式與驗證規則。
- `run-context`：五種執行情境的偵測，以及把各情境的資訊解析成一致的 MR／PR 內容。
- `review-execution`：以 code-review skill 執行審查、允許的工具範圍，以及取得結構化結果。
- `review-publishing`：把 findings 排成留言並送到 GitHub 或 GitLab，以及 dry-run 行為。
- `image-distribution`：image 的內容、進入點行為、標籤與發布方式。

### Modified Capabilities

無。

## Impact

- 新專案，沒有既有程式碼受影響。
- 相依的外部系統：Claude Code CLI 及其內建的 code-review skill（訂閱 token 認證）、GitHub REST API、GitLab REST API、GitHub Container Registry。
- Image 內的工具：Claude Code、git、curl、jq、bash。
- 使用者需要自行提供 Claude 訂閱 token 與具留言權限的 Git 平台 token。
- 審查過程允許 Claude 執行 git 指令，且會讀取來源分支上的 `CLAUDE.md`。惡意的 MR／PR 內容可能影響審查結果或誘導不當的 git 操作；這個工具定位為個人輔助，此風險由使用者承擔，並於 README 說明。
- 使用者的程式碼會被送到 Claude 進行審查，審查用量計入使用者的訂閱額度。使用者需自行確認符合所屬專案與 Claude 訂閱條款的規範。
