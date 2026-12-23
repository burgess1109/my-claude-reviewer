# shellcheck shell=bash disable=SC2034
# GitHub Actions 的 pull_request 事件。

context_load_github_actions() {
  RV_CONTEXT="GitHub Actions"
  local event="${GITHUB_EVENT_NAME:-}" event_file="${GITHUB_EVENT_PATH:-}"
  case "$event" in
    "" | pull_request | pull_request_target) ;;
    *) skip "這次 GitHub Actions 的執行不是由 pull request 觸發（事件：$event）" ;;
  esac

  RV_PLATFORM=github
  RV_API_URL="${GITHUB_API_URL:-https://api.github.com}"
  RV_PROJECT="${GITHUB_REPOSITORY:-}"
  RV_NUMBER="${REVIEW_PR_NUMBER:-}"
  RV_TITLE=""
  RV_SOURCE_BRANCH="${GITHUB_HEAD_REF:-}"
  RV_TARGET_BRANCH="${GITHUB_BASE_REF:-}"
  RV_HEAD_SHA=""

  if [ -n "$event_file" ] && [ -f "$event_file" ]; then
    [ -n "$RV_NUMBER" ] || RV_NUMBER="$(jq -r '.pull_request.number // empty' "$event_file")"
    RV_TITLE="$(jq -r '.pull_request.title // empty' "$event_file")"
    RV_HEAD_SHA="$(jq -r '.pull_request.head.sha // empty' "$event_file")"
    [ -n "$RV_SOURCE_BRANCH" ] || RV_SOURCE_BRANCH="$(jq -r '.pull_request.head.ref // empty' "$event_file")"
    [ -n "$RV_TARGET_BRANCH" ] || RV_TARGET_BRANCH="$(jq -r '.pull_request.base.ref // empty' "$event_file")"
  fi
  if [ -z "$RV_NUMBER" ] && [[ "${GITHUB_REF:-}" =~ ^refs/pull/([0-9]+)/ ]]; then
    RV_NUMBER="${BASH_REMATCH[1]}"
  fi
  if [ -z "$RV_NUMBER" ]; then
    die "GitHub Actions 情境取不到 PR 編號，請設定 REVIEW_PR_NUMBER（例如 \${{ github.event.pull_request.number }}）"
  fi
}
