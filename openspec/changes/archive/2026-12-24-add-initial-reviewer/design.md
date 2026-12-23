# Design

## Context

動機見 proposal.md。這是全新的 repo，沒有既有程式碼。

影響設計的限制：

- 認證只用 Claude 訂閱 token，因此必須透過 Claude Code CLI 執行。
- 審查交給 Claude Code 內建的 code-review skill，工具本身不維護審查規則。
- 定位是開發者個人輔助：token 屬於使用者本人，工具不提供任何共用或代管 token 的機制。
- 五種執行情境提供的資訊名稱與完整程度都不同，而留言的 API 取決於 Git 平台，不取決於 CI 工具。

已實測的行為（Claude Code 2.1.353，極小的 diff，`low` 等級）：

- `claude -p "/code-review low main"` 可以在非互動模式執行，約 13 到 16 秒完成。
- Skill 會自己執行 `git diff main...HEAD` 等指令取得變更，所以需要允許 git 指令。
- Findings 不在最後的文字輸出中，而是透過一個回報工具以結構化資料送出，欄位有 `file`、`line`、`severity`（`important`／`pre_existing`／`nit`）、`category`、`short_summary`、`summary`、`failure_scenario`，清單由最嚴重排到最輕微。
- 以附加的系統提示指定語言後，findings 直接以該語言產生。
- 執行結果含有以 API 定價換算的估算金額。
- `low` 等級沒有回報違反專案 `CLAUDE.md` 規則的項目，與 skill 說明中「`medium` 以上才檢查」一致。

實作階段的追加實測（`medium` 等級、`sonnet`）：

- 把目標分支當作引數傳入（`/code-review medium main`）並不可靠：這個引數是「要審查的對象」，`sonnet` 因此審查了 `main` 本身，沒有看 MR 的變更。
- 改為把 MR 的全部變更轉成待提交的變更、不傳引數讓 skill 審查「目前的 diff」，四個問題全部找到，包含違反 `CLAUDE.md` 規則的一項；約 12 秒，估算 0.13 美元。

容器內搭配真實 token 的實測（`sonnet`，小型 MR）：`low`、`medium`、`high` 都能取得結構化結果，耗時 8 到 20 秒，估算 0.03 到 0.06 美元，沒有被拒絕的工具呼叫。`xhigh`、`max` 與較大的 diff 尚未實測。

## Goals / Non-Goals

**Goals:**

- 整個流程只呼叫一次 Claude，留言的排版完全由程式決定。
- 新增 CI 工具或 Git 平台時不需要修改核心邏輯。
- 不需要真實的 Claude 與 Git 平台就能跑完整的自動化測試。
- Claude Code 升級造成的格式變動能被測試發現，而不是在使用時才出錯。

**Non-Goals:**

- 自訂審查規則、準則檔或提示詞。
- 逐行留言、草稿 review、回覆討論串。
- Gitea、Forgejo、Bitbucket、Azure DevOps。
- 常駐服務、webhook、輪詢。
- 防禦惡意的 MR／PR 內容（見風險一節）。
- 保存 review 紀錄或提供 dashboard。

## Decisions

### 1. 以 Bash 實作，搭配 git、curl、jq

工作內容是串接指令（git、claude、curl）與處理 JSON，用 bash 加 jq 最直接，image 也不需要額外的語言執行環境。

- 替代方案：Go。型別與測試較好，但要多一個建置階段，且大部分程式仍是呼叫外部指令。若之後加入逐行留言等需要較多資料處理的功能，再評估改寫。
- 以 bats-core 做測試，shellcheck 做靜態檢查。

### 2. 結構：核心、情境轉接、平台轉接、排版

```
bin/review                 進入點：解析引數、串起流程
lib/config.sh              參數讀取（含 PLUGIN_ 同義名稱）與驗證
lib/core.sh                準備目標分支、執行 skill、解析執行結果
lib/render.sh              把 findings 排成留言（範本在 lib/render.jq）
lib/context/local.sh       以下五個檔案各自把情境資訊轉成統一變數
lib/context/github-actions.sh
lib/context/gitlab-ci.sh
lib/context/drone.sh
lib/context/woodpecker.sh
lib/platform/github.sh     以下兩個檔案各自實作取得 MR／PR 資訊與留言
lib/platform/gitlab.sh
templates/zh-TW.json       留言範本的固定文字
templates/en.json
```

情境轉接只負責填入一組統一變數（`RV_PLATFORM`、`RV_API_URL`、`RV_PROJECT`、`RV_NUMBER`、`RV_TITLE`、`RV_SOURCE_BRANCH`、`RV_TARGET_BRANCH`、`RV_HEAD_SHA`）。平台轉接提供兩個函式：取得 MR／PR 資訊、發表留言。核心與排版只讀統一變數。

