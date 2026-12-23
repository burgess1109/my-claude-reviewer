# shellcheck shell=bash disable=SC2034
# Woodpecker 的 pull_request pipeline。

context_load_woodpecker() {
  RV_CONTEXT="Woodpecker"
  if [ -z "${CI_COMMIT_PULL_REQUEST:-}" ]; then
    skip "這次 Woodpecker 的執行不是由 pull request 觸發"
  fi
  local link="${CI_FORGE_URL:-${CI_REPO_URL:-}}" origin host
  origin="$(url_origin "$link")"
  host="$(url_host "$link")"

  RV_PLATFORM="$(resolve_platform "${CI_FORGE_TYPE:-}" "$host")" || exit 1
  [ -n "$origin" ] || die "Woodpecker 情境取不到 forge 的網址（CI_FORGE_URL）"
  RV_API_URL="$(api_url_for "$RV_PLATFORM" "$origin")"
  RV_PROJECT="${CI_REPO:-}"
  RV_NUMBER="$CI_COMMIT_PULL_REQUEST"
  RV_TITLE="${CI_COMMIT_PULL_REQUEST_TITLE:-}"
  RV_SOURCE_BRANCH="${CI_COMMIT_SOURCE_BRANCH:-}"
  RV_TARGET_BRANCH="${CI_COMMIT_TARGET_BRANCH:-}"
  RV_HEAD_SHA="${CI_COMMIT_SHA:-}"
}
