# shellcheck shell=bash disable=SC2034
# 本機模式：以 MR／PR 網址指定目標，由工具自行取得程式碼。

# 解析網址，填入平台、API 位址、專案與編號。
local_parse_url() {
  local url="$1" origin
  origin="$(url_origin "$url")"
  if [[ "$url" =~ ^https?://[^/]+/(.+)/-/merge_requests/([0-9]+) ]]; then
    RV_PLATFORM=gitlab
    RV_PROJECT="${BASH_REMATCH[1]}"
    RV_NUMBER="${BASH_REMATCH[2]}"
  elif [[ "$url" =~ ^https?://[^/]+/([^/]+/[^/]+)/pull/([0-9]+) ]]; then
    RV_PLATFORM=github
    RV_PROJECT="${BASH_REMATCH[1]}"
    RV_NUMBER="${BASH_REMATCH[2]}"
  else
    die "無法辨識的網址。支援的格式：https://<host>/<owner>/<repo>/pull/<編號>（GitHub）、https://<host>/<專案路徑>/-/merge_requests/<編號>（GitLab）"
  fi
  RV_API_URL="$(api_url_for "$RV_PLATFORM" "$origin")"
  RV_CLONE_URL="${REVIEW_CLONE_URL:-$origin/$RV_PROJECT.git}"
}

context_load_local() {
  RV_CONTEXT="本機"
  local_parse_url "$1"
  config_resolve_platform_token
  "${RV_PLATFORM}_fetch_info"
  local_clone
}

# Clone 到暫存目錄並取出 MR／PR 的最新 commit。認證資訊只透過環境變數傳給 git。
local_clone() {
  local dir="$RV_TMP/repo" head_ref
  head_ref="$("${RV_PLATFORM}_head_ref")"
  log "取得程式碼：$RV_PROJECT（$head_ref）"
  {
    git_with_token clone -q --no-tags "$RV_CLONE_URL" "$dir" \
      && git_with_token -C "$dir" fetch -q origin "$head_ref" \
      && git -C "$dir" checkout -q --detach FETCH_HEAD
  } || die "無法取得 $RV_PROJECT 的程式碼，請確認網址與 Git 平台 token 的權限"
  RV_WORKDIR="$dir"
  [ -n "${RV_HEAD_SHA:-}" ] || RV_HEAD_SHA="$(git -C "$dir" rev-parse HEAD)"
}
