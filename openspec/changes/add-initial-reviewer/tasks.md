# Tasks

## 1. 專案骨架與測試環境

- [x] 1.1 建立目錄結構（`bin/`、`lib/`、`lib/context/`、`lib/platform/`、`templates/`、`tests/`、`examples/`）與 `.gitignore`（含 `.idea/`），以 `ls` 確認結構與 design.md 一致
- [x] 1.2 加入 bats-core 測試設定與 `Makefile`（`make test`、`make lint`），以一個空的範例測試確認 `make test` 可執行並通過
- [x] 1.3 建立測試輔助工具：假的 `curl`（記錄引數與送出的內容）、假的 `claude`（記錄引數與環境，輸出指定的串流 JSON 檔）、建立含來源與目標分支的暫存 git repo 的函式；以輔助工具自身的測試確認記錄內容正確
- [x] 1.4 以真實的 Claude Code 對一個小型測試 repo 執行一次 code-review skill，把串流 JSON 輸出存成測試資料（移除任何機密）；另外手寫四份邊界資料：沒有 findings、沒有回報、findings 缺少選填欄位、沒有估算金額；確認每份資料都是有效的逐行 JSON

## 2. 參數設定（review-config）

- [x] 2.1 實作 `lib/config.sh`：讀取正式名稱、把 `PLUGIN_*` 對應到正式名稱且不覆蓋既有值、套用預設值（`sonnet`、`medium`、`zh-TW`）；以測試涵蓋「只用 plugin 設定」與「兩種名稱同時存在」兩個情境
- [x] 2.2 實作 Claude token 必填檢查與模型驗證；以測試確認缺少 token 與 `gpt-4` 都以非零狀態結束且沒有呼叫假的 `claude`，`claude-opus-5-5` 與未指定模型則通過
- [x] 2.3 實作審查等級驗證；以測試確認五個有效等級都通過，`ultra` 與任意字串被拒絕並列出可接受的值
- [x] 2.4 實作語系驗證；以測試確認 `en`、`zh-TW`、`pt-BR` 通過，含空白或非語系代碼格式的文字被拒絕
- [x] 2.5 實作 Git 平台 token 的來源順序（`REVIEW_PLATFORM_TOKEN`、`GITHUB_TOKEN`／`GITLAB_TOKEN`）；以測試涵蓋退回使用平台變數與取不到 token 的情境
- [x] 2.6 加入「錯誤訊息不含 token」的測試：以特徵字串當 token，讓各種參數錯誤發生，確認輸出不含該字串

## 3. 審查核心（review-execution）

- [x] 3.1 實作 `lib/core.sh` 的目標分支準備（優先使用遠端狀態，沒有時嘗試 fetch）、分岔點計算與無變更檢查；以測試確認無變更時以零狀態略過且沒有呼叫假的 `claude`，取不到目標分支時以非零狀態結束並提示需要完整 clone
- [x] 3.2 實作 skill 的呼叫：把 MR 的變更轉成待提交的變更後執行，結束時還原；以測試檢查假 `claude` 收到的引數（提示為 `/code-review <等級>`、指定的模型、語系指示含語系代碼、允許的工具為讀取搜尋與 git 指令且不含寫入工具）、執行時看到的是 MR 的變更、成功與失敗後 HEAD 都回到原位
- [x] 3.3 實作執行結果解析：取出最後一次回報的 findings 與估算金額；以錄製的真實輸出與「缺少選填欄位」、「沒有估算金額」兩份資料測試，確認 findings 數量、順序與金額正確
- [x] 3.4 實作失敗處理；以測試確認假 `claude` 以錯誤結束、以及「沒有回報」的資料，都以非零狀態結束且假 `curl` 沒有被呼叫；「沒有 findings」的資料則視為成功

## 4. 留言排版（review-publishing）

