#!/usr/bin/env bats
# run-context：情境偵測與各情境的資訊解析。

load helper

setup() { common_setup; make_repo; }
teardown() { common_teardown; }

github_actions_env() {
  export GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request
  export GITHUB_REPOSITORY=owner/repo GITHUB_BASE_REF=main GITHUB_HEAD_REF=feat
  export GITHUB_TOKEN=gh-token
}

drone_env() {
  export DRONE=true DRONE_PULL_REQUEST=9 DRONE_REPO=owner/repo
  export DRONE_REPO_LINK=https://github.com/owner/repo
  export DRONE_TARGET_BRANCH=main DRONE_SOURCE_BRANCH=feat DRONE_COMMIT_SHA="$HEAD_SHA"
  export REVIEW_PLATFORM_TOKEN=platform-token
}

woodpecker_env() {
  export CI=woodpecker CI_PIPELINE_EVENT=pull_request CI_COMMIT_PULL_REQUEST=11
  export CI_REPO=group/project CI_FORGE_TYPE=gitlab CI_FORGE_URL=https://gitlab.example.com
  export CI_COMMIT_TARGET_BRANCH=main CI_COMMIT_SOURCE_BRANCH=feat CI_COMMIT_SHA="$HEAD_SHA"
  export REVIEW_PLATFORM_TOKEN=platform-token
}

# 讓遠端具有 PR／MR 的 head ref，並準備平台 API 的回應。
local_env() {
  git -C "$ORIGIN" update-ref refs/pull/12/head "$HEAD_SHA"
  git -C "$ORIGIN" update-ref refs/merge-requests/42/head "$HEAD_SHA"
  export REVIEW_CLONE_URL="file://$ORIGIN"
  export REVIEW_PLATFORM_TOKEN=platform-token
  cat > "$TEST_TMP/pr.json" << JSON
{"title":"Add feature","head":{"ref":"feat","sha":"$HEAD_SHA"},"base":{"ref":"main"}}
JSON
  cat > "$TEST_TMP/mr.json" << JSON
{"title":"Add feature","source_branch":"feat","target_branch":"main","sha":"$HEAD_SHA"}
JSON
  cd "$TEST_TMP"
}

# ---------- 偵測 ----------

@test "沒有網址也不在任何 CI 中時顯示用法並失敗" {
  run_review
  [ "$status" -ne 0 ]
  [[ "$output" == *"用法"* ]]
  [ "$(claude_calls)" -eq 0 ]
}

@test "引數不是網址時失敗" {
  run_review not-a-url
  [ "$status" -ne 0 ]
  [[ "$output" == *"無法辨識的引數"* ]]
}

@test "Woodpecker 不會被誤判為 GitLab CI" {
  woodpecker_env
  run_review
  [ "$status" -eq 0 ]
  [[ "$output" == *"情境：Woodpecker"* ]]
}

# ---------- GitLab CI ----------

@test "GitLab CI：從環境解析 MR 資訊" {
  gitlab_ci_env
  run_review
  [ "$status" -eq 0 ]
  [[ "$output" == *"情境：GitLab CI｜平台：gitlab｜7 #42 Add feature"* ]]
}

@test "GitLab CI：非 MR 事件以成功狀態略過" {
  gitlab_ci_env
  unset CI_MERGE_REQUEST_IID
  run_review
  [ "$status" -eq 0 ]
  [[ "$output" == *"略過"* ]]
  [ "$(claude_calls)" -eq 0 ]
  [ -z "$(curl_calls)" ]
}

@test "GitLab CI：缺少必要資訊時指出缺少的項目" {
  gitlab_ci_env
  unset CI_MERGE_REQUEST_TARGET_BRANCH_NAME
  run_review
  [ "$status" -ne 0 ]
  [[ "$output" == *"GitLab CI"* && "$output" == *"RV_TARGET_BRANCH"* ]]
}

@test "GitLab CI：沒有 Claude token 的非 MR 事件仍以成功狀態略過" {
  gitlab_ci_env
  unset CI_MERGE_REQUEST_IID CLAUDE_CODE_OAUTH_TOKEN
  run_review
  [ "$status" -eq 0 ]
  [[ "$output" == *"略過"* ]]
}

