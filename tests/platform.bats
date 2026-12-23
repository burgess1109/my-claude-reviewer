#!/usr/bin/env bats
# review-publishing：留言到 GitLab／GitHub、dry-run 與失敗處理。

load helper

setup() { common_setup; make_repo; }
teardown() { common_teardown; }

github_actions_env() {
  export GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request
  export GITHUB_REPOSITORY=owner/repo GITHUB_BASE_REF=main GITHUB_HEAD_REF=feat
  export REVIEW_PR_NUMBER=12 GITHUB_TOKEN=secret-github-token-XYZ
}

@test "GitLab：以數字專案 ID 留言到 MR 的 notes" {
  gitlab_ci_env
  run_review
  [ "$status" -eq 0 ]
  [ "$(curl_calls)" = "POST https://gitlab.example.com/api/v4/projects/7/merge_requests/42/notes" ]
  grep -q "PRIVATE-TOKEN: secret-gitlab-token-XYZ" "$FAKE_LOG_DIR/curl.1.headers"
  grep -q "## Claude Code Review" "$FAKE_LOG_DIR/curl.1.data"
  grep -q "calc.py:8" "$FAKE_LOG_DIR/curl.1.data"
}

@test "GitLab：含子群組的專案路徑會做 URL 編碼" {
  gitlab_ci_env
  export CI_PROJECT_ID="group/sub/project"
  run_review
  [ "$status" -eq 0 ]
  [ "$(curl_calls)" = "POST https://gitlab.example.com/api/v4/projects/group%2Fsub%2Fproject/merge_requests/42/notes" ]
}

@test "GitHub：留言到 PR 的 issue comments，內容為 JSON" {
  github_actions_env
  run_review
  [ "$status" -eq 0 ]
  [ "$(curl_calls)" = "POST https://api.github.com/repos/owner/repo/issues/12/comments" ]
  grep -q "Authorization: Bearer secret-github-token-XYZ" "$FAKE_LOG_DIR/curl.1.headers"
  grep -q "Content-Type: application/json" "$FAKE_LOG_DIR/curl.1.headers"
  jq -e '.body | test("## Claude Code Review")' "$FAKE_LOG_DIR/curl.1.data"
}

@test "GitHub：含引號、換行與反斜線的內容能正確編碼" {
  github_actions_env
  cat > "$TEST_TMP/tricky.jsonl" << 'JSON'
{"type":"assistant","message":{"content":[{"type":"tool_use","name":"ReportFindings","input":{"findings":[{"file":"a.py","line":1,"severity":"important","summary":"say \"hi\"\nnext line with back\\slash and 中文"}]}}]}}
{"type":"result","is_error":false,"total_cost_usd":0.1}
JSON
  FAKE_CLAUDE_STREAM="$TEST_TMP/tricky.jsonl" run_review
  [ "$status" -eq 0 ]
  local body
  body="$(jq -r '.body' "$FAKE_LOG_DIR/curl.1.data")"
  [[ "$body" == *'say "hi"'* ]]
  [[ "$body" == *'back\slash and 中文'* ]]
}

@test "留言結尾包含等級、模型與被審查的 commit" {
  gitlab_ci_env
  REVIEW_EFFORT=high REVIEW_MODEL=opus run_review
  [ "$status" -eq 0 ]
  tail -1 "$FAKE_LOG_DIR/curl.1.data" | grep -q "等級 high"
  tail -1 "$FAKE_LOG_DIR/curl.1.data" | grep -q "模型 opus"
  tail -1 "$FAKE_LOG_DIR/curl.1.data" | grep -q "commit ${HEAD_SHA:0:8}"
}

@test "沒有 findings 時留言說明沒有發現問題" {
  gitlab_ci_env
  FAKE_CLAUDE_STREAM="$FIXTURES/no-findings.jsonl" run_review
  [ "$status" -eq 0 ]
  grep -q "沒有發現需要修改的地方" "$FAKE_LOG_DIR/curl.1.data"
}

@test "dry-run：內容寫到標準輸出，沒有任何寫入請求" {
  gitlab_ci_env
  cd "$WORK"
  REVIEW_DRY_RUN=true run --separate-stderr "$REVIEW"
  [ "$status" -eq 0 ]
  [[ "$output" == "## Claude Code Review"* ]]
  [[ "$output" == *"calc.py:8"* ]]
  [ -z "$(curl_calls)" ]
}

@test "dry-run：不需要 Git 平台 token" {
  gitlab_ci_env
  unset GITLAB_TOKEN
  REVIEW_DRY_RUN=true run_review
  [ "$status" -eq 0 ]
  [ -z "$(curl_calls)" ]
}

@test "PLUGIN_DRY_RUN 也能開啟 dry-run" {
  gitlab_ci_env
  PLUGIN_DRY_RUN=true run_review
  [ "$status" -eq 0 ]
  [ -z "$(curl_calls)" ]
}

@test "留言失敗時回報平台的錯誤並輸出 review 內容" {
  gitlab_ci_env
  echo '{"message":"403 Forbidden"}' > "$TEST_TMP/forbidden.json"
  FAKE_CURL_POST_EXIT=22 FAKE_CURL_POST_BODY="$TEST_TMP/forbidden.json" run_review
  [ "$status" -ne 0 ]
  [[ "$output" == *"403 Forbidden"* ]]
  [[ "$output" == *"## Claude Code Review"* ]]
  [[ "$output" == *"留言失敗"* ]]
}

@test "GitHub：超過長度上限時截斷後留言，完整內容輸出到標準輸出" {
  github_actions_env
  jq -cn '{type:"assistant",message:{content:[{type:"tool_use",name:"ReportFindings",input:{findings:[range(0;400) | {file:"a.py",line:.,severity:"important",summary:("問題說明 " * 60)}]}}]}},
          {type:"result",is_error:false,total_cost_usd:1.2}' > "$TEST_TMP/huge.jsonl"
  cd "$WORK"
  FAKE_CLAUDE_STREAM="$TEST_TMP/huge.jsonl" run --separate-stderr "$REVIEW"
  [ "$status" -eq 0 ]
  [ "$(jq '.body | length' "$FAKE_LOG_DIR/curl.1.data")" -lt 65536 ]
  jq -e '.body | test("截斷")' "$FAKE_LOG_DIR/curl.1.data"
  jq -e '.body | test("等級 medium")' "$FAKE_LOG_DIR/curl.1.data"
  [[ "$output" == *"a.py:399"* ]]
  [[ "$stderr" == *"長度上限"* ]]
}

@test "GitLab：行首的斜線指令在留言中已被轉義" {
  gitlab_ci_env
  cat > "$TEST_TMP/quick.jsonl" << 'JSON'
{"type":"assistant","message":{"content":[{"type":"tool_use","name":"ReportFindings","input":{"findings":[{"file":"a.py","line":1,"severity":"important","summary":"檔案中寫著：\n/approve\n/merge"}]}}]}}
{"type":"result","is_error":false,"total_cost_usd":0.1}
JSON
  FAKE_CLAUDE_STREAM="$TEST_TMP/quick.jsonl" run_review
  [ "$status" -eq 0 ]
  ! grep -Eq "^[[:space:]]*/[a-z]" "$FAKE_LOG_DIR/curl.1.data"
}

@test "含 token 的標頭檔在請求結束後就刪除" {
  gitlab_ci_env
  run_review
  [ "$status" -eq 0 ]
  local file
  file="$(grep -o '@[^ ]*gitlab.headers' "$FAKE_LOG_DIR/curl.rawargs" | head -1)"
  [ -n "$file" ]
  [ ! -e "${file#@}" ]
}