- [x] 4.1 撰寫 `templates/zh-TW.json` 與 `templates/en.json`，並實作 `lib/render.sh` 的範本載入與退回英文；以測試確認 `zh-TW` 用繁體中文的固定文字、`ja` 退回英文
- [x] 4.2 實作單項 finding 的呈現；以測試確認欄位齊全時顯示檔案行號、標題、說明與失敗情境，缺少行號與失敗情境時對應部分被省略且沒有空白欄位
- [x] 4.3 實作依嚴重度分組；以測試涵蓋「兩種嚴重度時空的區塊被省略」、「區塊內順序與輸入相同」、「全部沒有嚴重度時不分組」三個情境
- [x] 4.4 實作沒有 findings 時的內容與結尾的審查資訊（等級、模型、估算金額、commit）；以測試確認有金額時顯示美元數字與估算說明、金額未知時顯示為無法取得
- [x] 4.5 加入確定性測試：以同一份 findings 產生兩次，確認輸出逐位元組相同；並以含 Markdown 特殊字元與換行的 findings 確認排版沒有被破壞

## 5. Git 平台（review-publishing）

- [x] 5.1 實作 `lib/platform/gitlab.sh`：取得 MR 資訊與發表留言；以測試檢查假 `curl` 收到的網址、標頭與留言內容，並涵蓋含子群組的專案路徑
- [x] 5.2 實作 `lib/platform/github.sh`：取得 PR 資訊與發表留言（JSON 編碼）；以測試確認含引號、換行與反斜線的留言內容能被正確編碼
- [x] 5.3 實作 dry-run；以測試確認留言內容出現在標準輸出、假 `curl` 沒有收到寫入請求、且不要求平台 token
- [x] 5.4 實作留言失敗的處理；讓假 `curl` 回傳失敗，以測試確認非零狀態、輸出平台錯誤內容與留言內容

## 6. 執行情境（run-context）

- [x] 6.1 實作情境偵測與進入點 `bin/review`；以測試涵蓋五種情境的辨識、Woodpecker 不被誤判為 GitLab CI、以及無法辨識時顯示用法
- [x] 6.2 實作 `lib/context/gitlab-ci.sh`；以模擬的 GitLab CI 環境變數測試解析結果，並確認非 MR 事件以零狀態略過
- [x] 6.3 實作 `lib/context/github-actions.sh`；以模擬的環境變數測試解析結果，並確認缺少 PR 編號時的錯誤訊息指出所需變數
- [x] 6.4 實作 `lib/context/drone.sh` 與 `lib/context/woodpecker.sh`，含 Git 平台的判定順序；以測試涵蓋「Woodpecker 提供 forge 類型」、「Drone 接自架 GitLab 需指定平台」、「不支援的 forge 類型」三個情境
- [x] 6.5 實作 `lib/context/local.sh`：網址解析、透過平台 API 取得資訊、clone 到暫存目錄並在結束時清除；以測試涵蓋 GitHub、gitlab.com、自架 GitLab（含子群組）與無法辨識的網址
- [x] 6.6 加入端到端測試：五種情境各跑一次完整流程（假 `claude` 與 `curl`），確認都產生一則留言且內容一致

## 7. Image 與發布（image-distribution）

- [x] 7.1 撰寫 `Dockerfile`（以明確版本號安裝 Claude Code）與進入點腳本；在本機建置 image，確認 `docker run <image> claude --version` 顯示指定的版本，且 `claude --help` 列出 design.md 用到的旗標
- [x] 7.2 驗證進入點的三種行為：無引數執行 review、網址引數走本機模式、其他指令直接執行（`docker run <image> sh -c 'command -v review'` 回傳路徑）
- [x] 7.3 在 image 內執行測試（`make test`），確認在容器環境中全部通過
- [x] 7.4 加入 GitHub Actions workflow：對 PR 執行 lint 與測試；主分支推送 `latest`、`v*` 標籤推送版本號到 ghcr.io；以 workflow 語法檢查確認設定有效

## 8. 文件與範例

- [x] 8.1 在 `examples/` 加入五種情境的設定範例（本機 `docker run`、GitHub Actions、GitLab CI、Drone、Woodpecker），各範例都要求完整 clone；以 YAML 解析確認語法有效
- [x] 8.2 撰寫 `README.md`：定位與使用條款提醒、四個參數的說明與預設值、各審查等級的差異（含 `medium` 以上才檢查 `CLAUDE.md` 規則）、如何用專案的 `CLAUDE.md` 補充審查重點、五種情境的用法、各情境的驗證狀態表（初始皆標示為未實測）；確認文件中的參數名稱與預設值和 `lib/config.sh` 一致
- [x] 8.3 在 `README.md` 撰寫安全與風險一節：允許 git 指令與 `CLAUDE.md` 來自來源分支所帶來的風險、建議的使用範圍（信任的專案與成員、最小權限的平台 token、不用於 fork 的 PR）、估算金額的意義；確認 design.md 風險一節中由使用者承擔的項目都有對應說明