- 替代方案：每個「CI 工具 × Git 平台」組合各寫一份。組合數會相乘，且 Drone、Woodpecker 接 GitHub 或 GitLab 的留言邏輯與原生情境完全相同。

### 3. 情境偵測的順序

依序檢查：引數是網址 → 本機；`GITHUB_ACTIONS=true` → GitHub Actions；`GITLAB_CI=true` → GitLab CI；`CI=woodpecker` → Woodpecker；`DRONE=true` → Drone。

Woodpecker 與 GitLab CI 都使用 `CI_` 前綴的變數，所以必須用各自專屬的旗標判斷。

### 4. 執行 skill 的方式

```
claude -p "/code-review <等級>" \
  --model <模型> \
  --setting-sources user \
  --append-system-prompt "<範圍與語系指示>" \
  --allowedTools "Read,Grep,Glob,Bash(git diff:*),Bash(git log:*),Bash(git show:*),..." \
  --disallowedTools "Read(//proc/**)" \
  --json-schema '<findings 的格式>' \
  --output-format stream-json --verbose
```

- 在已取出來源分支的工作目錄中執行，專案的 `CLAUDE.md` 由 Claude Code 原生載入。
- 審查範圍由核心決定，不交給 skill 解讀：核心取得目標分支後以 `git merge-base` 算出分岔點，沒有差異就直接略過；有差異時以 `git reset --soft` 把 HEAD 暫時移到分岔點，讓 MR／PR 的全部變更成為待提交的變更，skill 不帶引數執行、審查「目前的 diff」。結束後（包含失敗時）把 HEAD 移回原位，工作目錄的檔案內容全程不變。
- 目標分支優先使用遠端的狀態（`origin/<分支>`，沒有就 fetch），只有完全取不到遠端時才使用本地分支。有些 CI 會把 PR 合併進本地的目標分支，本地分支不能當作基準。
- 工作目錄的內容由 MR／PR 的作者控制，所以只載入使用者層級的設定（`--setting-sources user`）。實測確認：不加這個旗標時，專案內 `.claude/settings.json` 的 hook 在非互動模式下會直接執行；加上後不會執行，`CLAUDE.md` 仍會載入。
- git 只開放列舉的唯讀子指令（diff、log、show、status、blame、merge-base、rev-parse、ls-files）。開放整個 git 等於開放任意指令，因為 `git -c alias.x='!指令'` 之類的寫法可以啟動其他程式。實測 `medium` 與 `high` 在這份清單下沒有任何被拒絕的指令。
- 啟動 Claude 前從環境變數移除 Git 平台 token、`PLUGIN_` 設定與名稱屬於憑證的變數，並禁止讀取 `/proc`。含 token 的 curl 標頭檔在每次請求後刪除。
- skill 除了待提交的變更，還會執行 `git diff origin/HEAD...HEAD`。MR 的目標不是預設分支時，這個範圍會帶出目標分支本身的變更，所以審查期間把 `origin/HEAD` 暫時指到分岔點（範圍因此為空），結束後還原。
- 取得目標分支時先不帶認證；失敗且有 Git 平台 token 時，以 token 再試一次，仍失敗就顯示 git 的錯誤訊息。
- 附加的指示是固定句型：說明待提交的變更就是要審查的範圍，並以通過格式驗證的語系代碼指定語言。不接受任意文字。
- 實測發現 skill 在容器內以非互動模式執行時，不一定會呼叫自己的回報工具（`ReportFindings` 在工具清單中，但結果只以文字回覆）。因此以 `--json-schema` 傳入與回報工具相同欄位的格式，Claude Code 會提供 `StructuredOutput` 工具並要求最後的結果符合格式；附加的指示說明沒有問題時輸出空清單。Schema 的欄位說明帶有語系代碼，實測 `zh-TW` 的 findings 以繁體中文產生。仍然沒有結構化結果時維持視為失敗，並印出 Claude 最後的回覆與被拒絕的工具呼叫；不把「沒有回報」當成「沒有問題」，以免把執行異常誤報為審查通過。
- 實測中 `StructuredOutput` 不需要列入允許清單即可使用；較高等級若需要子代理相關的工具，於實測後補上。

替代方案：

- 把目標分支當作引數傳入。實測發現引數會被當成審查對象而不是比較基準，行為隨模型而異，不採用。
- 自己寫提示詞並只開放唯讀工具。能阻擋指令執行，但要自行維護審查規則，也用不到 skill 的分級與驗證流程，與「把手動執行 skill 的步驟自動化」的目標不符。

### 5. 解析執行結果

輸出是逐行的 JSON 事件。核心用 jq 取出：

