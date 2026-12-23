# shellcheck shell=bash disable=SC2034
# GitLab：取得 MR 資訊與發表留言。Token 透過標頭檔傳給 curl，不放在指令引數中。

_gitlab_headers() {
  local file="$RV_TMP/gitlab.headers"
  : > "$file"
  if [ -n "${RV_PLATFORM_TOKEN:-}" ]; then
    printf 'PRIVATE-TOKEN: %s\n' "$RV_PLATFORM_TOKEN" >> "$file"
  fi
  printf '%s' "$file"
}

# 專案識別：數字 ID 直接使用，路徑則做 URL 編碼。
_gitlab_project() {
  if [[ "$RV_PROJECT" =~ ^[0-9]+$ ]]; then
    printf '%s' "$RV_PROJECT"
  else
    jq -rn --arg p "$RV_PROJECT" '$p | @uri'
  fi
}

gitlab_fetch_info() {
  local out="$RV_TMP/mr.json" status=0
  curl -sS --fail-with-body --header "@$(_gitlab_headers)" -o "$out" \
    "$RV_API_URL/projects/$(_gitlab_project)/merge_requests/$RV_NUMBER" || status=$?
  rm -f "$RV_TMP/gitlab.headers"
  if [ "$status" -ne 0 ]; then
    [ -s "$out" ] && cat "$out" >&2
    die "無法從 GitLab 取得 MR !$RV_NUMBER 的資訊"
  fi
  RV_TITLE="$(jq -r '.title // empty' "$out")"
  RV_SOURCE_BRANCH="$(jq -r '.source_branch // empty' "$out")"
  RV_TARGET_BRANCH="$(jq -r '.target_branch // empty' "$out")"
  RV_HEAD_SHA="$(jq -r '.sha // empty' "$out")"
}

gitlab_head_ref() {
  printf 'merge-requests/%s/head' "$RV_NUMBER"
}

gitlab_clone_auth() {
  printf 'oauth2:%s' "$RV_PLATFORM_TOKEN"
}

# 發表留言；失敗時回傳非零，平台的回應留在 $RV_TMP/post.response。
gitlab_post_comment() {
  local body_file="$1" status=0
  curl -sS --fail-with-body --request POST \
    --header "@$(_gitlab_headers)" \
    --data-urlencode "body@$body_file" \
    -o "$RV_TMP/post.response" \
    "$RV_API_URL/projects/$(_gitlab_project)/merge_requests/$RV_NUMBER/notes" || status=$?
  rm -f "$RV_TMP/gitlab.headers"
  return "$status"
}