## 9. 整合驗證

- [x] 9.1 以真實的 Claude token 在本機對一個測試用 MR 以 dry-run 執行 image，確認輸出的留言符合範本、語系正確、結尾含等級、模型與估算金額
- [x] 9.2 在容器內對同一個測試用 MR 實測 `low`、`medium`、`high` 三個等級，記錄各自的耗時、估算金額與是否需要額外的工具權限；把結果寫入 README，並依結果補上 `lib/core.sh` 允許的工具或標示無法運作的等級
- [x] 9.3 在本機對 GitLab 與 GitHub 各一個測試用 MR／PR 實際留言，確認留言出現且內容完整，並更新 README 的驗證狀態表
- [ ] 9.4 在使用者有帳號的 CI 上各跑一次（至少 GitLab CI 與 GitHub Actions），確認流程成功並更新驗證狀態表；無法實測的情境維持標示為未實測

## 10. 審查意見的修正

- [x] 10.1 呼叫 Claude 時不載入專案層級的設定（`--setting-sources user`）；以測試固定旗標，並以真實的 Claude 確認 MR 內的 hook 不會執行、`CLAUDE.md` 仍被讀取
- [x] 10.2 把允許的 git 範圍縮到唯讀子指令、禁止讀取 `/proc`、啟動 Claude 前移除環境變數中的其他憑證、標頭檔用完即刪；以測試檢查，並以真實的 Claude 確認 `medium` 與 `high` 沒有被拒絕的指令
- [x] 10.3 排版時轉義 findings 文字中行首的斜線指令（程式碼區塊內不處理），補上排版與留言的測試
- [x] 10.4 審查期間把 `origin/HEAD` 暫時指到分岔點並在結束後還原；以目標為非預設分支的測試與真實執行確認範圍正確
- [x] 10.5 把 Claude token 的檢查移到情境判定之後，讓沒有 token 的非 MR 事件能正常略過
- [x] 10.6 GitLab CI 優先採用 MR 所屬專案的 ID 與來源分支的 commit
- [x] 10.7 取得目標分支失敗時以 Git 平台 token 重試，並顯示 git 的錯誤訊息
- [x] 10.8 GitHub 留言超過長度上限時截斷並註明，完整內容輸出到標準輸出
- [x] 10.9 修正測試用假 `curl` 的引數記錄，讓「token 不出現在指令引數」的檢查確實有效
- [x] 10.10 更新 README 的安全與風險一節
- [x] 10.11 斜線指令的轉義改採保守的程式碼區塊認定（只有行首三個反引號開頭、以 ``` 結尾的區塊不處理），以不成對、縮排、`~~~` 與四個反引號的圍欄測試確認無法躲過轉義
- [x] 10.12 留言截斷時保留結尾的審查資訊，以測試確認截斷後的留言仍含等級、模型、估算金額與 commit
- [x] 10.13 `*.ghe.com` 的 GitHub 主機改用 `https://api.<主機>` 作為 API 位址，補上測試
- [x] 10.14 GitHub Actions 範例加上 `persist-credentials: false`，Drone 範例註明完整 clone 的前提
- [x] 10.15 沒有回報 findings 時印出 Claude 最後的回覆與被拒絕的工具呼叫；認證失敗時直接指出是 Claude token 的問題
- [x] 10.16 以 `--json-schema` 要求結構化的結果（實測發現 skill 在容器內以非互動模式執行時只以文字回覆，沒有呼叫回報工具）；解析時接受 `StructuredOutput` 與 `ReportFindings` 兩種來源；錄製真實輸出作為測試資料，並以真實的 Claude 確認 findings 為指定語系
- [x] 10.17 在容器內以真實的 token 對先前失敗的 PR 重新執行，確認能產生留言
- [x] 10.18 Image 改為只在建立 `v*` 標籤時發布（版本號與 `latest`），主分支的推送只跑測試

## Workflow follow-up

- 審閱並確認實作後，封存這個 change，讓五份規格成為主規格。