- 名稱為 `StructuredOutput`（由 `--json-schema` 產生）或 `ReportFindings`（skill 自己的回報工具）的工具呼叫，取其輸入中的 `findings` 陣列；若出現多次，採用最後一次。
- 結束事件中的估算金額與是否為錯誤。

兩者都沒有時視為失敗。Findings 的每個欄位都當作可能不存在來處理。

這個回報工具的格式不是公開的穩定介面，所以搭配決定 9 鎖定版本，並以錄製的真實輸出作為測試資料。

### 6. 留言由 jq 範本產生

`lib/render.sh` 以 findings 的 JSON、統一變數與 `templates/<語系>.json` 的固定文字產生 Markdown：

- 依 `severity` 分成三個區塊（`important`、`pre_existing`、`nit`），區塊內保留原順序；沒有 `severity` 時不分組。只有部分項目缺少 `severity` 或其值不在這三種之內時，這些項目放在最後的「其他」區塊，避免遺失。
- 每項顯示 `file:line`、`short_summary`、`summary`、`failure_scenario`，缺少的欄位省略。
- 結尾列出自動產生的說明、等級、模型、估算金額與 commit。
- 找不到對應語系的範本檔時使用 `en.json`。

排版不經過 Claude，所以相同輸入一定產生相同留言，也不會多耗用量。之後要做逐行留言時，可以直接使用同一份 findings 的檔案與行號。

### 7. 本機模式由容器自行 clone

使用者只傳入網址，容器用平台 token 以 HTTPS clone 到暫存目錄，取出來源分支後審查，結束時清除。

- 替代方案：掛載使用者本機的 checkout。使用者仍得先拉分支，沒有解決原本要省掉的步驟。
- 網址解析規則：路徑含 `/-/merge_requests/<n>` 視為 GitLab，其前面的部分是專案路徑（可含子群組）；路徑為 `/<owner>/<repo>/pull/<n>` 視為 GitHub。主機為 `github.com` 時 API 位址用 `https://api.github.com`，`<tenant>.ghe.com` 用 `https://api.<tenant>.ghe.com`，其他 GitHub 主機用 `https://<host>/api/v3`；GitLab 一律用 `https://<host>/api/v4`。

### 8. 參數命名與同義名稱

正式名稱為 `CLAUDE_CODE_OAUTH_TOKEN`（Claude Code 原生讀取的名稱）與 `REVIEW_*`。`lib/config.sh` 在啟動時把 `PLUGIN_*` 對應到正式名稱（正式名稱已有值時不覆蓋），之後的程式只讀正式名稱。

Token 的值不放在指令引數中，也不寫入任何輸出：`claude` 與 `git` 由環境變數取得，`curl` 由權限受限的暫存標頭檔取得。測試會檢查錯誤訊息與指令引數都不含 token。

### 9. 鎖定 Claude Code 版本

Dockerfile 以明確的版本號安裝 Claude Code。升級是一次獨立的變更：改版本號、重新錄製測試資料、跑完測試後才發布。

- 替代方案：每次建置都裝最新版。能自動取得修正，但 skill 的回報格式一旦改變，使用者會在審查時才遇到失敗。

### 10. 進入點的引數判斷

`ENTRYPOINT` 指向一個小的進入點腳本：沒有引數或第一個引數是網址時執行 `review`；否則 `exec "$@"`。GitLab CI 的 runner 會以自己的 shell 指令啟動容器，走的是最後一條路徑，之後由 `script` 呼叫 PATH 中的 `review`。這樣同一個 image 不需要在 GitLab 設定中覆寫 entrypoint。

### 11. 留言方式

- GitLab：`POST /projects/:id/merge_requests/:iid/notes`，專案識別用 URL 編碼後的路徑或數字 ID。
- GitHub：`POST /repos/:owner/:repo/issues/:number/comments`，內容用 jq 編碼成 JSON。

留言內容一律由檔案讀入，不經過 shell 字串插值。

### 12. 測試策略

測試時把假的 `claude` 與 `curl` 放在 PATH 最前面。假的 `claude` 記錄收到的引數與環境，並輸出預先準備的串流 JSON；測試資料包含從真實執行錄下的輸出，以及手寫的邊界情況（沒有 findings、沒有回報、缺少欄位、沒有金額）。每個測試建立一個暫存的 git repo 模擬來源與目標分支。

真實環境的端對端驗證另外手動進行，結果記錄在文件的驗證狀態表。

### 13. Image 與發布

