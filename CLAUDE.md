# my-claude-reviewer

以 Claude Code 的 code-review skill 審查 GitLab MR／GitHub PR 並留言的 Docker image。Bash 實作，搭配 git、curl、jq。

## 指令

- `make test`：在容器內執行 bats 測試。
- `make lint`：在容器內執行 shellcheck。
- `make build`：建置正式 image。

修改後兩者都要通過才算完成。本機不需要安裝 bats 或 shellcheck。

## 規格與開發流程

`openspec/specs/` 是行為的依據。修改前先判斷：這個修改會不會讓某條 Requirement 或 Scenario 需要新增、修改或刪除？

- 會：先走 OpenSpec 提案，再實作。包括參數、執行情境、Git 平台、留言結構、Claude 可用的工具範圍與安全措施、略過與失敗的條件、image 的進入點與發布方式。
- 不會：直接修改。包括讓行為回到規格的 bug 修正、重構、錯誤訊息文字、測試、文件、範例、CI 與相依套件維護、新增語系的範本檔。
- 修 bug 時發現規格沒寫到或寫錯：連規格一起改，開一個小的變更。

規格寫到的行為要有對應的 bats 測試。OpenSpec 的文件以繁體中文撰寫，結構標題與 SHALL／MUST 維持英文。

## 實作上的注意事項

- Image 內的 jq 是 1.6：不要用 1.7 才有的功能，`end` 等關鍵字不能當變數名稱，字串索引（`index`、`rindex`）在非 ASCII 文字上不可靠。
- Token 不可出現在指令引數、log 或留言中：`curl` 用權限受限的暫存標頭檔，`git` 用環境變數。
- 呼叫 Claude 的旗標與允許的工具清單（`lib/core.sh`）屬於安全措施，更動前要先提案。
- 取得結構化結果靠 `--json-schema`；沒有結果時視為失敗，不可當成「沒有發現問題」。
- Claude Code 的版本固定在 `Dockerfile`。升級時要以真實執行重新錄製 `tests/fixtures/real-structured.jsonl`。
- 測試用假的 `claude` 與 `curl`（`tests/bin/`），不需要真實的 token。需要真實 token 或真實平台的驗證，請使用者執行。

## Git

- 只在使用者要求時 commit；push 由使用者自己執行。
- Image 只在建立 `v*` 標籤時發布，不要自行建立標籤。
