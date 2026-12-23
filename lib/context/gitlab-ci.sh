# shellcheck shell=bash disable=SC2034
# GitLab CI 的 merge request pipeline。

context_load_gitlab_ci() {
  RV_CONTEXT="GitLab CI"
  if [ -z "${CI_MERGE_REQUEST_IID:-}" ]; then
    skip "這次 GitLab CI 的執行不是由 merge request 觸發"
  fi
  RV_PLATFORM=gitlab
  RV_API_URL="${CI_API_V4_URL:-}"
  # fork 發出的 MR 在來源專案執行 pipeline，MR 本身屬於目標專案。
  RV_PROJECT="${CI_MERGE_REQUEST_PROJECT_ID:-${CI_PROJECT_ID:-}}"
  RV_NUMBER="$CI_MERGE_REQUEST_IID"
  RV_TITLE="${CI_MERGE_REQUEST_TITLE:-}"
  RV_SOURCE_BRANCH="${CI_MERGE_REQUEST_SOURCE_BRANCH_NAME:-}"
  RV_TARGET_BRANCH="${CI_MERGE_REQUEST_TARGET_BRANCH_NAME:-}"
  # merged results pipeline 與 merge train 的 CI_COMMIT_SHA 是暫時的合併 commit。
  RV_HEAD_SHA="${CI_MERGE_REQUEST_SOURCE_BRANCH_SHA:-${CI_COMMIT_SHA:-}}"
}
