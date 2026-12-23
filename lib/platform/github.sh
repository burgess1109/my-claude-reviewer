# shellcheck shell=bash disable=SC2034
# GitHub：取得 PR 資訊與發表留言。Token 透過標頭檔傳給 curl，不放在指令引數中。

_github_headers() {
  local file="$RV_TMP/github.headers"
  printf 'Accept: application/vnd.github+json\n' > "$file"
  if [ -n "${RV_PLATFORM_TOKEN:-}" ]; then
    printf 'Authorization: Bearer %s\n' "$RV_PLATFORM_TOKEN" >> "$file"
  fi
  printf '%s' "$file"
}

github_fetch_info() {
  local out="$RV_TMP/pr.json" status=0
  curl -sS --fail-with-body --header "@$(_github_headers)" -o "$out" \
    "$RV_API_URL/repos/$RV_PROJECT/pulls/$RV_NUMBER" || status=$?
  rm -f "$RV_TMP/github.headers"
  if [ "$status" -ne 0 ]; then
    [ -s "$out" ] && cat "$out" >&2
    die "無法從 GitHub 取得 PR #$RV_NUMBER 的資訊"
  fi
  RV_TITLE="$(jq -r '.title // empty' "$out")"
  RV_SOURCE_BRANCH="$(jq -r '.head.ref // empty' "$out")"
  RV_TARGET_BRANCH="$(jq -r '.base.ref // empty' "$out")"
  RV_HEAD_SHA="$(jq -r '.head.sha // empty' "$out")"
}

github_head_ref() {
  printf 'pull/%s/head' "$RV_NUMBER"
}

github_clone_auth() {
  printf 'x-access-token:%s' "$RV_PLATFORM_TOKEN"
}

# GitHub 的留言上限是 65,536 個字元，保留一些餘裕。
GITHUB_COMMENT_LIMIT=60000

# 發表留言；失敗時回傳非零，平台的回應留在 $RV_TMP/post.response。
# 內容超過上限時截斷後留言，並把完整內容輸出到標準輸出。
github_post_comment() {
  local body_file="$1" payload="$RV_TMP/github.payload.json" fitted="$RV_TMP/github.comment.md" status=0
  if render_truncate "$body_file" "$fitted" "$GITHUB_COMMENT_LIMIT"; then
    log "review 內容超過 GitHub 留言的長度上限，留言已截斷；完整內容輸出如下"
    cat "$body_file"
  fi
  jq -Rs '{body: .}' "$fitted" > "$payload"
  curl -sS --fail-with-body --request POST \
    --header "@$(_github_headers)" \
    --header "Content-Type: application/json" \
    --data "@$payload" \
    -o "$RV_TMP/post.response" \
    "$RV_API_URL/repos/$RV_PROJECT/issues/$RV_NUMBER/comments" || status=$?
  rm -f "$RV_TMP/github.headers"
  return "$status"
}
