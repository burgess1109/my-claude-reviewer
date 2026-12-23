# image-distribution Specification

## Purpose

定義 Docker image 的內容、進入點行為與發布方式，讓使用者在本機與各種 CI 中都能用同一個 image 而不需要額外安裝。

## Requirements

### Requirement: Image 自給自足
Image SHALL 包含執行 review 所需的一切：Claude Code 與 review 程式。執行時 MUST NOT 需要從主機掛載任何檔案。

#### Scenario: 在全新的機器上執行
- **WHEN** 在只裝了 Docker 的機器上，以必要的環境變數與 MR 網址執行 image
- **THEN** review 能完成，不需要掛載 volume 或安裝其他工具

### Requirement: Claude Code 版本固定
每個發布的 image SHALL 內含一個明確指定版本的 Claude Code，同一個 image 標籤的行為 MUST NOT 因為 Claude Code 釋出新版而改變。

#### Scenario: 重新建置同一個版本
- **WHEN** 在 Claude Code 釋出新版之後，從同一個 commit 重新建置 image
- **THEN** image 內的 Claude Code 版本與先前建置的相同

### Requirement: 進入點同時適用於 plugin 與 script 兩種用法
Image 的進入點 SHALL 在沒有引數時直接執行 review；引數為 MR／PR 網址時以本機模式執行 review；引數是其他指令時則執行該指令，讓會以自己的 shell 啟動容器的 CI 也能使用。

#### Scenario: Drone 或 Woodpecker 以 plugin 方式使用
- **WHEN** 容器在沒有引數的情況下啟動
- **THEN** 系統執行 review

#### Scenario: GitLab CI 以 script 方式使用
- **WHEN** CI 以自己的 shell 指令啟動容器，並在 script 中執行 `review`
- **THEN** shell 正常啟動，`review` 指令可在 PATH 中找到並執行

#### Scenario: 本機傳入網址
- **WHEN** 容器以一個 MR／PR 網址作為引數啟動
- **THEN** 系統以本機模式審查該 MR／PR

### Requirement: Image 自動建置與發布
建立版本標籤（`v` 開頭）時，系統 SHALL 自動建置 image，並以對應的版本號標籤與 `latest` 標籤發布到 GitHub Container Registry。主分支的一般變更 MUST NOT 觸發發布。

#### Scenario: 建立版本標籤
- **WHEN** 建立 git 標籤 `v1.2.0`
- **THEN** registry 上出現 `1.2.0` 標籤的 image，且 `latest` 標籤指向同一個 image

#### Scenario: 合併到主分支
- **WHEN** 變更合併到主分支但沒有建立版本標籤
- **THEN** 系統執行測試，但不發布 image

### Requirement: 提供五種情境的使用範例
Repo SHALL 為本機執行、GitHub Actions、GitLab CI、Drone 與 Woodpecker 各提供一份可直接套用的設定範例，並在文件中標示各情境是否已實際驗證。

#### Scenario: 查閱 Drone 的用法
- **WHEN** 使用者要在 Drone 中啟用 review
- **THEN** 文件中有一份 Drone 的設定範例，並標示其驗證狀態