@test "GitLab CI：fork 的 MR 留言到 MR 所屬的專案" {
  gitlab_ci_env
  export CI_PROJECT_ID=99 CI_MERGE_REQUEST_PROJECT_ID=7
  run_review
  [ "$status" -eq 0 ]
  [ "$(curl_calls)" = "POST https://gitlab.example.com/api/v4/projects/7/merge_requests/42/notes" ]
}

@test "GitLab CI：merged results pipeline 標示來源分支的 commit" {
  gitlab_ci_env
  export CI_COMMIT_SHA=1111111122222222 CI_MERGE_REQUEST_SOURCE_BRANCH_SHA=aaaaaaaabbbbbbbb
  run_review
  [ "$status" -eq 0 ]
  tail -1 "$FAKE_LOG_DIR/curl.1.data" | grep -q "commit aaaaaaaa"
}

# ---------- GitHub Actions ----------

@test "GitHub Actions：從事件檔解析 PR 資訊" {
  github_actions_env
  cat > "$TEST_TMP/event.json" << JSON
{"pull_request":{"number":12,"title":"From event","head":{"ref":"feat","sha":"$HEAD_SHA"},"base":{"ref":"main"}}}
JSON
  export GITHUB_EVENT_PATH="$TEST_TMP/event.json"
  run_review
  [ "$status" -eq 0 ]
  [[ "$output" == *"情境：GitHub Actions｜平台：github｜owner/repo #12 From event"* ]]
  [ "$(curl_calls)" = "POST https://api.github.com/repos/owner/repo/issues/12/comments" ]
}

@test "GitHub Actions：可從 GITHUB_REF 取得 PR 編號" {
  github_actions_env
  export GITHUB_REF=refs/pull/34/merge
  run_review
  [ "$status" -eq 0 ]
  [[ "$(curl_calls)" == *"/issues/34/comments" ]]
}

@test "GitHub Actions：缺少 PR 編號時指出所需變數" {
  github_actions_env
  run_review
  [ "$status" -ne 0 ]
  [[ "$output" == *"REVIEW_PR_NUMBER"* ]]
  [ "$(claude_calls)" -eq 0 ]
}

@test "GitHub Actions：push 事件以成功狀態略過" {
  github_actions_env
  export GITHUB_EVENT_NAME=push
  run_review
  [ "$status" -eq 0 ]
  [[ "$output" == *"略過"* ]]
  [ "$(claude_calls)" -eq 0 ]
}

@test "GitHub Actions：GitHub Enterprise 使用環境提供的 API 位址" {
  github_actions_env
  export REVIEW_PR_NUMBER=5 GITHUB_API_URL=https://ghe.example.com/api/v3
  run_review
  [ "$status" -eq 0 ]
  [ "$(curl_calls)" = "POST https://ghe.example.com/api/v3/repos/owner/repo/issues/5/comments" ]
}

@test "GitHub Actions：沒有 Claude token 的 push 事件仍以成功狀態略過" {
  github_actions_env
  export GITHUB_EVENT_NAME=push
  unset CLAUDE_CODE_OAUTH_TOKEN
  run_review
  [ "$status" -eq 0 ]
  [[ "$output" == *"略過"* ]]
}

@test "本機：沒有 Claude token 時在取得程式碼之前就失敗" {
  unset CLAUDE_CODE_OAUTH_TOKEN
  run "$REVIEW" https://github.com/owner/repo/pull/12
  [ "$status" -ne 0 ]
  [[ "$output" == *"CLAUDE_CODE_OAUTH_TOKEN"* ]]
  [ -z "$(curl_calls)" ]
}

# ---------- Drone ----------

@test "Drone：github.com 的 repo 判定為 GitHub" {
  drone_env
  run_review
  [ "$status" -eq 0 ]
  [[ "$output" == *"情境：Drone｜平台：github"* ]]
  [ "$(curl_calls)" = "POST https://api.github.com/repos/owner/repo/issues/9/comments" ]
}

@test "Drone：接自架 GitLab 且未指定平台時失敗" {
  drone_env
  export DRONE_REPO_LINK=https://git.example.com/owner/repo
  run_review
  [ "$status" -ne 0 ]
  [[ "$output" == *"REVIEW_PLATFORM"* ]]
  [ "$(claude_calls)" -eq 0 ]
}

