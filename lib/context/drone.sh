# shellcheck shell=bash disable=SC2034
# Drone 的 pull request 建置。

context_load_drone() {
  RV_CONTEXT="Drone"
  if [ -z "${DRONE_PULL_REQUEST:-}" ]; then
    skip "這次 Drone 的執行不是由 pull request 觸發"
  fi
  local link="${DRONE_REPO_LINK:-${DRONE_GIT_HTTP_URL:-}}" origin host
  origin="$(url_origin "$link")"
  host="$(url_host "$link")"

  RV_PLATFORM="$(resolve_platform "" "$host")" || exit 1
  [ -n "$origin" ] || die "Drone 情境取不到 repo 的網址（DRONE_REPO_LINK）"
  RV_API_URL="$(api_url_for "$RV_PLATFORM" "$origin")"
  RV_PROJECT="${DRONE_REPO:-}"
  RV_NUMBER="$DRONE_PULL_REQUEST"
  RV_TITLE="${DRONE_PULL_REQUEST_TITLE:-}"
  RV_SOURCE_BRANCH="${DRONE_SOURCE_BRANCH:-}"
  RV_TARGET_BRANCH="${DRONE_TARGET_BRANCH:-}"
  RV_HEAD_SHA="${DRONE_COMMIT_SHA:-}"
}
