#!/usr/bin/env bash
# 本機執行：傳入 MR 或 PR 的網址，容器會自行取得程式碼。
#
# 先在自己的 shell 設定兩個環境變數（不要寫進這個檔案）：
#   CLAUDE_CODE_OAUTH_TOKEN  claude setup-token 產生的 token
#   REVIEW_PLATFORM_TOKEN    GitLab 或 GitHub 的 access token（需要讀取 repo 與留言的權限）
#
# 用法：
#   examples/local.sh https://gitlab.com/group/project/-/merge_requests/42
#   REVIEW_DRY_RUN=true examples/local.sh https://github.com/owner/repo/pull/12
set -euo pipefail

docker run --rm \
  -e CLAUDE_CODE_OAUTH_TOKEN \
  -e REVIEW_PLATFORM_TOKEN \
  -e REVIEW_MODEL \
  -e REVIEW_EFFORT \
  -e REVIEW_LANGUAGE \
  -e REVIEW_DRY_RUN \
  ghcr.io/burgess1109/my-claude-reviewer:latest "$@"
