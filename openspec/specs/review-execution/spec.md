# review-execution Specification

## Purpose

定義如何以 Claude Code 內建的 code-review skill 審查 MR／PR 的變更，包含允許 Claude 使用的工具範圍，以及如何取得可供後續排版的結構化結果。

## Requirements

### Requirement: 以 code-review skill 審查
系統 SHALL 使用 Claude Code 內建的 code-review skill 進行審查，並以通過驗證的審查等級與模型執行。

#### Scenario: 以預設值執行
- **WHEN** 未指定等級與模型
- **THEN** 系統以 `medium` 等級與 `sonnet` 模型執行 code-review skill

#### Scenario: 指定等級與模型
- **WHEN** 審查等級為 `high`、模型為 `opus`
- **THEN** 系統以 `high` 等級與 `opus` 模型執行 code-review skill

### Requirement: 審查範圍是 MR／PR 自身的變更
系統 SHALL 以來源分支相對於目標分支的變更作為審查對象。目標分支上在分岔之後的其他變更 MUST NOT 被當成這個 MR／PR 的變更。

#### Scenario: 目標分支在分岔後有新的 commit
- **WHEN** MR 建立後目標分支又合併了其他人的變更
- **THEN** 審查對象只包含這個 MR 自身的變更

#### Scenario: 目標不是預設分支
- **WHEN** MR 的目標分支不是 repo 的預設分支，且目標分支含有預設分支沒有的變更
- **THEN** 審查對象只包含這個 MR 自身的變更，不包含目標分支相對於預設分支的變更，且審查後 repo 的 ref 回到原狀

#### Scenario: 沒有任何變更
- **WHEN** 來源分支相對於目標分支沒有差異
- **THEN** 系統輸出略過的說明並以零狀態結束，沒有呼叫 Claude 也沒有留言

#### Scenario: 取不到目標分支
- **WHEN** 工作目錄中沒有目標分支，且無法從遠端取得
- **THEN** 系統以非零狀態結束，輸出 git 回報的錯誤訊息，並說明需要完整的 clone 或可存取的遠端

#### Scenario: 遠端需要認證
- **WHEN** 工作目錄中沒有目標分支，未帶認證的取得失敗，且有 Git 平台 token
- **THEN** 系統以該 token 再次嘗試取得目標分支

### Requirement: 允許的工具範圍
系統 MUST 只允許 Claude 讀取與搜尋檔案、執行唯讀用途的 git 子指令（例如 diff、log、show），以及使用 skill 回報結果所需的工具。系統 MUST NOT 開放整個 git 指令、其他指令或修改檔案的工具，並 MUST 禁止讀取其他程序的環境變數。

#### Scenario: 執行 review
- **WHEN** 系統呼叫 Claude 進行審查
- **THEN** 允許執行的指令僅限列舉的 git 子指令，不包含推送、設定、取得遠端內容的 git 子指令，也不包含任何寫入或編輯檔案的工具

#### Scenario: 以 git 的設定選項執行其他程式
- **WHEN** Claude 嘗試執行帶有 `-c` 設定選項的 git 指令來啟動其他程式
- **THEN** 該指令不在允許的範圍內，不會被執行

### Requirement: 不載入被審查專案的 Claude 設定
系統 MUST NOT 載入被審查專案內的 Claude 設定檔（例如 `.claude/settings.json`），使 MR／PR 的內容無法透過 hook 或權限設定執行指令。

#### Scenario: MR 加入含 hook 的設定檔
- **WHEN** MR 的內容含有設定了 hook 的 `.claude/settings.json`
- **THEN** 審查過程中該 hook 沒有被執行，且允許的工具範圍不變

### Requirement: Claude 的執行環境不含其他憑證
系統 MUST 在啟動 Claude 前，從其環境變數中移除 Git 平台 token、`PLUGIN_` 設定與其他名稱屬於憑證的變數；Claude 訂閱 token 除外。

#### Scenario: 環境中有平台 token
- **WHEN** 執行環境設定了 Git 平台 token
- **THEN** Claude 的環境變數中沒有該 token，系統仍能用它留言

### Requirement: 可讀取完整專案與專案指示
系統 SHALL 讓 Claude 在已取出來源分支內容的工作目錄中執行，使其能讀取變更以外的檔案，並套用該目錄中專案自己的 `CLAUDE.md`。

#### Scenario: 專案有 CLAUDE.md
- **WHEN** 被審查專案的來源分支含有 `CLAUDE.md`
- **THEN** Claude 在審查時可以讀取並套用其中的內容

#### Scenario: 專案沒有 CLAUDE.md
- **WHEN** 被審查專案沒有 `CLAUDE.md`
- **THEN** 審查照常進行，使用 skill 的預設行為

### Requirement: Findings 以指定語系撰寫
系統 SHALL 要求 Claude 以語系參數指定的語言撰寫每一項 finding 的文字內容，程式碼識別字與檔案路徑 MUST 維持原樣。

#### Scenario: 語系為繁體中文
- **WHEN** 語系參數為 `zh-TW`
- **THEN** 送給 Claude 的指示要求以繁體中文撰寫 findings，並保留識別字與路徑

### Requirement: 取得結構化的審查結果
系統 SHALL 從執行結果中取得 skill 回報的結構化 findings 清單，每一項至少包含檔案與說明，並在有提供時包含行號、嚴重度、類別、標題與失敗情境。清單的順序 MUST 維持 skill 回報的順序。

#### Scenario: Skill 回報多項 findings
- **WHEN** skill 回報三項 findings
- **THEN** 系統取得三項結構化資料，順序與回報時相同

#### Scenario: Skill 回報沒有問題
- **WHEN** skill 回報空的 findings 清單
- **THEN** 系統視為審查成功且沒有發現問題

### Requirement: 取得用量估算
系統 SHALL 從執行結果中取得這次審查的估算金額（美元）。取不到時 MUST 視為未知並繼續，不得因此失敗。

#### Scenario: 執行結果含估算金額
- **WHEN** 執行結果回報估算金額為 0.81 美元
- **THEN** 系統記錄該金額供留言使用

#### Scenario: 執行結果沒有金額
- **WHEN** 執行結果沒有提供估算金額
- **THEN** 系統把金額視為未知，審查仍視為成功

### Requirement: 沒有結構化結果時視為失敗
當 Claude 呼叫失敗，或執行結束卻沒有任何結構化的 findings 回報時，系統 MUST 以非零狀態結束且 MUST NOT 留言。

#### Scenario: Claude 呼叫失敗
- **WHEN** Claude 以錯誤結束
- **THEN** 系統以非零狀態結束，沒有留言

#### Scenario: 沒有回報 findings
- **WHEN** Claude 正常結束，但輸出中沒有結構化的 findings 回報
- **THEN** 系統以非零狀態結束並說明無法取得審查結果，沒有留言