@test "Drone：接自架 GitLab 並指定平台時留言到該主機" {
  drone_env
  export DRONE_REPO_LINK=https://git.example.com/owner/repo REVIEW_PLATFORM=gitlab
  run_review
  [ "$status" -eq 0 ]
  [ "$(curl_calls)" = "POST https://git.example.com/api/v4/projects/owner%2Frepo/merge_requests/9/notes" ]
}

@test "Drone：PLUGIN_PLATFORM 也能指定平台" {
  drone_env
  export DRONE_REPO_LINK=https://git.example.com/owner/repo PLUGIN_PLATFORM=gitlab
  run_review
  [ "$status" -eq 0 ]
  [[ "$output" == *"平台：gitlab"* ]]
}

@test "Drone：非 pull request 的建置以成功狀態略過" {
  drone_env
  unset DRONE_PULL_REQUEST
  run_review
  [ "$status" -eq 0 ]
  [[ "$output" == *"略過"* ]]
}

# ---------- Woodpecker ----------

@test "Woodpecker：依 forge 類型判定為 GitLab" {
  woodpecker_env
  run_review
  [ "$status" -eq 0 ]
  [ "$(curl_calls)" = "POST https://gitlab.example.com/api/v4/projects/group%2Fproject/merge_requests/11/notes" ]
}

@test "Woodpecker：不支援的 forge 類型會失敗並說明" {
  woodpecker_env
  export CI_FORGE_TYPE=gitea
  run_review
  [ "$status" -ne 0 ]
  [[ "$output" == *"只支援 GitHub 與 GitLab"* && "$output" == *"gitea"* ]]
  [ "$(claude_calls)" -eq 0 ]
}

@test "Woodpecker：明確指定的平台優先於 forge 類型" {
  woodpecker_env
  export CI_FORGE_TYPE=gitea REVIEW_PLATFORM=gitlab
  run_review
  [ "$status" -eq 0 ]
  [[ "$output" == *"平台：gitlab"* ]]
}

@test "Woodpecker：push 事件以成功狀態略過" {
  woodpecker_env
  unset CI_COMMIT_PULL_REQUEST
  run_review
  [ "$status" -eq 0 ]
  [[ "$output" == *"略過"* ]]
}

# ---------- 本機 ----------

@test "本機：GitHub PR 網址" {
  local_env
  FAKE_CURL_GET_BODY="$TEST_TMP/pr.json" run "$REVIEW" https://github.com/owner/repo/pull/12
  [ "$status" -eq 0 ]
  [[ "$output" == *"情境：本機｜平台：github｜owner/repo #12 Add feature"* ]]
  [ "$(curl_calls | head -1)" = "GET https://api.github.com/repos/owner/repo/pulls/12" ]
  [ "$(curl_calls | tail -1)" = "POST https://api.github.com/repos/owner/repo/issues/12/comments" ]
  grep -q "^A  feature.txt" "$FAKE_LOG_DIR/claude.git_status"
}

@test "本機：gitlab.com 的 MR 網址" {
  local_env
  FAKE_CURL_GET_BODY="$TEST_TMP/mr.json" run "$REVIEW" https://gitlab.com/group/project/-/merge_requests/42
  [ "$status" -eq 0 ]
  [ "$(curl_calls | head -1)" = "GET https://gitlab.com/api/v4/projects/group%2Fproject/merge_requests/42" ]
  [ "$(curl_calls | tail -1)" = "POST https://gitlab.com/api/v4/projects/group%2Fproject/merge_requests/42/notes" ]
}

@test "本機：自架 GitLab 含子群組的 MR 網址" {
  local_env
  FAKE_CURL_GET_BODY="$TEST_TMP/mr.json" run "$REVIEW" https://gitlab.example.com/group/sub/project/-/merge_requests/42
  [ "$status" -eq 0 ]
  [[ "$output" == *"group/sub/project #42"* ]]
  [ "$(curl_calls | head -1)" = "GET https://gitlab.example.com/api/v4/projects/group%2Fsub%2Fproject/merge_requests/42" ]
}

@test "本機：GitHub Enterprise 的 PR 網址使用 /api/v3" {
  local_env
  FAKE_CURL_GET_BODY="$TEST_TMP/pr.json" run "$REVIEW" https://ghe.example.com/owner/repo/pull/12
  [ "$status" -eq 0 ]
  [ "$(curl_calls | head -1)" = "GET https://ghe.example.com/api/v3/repos/owner/repo/pulls/12" ]
}

