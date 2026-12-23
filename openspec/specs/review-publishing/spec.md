# review-publishing Specification

## Purpose

定義如何把結構化的 findings 排成留言並送回 Git 平台，讓 reviewer 不需要手動貼上，並能在不留言的情況下預覽結果。

## Requirements

### Requirement: 留言由固定範本產生
系統 SHALL 依 findings 的結構化資料以固定範本產生留言內容，產生過程 MUST NOT 再次呼叫 Claude。相同的 findings 與參數 MUST 產生相同的留言。

#### Scenario: 相同輸入產生相同留言
- **WHEN** 以同一份 findings 與相同參數產生留言兩次
- **THEN** 兩次的留言內容完全相同

### Requirement: 每項 finding 的呈現內容
留言中的每一項 finding SHALL 顯示檔案與行號、標題、說明與失敗情境；資料中沒有的欄位 MUST 省略而不是顯示空白或佔位文字。

#### Scenario: 欄位齊全的 finding
- **WHEN** 一項 finding 含有檔案、行號、標題、說明與失敗情境
- **THEN** 留言中該項顯示全部五項資訊

#### Scenario: 缺少行號與失敗情境
- **WHEN** 一項 finding 只有檔案與說明
- **THEN** 留言中該項只顯示檔案與說明，沒有空白的欄位

### Requirement: 依嚴重度分組並保留原順序
系統 SHALL 依 skill 回報的嚴重度把 findings 分成「這次變更造成的問題」、「既有問題」、「小問題」三個區塊，依此順序排列，區塊內 MUST 維持 skill 回報的順序。沒有任何項目的區塊 MUST 省略。Findings 沒有嚴重度時，MUST 不分組並依原順序列出。

#### Scenario: 含兩種嚴重度
- **WHEN** findings 依序為兩項這次變更造成的問題與一項既有問題
- **THEN** 留言先列出前兩項所屬的區塊，再列出既有問題的區塊，沒有小問題的區塊

#### Scenario: 沒有嚴重度
- **WHEN** 所有 findings 都沒有嚴重度
- **THEN** 留言不分組，依回報的順序列出

### Requirement: 沒有 findings 時的留言
當審查成功且沒有任何 findings 時，系統 SHALL 留言說明沒有發現問題。

#### Scenario: 審查沒有發現問題
- **WHEN** skill 回報空的 findings 清單
- **THEN** MR／PR 上出現一則說明沒有發現問題的留言

### Requirement: 留言附帶審查資訊
每則留言 SHALL 在結尾註明由 Claude 自動產生，並列出審查等級、模型、估算金額與被審查的 commit。估算金額 MUST 以美元顯示，並標示為依 API 定價換算的估算值。金額未知時 MUST 顯示為無法取得。

#### Scenario: 有估算金額
- **WHEN** 以 `medium` 等級與 `sonnet` 模型審查 commit `abc1234`，估算金額為 0.81 美元
- **THEN** 留言結尾包含等級 `medium`、模型 `sonnet`、約 0.81 美元的估算與 commit `abc1234`

#### Scenario: 金額未知
- **WHEN** 這次審查沒有取得估算金額
- **THEN** 留言結尾的金額顯示為無法取得，其餘資訊照常顯示

### Requirement: 留言的固定文字隨語系顯示
留言範本中的固定文字（區塊標題、欄位名稱、結尾說明）SHALL 以語系參數對應的語言顯示。系統 MUST 內建繁體中文（`zh-TW`）與英文（`en`）；其他語系的固定文字 MUST 退回英文。

#### Scenario: 語系為繁體中文
- **WHEN** 語系參數為 `zh-TW`
- **THEN** 留言的區塊標題與欄位名稱以繁體中文顯示

#### Scenario: 語系沒有內建的固定文字
- **WHEN** 語系參數為 `ja`
- **THEN** 留言的固定文字以英文顯示，findings 的內文仍為日文

### Requirement: 結果以單一留言送回 MR／PR
系統 SHALL 把產生的內容以一則留言發表在對應的 MR／PR 上。GitHub 與 GitLab（含自架）MUST 都受支援。

#### Scenario: GitLab MR
- **WHEN** Git 平台為 GitLab 且審查成功
- **THEN** 該 MR 上出現一則包含 review 內容的留言

#### Scenario: GitHub PR
- **WHEN** Git 平台為 GitHub 且審查成功
- **THEN** 該 PR 上出現一則包含 review 內容的留言

### Requirement: Dry-run 只輸出不留言
當 dry-run 開啟（`REVIEW_DRY_RUN=true`）時，系統 SHALL 把留言內容寫到標準輸出，且 MUST NOT 對 Git 平台發出任何寫入請求，也 MUST NOT 要求提供 Git 平台的留言權限。

#### Scenario: 開啟 dry-run
- **WHEN** 以 dry-run 執行
- **THEN** 留言內容出現在標準輸出，MR／PR 上沒有新留言

### Requirement: 留言失敗時回報錯誤
當 Git 平台拒絕留言請求時，系統 MUST 以非零狀態結束，輸出平台回應的錯誤內容，並把留言內容寫到標準輸出以免遺失。

#### Scenario: token 沒有留言權限
- **WHEN** Git 平台以權限不足回應留言請求
- **THEN** 系統以非零狀態結束，輸出平台的錯誤訊息與留言內容

### Requirement: Findings 的文字不會觸發平台指令
系統 MUST 在產生留言時，讓 findings 文字中位於行首、形式為平台指令的內容（例如 GitLab 的 `/approve`、`/merge`）失去作用。以三個反引號開頭與結尾的程式碼區塊，其內容 SHALL 維持原樣；無法確定各平台都視為程式碼區塊的寫法 MUST 當成一般文字處理。

#### Scenario: Finding 的說明含行首的斜線指令
- **WHEN** 某項 finding 的說明有一行以 `/approve` 開頭
- **THEN** 留言中該行不再以斜線開頭，顯示的文字不變

#### Scenario: 程式碼區塊內的斜線
- **WHEN** 某項 finding 的說明在程式碼區塊內有一行以斜線開頭
- **THEN** 該行維持原樣

#### Scenario: 不成對或形式特殊的圍欄
- **WHEN** 某項 finding 的說明以不成對、縮排、`~~~` 或四個以上反引號的圍欄包住一行 `/approve`
- **THEN** 留言中該行不再以斜線開頭

### Requirement: 留言超過平台長度上限時截斷
留言超過 Git 平台的長度上限時，系統 SHALL 截斷 findings 的內容並註明，保留結尾的審查資訊，仍發表留言，同時把完整內容寫到標準輸出。

#### Scenario: GitHub 上的大量 findings
- **WHEN** 產生的留言超過 GitHub 留言的長度上限
- **THEN** 系統發表截斷後並附有說明的留言，留言結尾仍列出等級、模型、估算金額與 commit，完整內容出現在標準輸出，且以零狀態結束
