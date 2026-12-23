# run-context Specification

## Purpose

定義工具如何辨識自己在哪一種情境下執行，並把各情境提供的資訊解析成一致的 MR／PR 內容，讓後續的審查與留言不需要知道來源差異。

## Requirements

### Requirement: 本機執行以網址指定目標
當執行時傳入一個 MR／PR 網址作為引數，系統 SHALL 以本機模式執行：從網址解析出 Git 平台、主機、專案與編號，透過平台 API 取得標題與來源、目標分支，並自行取得程式碼。使用者 MUST NOT 需要事先 clone 或掛載程式碼。

#### Scenario: GitHub PR 網址
- **WHEN** 引數為 `https://github.com/owner/repo/pull/12`
- **THEN** 系統辨識為 GitHub 上 `owner/repo` 的 PR 12，並取得其程式碼與資訊

#### Scenario: 自架 GitLab 的 MR 網址
- **WHEN** 引數為 `https://gitlab.example.com/group/sub/project/-/merge_requests/42`
- **THEN** 系統辨識為該主機上 `group/sub/project` 的 MR 42，並對該主機的 API 發出請求

#### Scenario: 無法辨識的網址
- **WHEN** 引數不是可辨識的 MR／PR 網址
- **THEN** 系統以非零狀態結束，並說明支援的網址格式

### Requirement: 自動偵測 CI 情境
未傳入網址時，系統 SHALL 依 CI 提供的環境變數辨識執行情境為 GitHub Actions、GitLab CI、Drone 或 Woodpecker。無法辨識任何情境時 MUST 以非零狀態結束，並說明用法。

#### Scenario: 在 GitLab CI 的 MR pipeline 中
- **WHEN** 在 GitLab CI 的 merge request pipeline 中執行且沒有傳入網址
- **THEN** 系統辨識為 GitLab CI 並從其環境取得 MR 資訊

#### Scenario: 在 Woodpecker 中
- **WHEN** 在 Woodpecker 的 pull request pipeline 中執行
- **THEN** 系統辨識為 Woodpecker，而不是誤判為同樣使用 `CI_` 前綴變數的 GitLab CI

#### Scenario: 不在任何已知情境
- **WHEN** 沒有傳入網址，也沒有任何已知 CI 的環境變數
- **THEN** 系統以非零狀態結束並顯示用法

### Requirement: 非 MR／PR 的事件會略過
在 CI 情境中，若本次執行不是由 MR／PR 觸發，系統 SHALL 輸出略過的說明並以零狀態結束，且 MUST NOT 呼叫 Claude 或留言。

#### Scenario: push 事件觸發
- **WHEN** 在 CI 中由一般的 push 事件觸發執行
- **THEN** 系統輸出略過的說明並以零狀態結束

#### Scenario: 被略過的事件沒有 Claude token
- **WHEN** 在 CI 中由一般的 push 事件觸發執行，且沒有設定 Claude 訂閱 token
- **THEN** 系統仍輸出略過的說明並以零狀態結束

### Requirement: 各情境解析出一致的內容
不論執行情境為何，系統 SHALL 解析出同一組內容：Git 平台、API 位址、專案識別、MR／PR 編號、標題、來源分支、目標分支與目前 commit。任何必要項目取不到時 MUST 以非零狀態結束，並指出缺少的項目與所在情境。

#### Scenario: GitHub Actions 缺少 PR 編號
- **WHEN** 在 GitHub Actions 中執行但沒有傳入 PR 編號
- **THEN** 系統以非零狀態結束，指出 GitHub Actions 情境需要哪個變數

### Requirement: 判定 Drone 與 Woodpecker 的 Git 平台
在 Drone 與 Woodpecker 情境中，系統 SHALL 依下列順序判定 Git 平台：明確指定的平台參數（`REVIEW_PLATFORM`，值為 `github` 或 `gitlab`）、CI 提供的 forge 類型、repo 主機名稱（`github.com` 或 `gitlab.com`）。皆無法判定或判定結果不是支援的平台時，MUST 以非零狀態結束。

#### Scenario: Woodpecker 提供 forge 類型
- **WHEN** 在 Woodpecker 中執行，CI 回報 forge 類型為 `gitlab`，且未指定平台參數
- **THEN** 系統以 GitLab 作為 Git 平台

#### Scenario: Drone 接自架 GitLab
- **WHEN** 在 Drone 中執行，repo 主機為自架網域，且未指定平台參數
- **THEN** 系統以非零狀態結束，說明需要設定平台參數

#### Scenario: 不支援的平台
- **WHEN** 在 Woodpecker 中執行，CI 回報 forge 類型為 `gitea`
- **THEN** 系統以非零狀態結束，說明目前只支援 GitHub 與 GitLab

### Requirement: GitLab CI 對應到 MR 所屬的專案與來源 commit
在 GitLab CI 中，系統 SHALL 以 MR 所屬的專案作為留言對象，並以 MR 來源分支的 commit 作為被審查的 commit，即使 pipeline 是在 fork 專案執行或以合併結果執行。

#### Scenario: Fork 發出的 MR
- **WHEN** pipeline 在來源的 fork 專案執行，MR 屬於目標專案
- **THEN** 系統把留言送到目標專案的該 MR

#### Scenario: 以合併結果執行的 pipeline
- **WHEN** pipeline 的 commit 是 GitLab 產生的暫時合併 commit
- **THEN** 留言標示的是 MR 來源分支的 commit