@test "本機：ghe.com 的 PR 網址使用 api.<tenant>.ghe.com" {
  local_env
  FAKE_CURL_GET_BODY="$TEST_TMP/pr.json" run "$REVIEW" https://acme.ghe.com/owner/repo/pull/12
  [ "$status" -eq 0 ]
  [ "$(curl_calls | head -1)" = "GET https://api.acme.ghe.com/repos/owner/repo/pulls/12" ]
}

@test "本機：無法辨識的網址會說明支援的格式" {
  local_env
  run "$REVIEW" https://example.com/some/page
  [ "$status" -ne 0 ]
  [[ "$output" == *"支援的格式"* ]]
  [ -z "$(curl_calls)" ]
}

@test "本機：不需要事先 clone，結束後清除暫存的程式碼" {
  local_env
  FAKE_CURL_GET_BODY="$TEST_TMP/pr.json" run "$REVIEW" https://github.com/owner/repo/pull/12
  [ "$status" -eq 0 ]
  local workdir
  workdir="$(cat "$FAKE_LOG_DIR/claude.cwd")"
  [[ "$workdir" != "$TEST_TMP"* || "$workdir" == */repo ]]
  [ ! -e "$workdir" ]
}

@test "本機：取得 MR 資訊失敗時回報錯誤" {
  local_env
  echo '{"message":"404 Not Found"}' > "$TEST_TMP/404.json"
  FAKE_CURL_GET_EXIT=22 FAKE_CURL_GET_BODY="$TEST_TMP/404.json" run "$REVIEW" https://gitlab.com/group/project/-/merge_requests/42
  [ "$status" -ne 0 ]
  [[ "$output" == *"404 Not Found"* ]]
  [ "$(claude_calls)" -eq 0 ]
}

@test "本機：clone 失敗時回報錯誤" {
  local_env
  export REVIEW_CLONE_URL="file://$TEST_TMP/missing.git"
  FAKE_CURL_GET_BODY="$TEST_TMP/pr.json" run "$REVIEW" https://github.com/owner/repo/pull/12
  [ "$status" -ne 0 ]
  [[ "$output" == *"無法取得"* ]]
  [ "$(claude_calls)" -eq 0 ]
}

# ---------- 端到端 ----------

@test "五種情境產生的留言內容一致" {
  local bodies="$TEST_TMP/bodies"
  mkdir -p "$bodies"

  gitlab_ci_env
  ( cd "$WORK" && "$REVIEW" ) 2> /dev/null
  cp "$FAKE_LOG_DIR/curl.1.data" "$bodies/gitlab-ci.md"
  unset GITLAB_CI CI_MERGE_REQUEST_IID GITLAB_TOKEN
  rm -f "$FAKE_LOG_DIR"/curl.*

  woodpecker_env
  ( cd "$WORK" && "$REVIEW" ) 2> /dev/null
  cp "$FAKE_LOG_DIR/curl.1.data" "$bodies/woodpecker.md"
  unset CI CI_COMMIT_PULL_REQUEST CI_FORGE_TYPE
  rm -f "$FAKE_LOG_DIR"/curl.*

  drone_env
  export REVIEW_PLATFORM=gitlab
  ( cd "$WORK" && "$REVIEW" ) 2> /dev/null
  cp "$FAKE_LOG_DIR/curl.1.data" "$bodies/drone.md"
  unset DRONE DRONE_PULL_REQUEST REVIEW_PLATFORM
  rm -f "$FAKE_LOG_DIR"/curl.*

  github_actions_env
  export REVIEW_PR_NUMBER=12
  ( cd "$WORK" && "$REVIEW" ) 2> /dev/null
  jq -j '.body' "$FAKE_LOG_DIR/curl.1.data" > "$bodies/github-actions.md"
  unset GITHUB_ACTIONS REVIEW_PR_NUMBER
  rm -f "$FAKE_LOG_DIR"/curl.*

  local_env
  FAKE_CURL_GET_BODY="$TEST_TMP/mr.json" "$REVIEW" https://gitlab.com/group/project/-/merge_requests/42 2> /dev/null
  cp "$FAKE_LOG_DIR/curl.2.data" "$bodies/local.md"

  local name
  for name in woodpecker drone github-actions local; do
    diff <(cat "$bodies/gitlab-ci.md") <(cat "$bodies/$name.md")
  done
  grep -q "calc.py:8" "$bodies/gitlab-ci.md"
}