基底用 `node:22-slim`，安裝 git、curl、jq、ca-certificates 與指定版本的 Claude Code，並把所有目錄設為 git 的 safe.directory（CI 掛入的工作目錄擁有者通常與容器內的使用者不同）。Dockerfile 另有一個 `test` 階段，在與正式 image 相同的環境中加上 bats 與 shellcheck。以 GitHub Actions 建置並推送到 `ghcr.io/burgess1109/my-claude-reviewer`：只在建立 `v*` 標籤時發布，同時推對應的版本號與 `latest`；主分支的推送與 PR 只跑測試。

## Risks / Trade-offs

- [MR／PR 可以夾帶 `.claude/settings.json`，用 hook 或權限設定執行任意指令] → 不載入專案層級的設定，並以測試固定這個旗標。
- [惡意的 MR／PR 內容可能誘導 Claude 讀取並外洩資訊] → 工具範圍縮到讀取與唯讀的 git 子指令，環境變數移除其他憑證。仍有殘餘風險，依專案定位由使用者承擔並於 README 說明：Claude 訂閱 token 必須留在 Claude 的環境變數中；讀取工具可以讀到容器內同一使用者可讀的檔案（例如含 CI 憑證的 `.git/config`）；模型可能把讀到的內容寫進 findings 而出現在留言中。建議只用於自己信任的專案與成員、使用權限最小的平台 token、不要用於 fork 來的 PR。
- [Findings 的文字可能照抄 MR 內容中的平台指令，以 token 擁有者的身分執行] → 排版時把程式碼區塊以外、行首的斜線指令轉義。程式碼區塊採保守認定：只有行首剛好三個反引號開頭、且之後第一個只含反引號的行剛好是 ``` 的區塊才不處理；其他形式的圍欄內容一律轉義，代價是程式碼中可能多顯示一個反斜線。
- [留言超過平台長度上限會讓留言失敗] → GitHub 的留言超過上限時截斷 findings 的部分並註明，結尾的審查資訊保留，完整內容輸出到標準輸出。
- [`CLAUDE.md` 讀自來源分支，MR 可以修改它來影響審查] → 同上，於 README 說明；審查者仍應自行判斷結果。
- [Skill 的回報格式不是公開介面，升級後可能改變] → 鎖定版本，以錄製的真實輸出做測試，升級時重新驗證。
- [`xhigh` 與 `max` 可能使用子代理或清單以外的 git 子指令，尚未驗證] → `low`、`medium` 與 `high` 已在容器內實測可用。`xhigh` 與 `max` 不在這個變更的驗證範圍內，README 標示為尚未實測；被拒絕的工具呼叫會顯示在執行紀錄中，實測後若需要補上工具權限，另開變更處理。
- [用量隨等級、模型與 diff 大小上升；容器內以 `sonnet` 實測小型 MR 時，`low` 到 `high` 約 0.03 到 0.06 美元等值，較大的模型與變更會明顯更高] → 留言附上估算金額讓使用者掌握；README 記錄各等級的實測數字；預設模型用 `sonnet`。
- [估算金額是 API 定價換算，不是訂閱的實際扣款] → 留言與文件都標示為估算值。
- [四種 CI 的變數名稱是依文件整理，Drone 與 Woodpecker 尚未實測] → GitHub Actions 與 GitLab CI 已實測；Drone 與 Woodpecker 以模擬的環境變數做自動化測試；文件標示各情境的驗證狀態。
- [部分行為只有自動化測試，沒有在真實環境驗證] → 斜線指令的轉義沒有在真實的 GitLab 上以含指令的 findings 驗證過，因此程式碼區塊採保守認定；`*.ghe.com` 的 API 位址依 GitHub 文件（REST API 的基底位址為 `https://api.SUBDOMAIN.ghe.com`）實作，沒有實際的租戶可測；自架的 GitLab 與 GitHub Enterprise Server 也未實測。README 的驗證狀態一節列出這些項目。
- [審查時 HEAD 與 `origin/HEAD` 會暫時移到分岔點；若程序被強制終止，CI 的工作目錄會停在該狀態] → 正常結束與失敗都會還原；CI 的工作目錄與本機模式的暫存 clone 都是用完即丟，影響有限。
- [CI 預設的淺層 clone 會讓分岔點算不出來] → 各範例設定都要求完整 clone，核心在取不到目標分支時給出指向該設定的錯誤訊息。
- [訂閱 token 放進 CI 變數後，能修改 CI 設定的人都能取得] → 文件說明定位是個人使用，建議只在自己掌控的 runner 與專案上啟用，並提醒使用者自行確認符合 Claude 訂閱條款。

## Open Questions

- Image 是否維持公開。公開時各 CI 不需要設定拉取帳密，image 內也沒有需要保密的內容。不影響實作，發布前決定即可。
- 是否內建更多語系的留言固定文字（例如簡體中文）。新增語系只是加一個範本檔。
