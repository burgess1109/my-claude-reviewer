#!/usr/bin/env bats
# review-execution：審查範圍、skill 的呼叫方式與結果解析。

load helper

setup() { common_setup; make_repo; gitlab_ci_env; }
teardown() { common_teardown; }

@test "以 code-review skill、指定的等級與模型執行" {
  REVIEW_EFFORT=high REVIEW_MODEL=opus run_review
  [ "$status" -eq 0 ]
  grep -qx -- "-p" "$FAKE_LOG_DIR/claude.args"
  grep -qx "/code-review high" "$FAKE_LOG_DIR/claude.args"
  grep -qx "opus" "$FAKE_LOG_DIR/claude.args"
}

@test "允許的工具只有讀取、搜尋與唯讀用途的 git 子指令" {
  run_review
  [ "$status" -eq 0 ]
  local allowed
  allowed="$(grep -A1 -x -- "--allowedTools" "$FAKE_LOG_DIR/claude.args" | tail -1)"
  [[ "$allowed" == "Read,Grep,Glob,Bash(git diff:*)"* ]]
  [[ "$allowed" != *"Bash(git:*)"* ]]
  [[ "$allowed" != *"Write"* && "$allowed" != *"Edit"* && "$allowed" != *"Bash(*)"* ]]
  [[ "$allowed" != *"git push"* && "$allowed" != *"git config"* && "$allowed" != *"git fetch"* ]]
  ! grep -q "dangerously" "$FAKE_LOG_DIR/claude.args"
  ! grep -qx -- "--permission-mode" "$FAKE_LOG_DIR/claude.args"
}

@test "不載入專案內的 Claude 設定" {
  run_review
  [ "$status" -eq 0 ]
  [ "$(grep -A1 -x -- "--setting-sources" "$FAKE_LOG_DIR/claude.args" | tail -1)" = "user" ]
}

@test "禁止讀取其他程序的環境變數" {
  run_review
  [ "$status" -eq 0 ]
  [ "$(grep -A1 -x -- "--disallowedTools" "$FAKE_LOG_DIR/claude.args" | tail -1)" = "Read(//proc/**)" ]
}

@test "Claude 的環境變數不含平台 token 與 PLUGIN_ 設定" {
  export REVIEW_PLATFORM_TOKEN=secret-platform-token-XYZ
  export PLUGIN_PLATFORM_TOKEN=secret-plugin-token-XYZ PLUGIN_EFFORT=medium
  export GITHUB_TOKEN=secret-github-token-XYZ CI_JOB_TOKEN=secret-job-token-XYZ
  export DRONE_NETRC_PASSWORD=secret-netrc-XYZ MY_API_KEY=secret-key-XYZ
  run_review
  [ "$status" -eq 0 ]
  grep -qx "CLAUDE_CODE_OAUTH_TOKEN" "$FAKE_LOG_DIR/claude.env_names"
  ! grep -Eq "^(PLUGIN_|REVIEW_PLATFORM_TOKEN|GITHUB_TOKEN|GITLAB_TOKEN|CI_JOB_TOKEN|DRONE_NETRC_PASSWORD|MY_API_KEY)" "$FAKE_LOG_DIR/claude.env_names"
  [ "$(grep -c "secret-" "$FAKE_LOG_DIR/claude.env_full")" -eq 1 ]
  grep -q "PRIVATE-TOKEN: secret-platform-token-XYZ" "$FAKE_LOG_DIR/curl.1.headers"
}

@test "目標不是預設分支時，origin/HEAD 的範圍不會帶出目標分支的變更" {
  # develop 比 main 多一個 commit，MR 從 develop 分出並以 develop 為目標。
  (
    cd "$WORK" || exit 1
    git checkout -q -b develop origin/main
    echo dev > develop-only.txt
    git add . && git commit -qm "develop only" && git push -q origin develop
    git checkout -q -b feat2
    echo change > feature2.txt
    git add . && git commit -qm "feature 2"
    git fetch -q origin
    git remote set-head origin main
  )
  export CI_MERGE_REQUEST_TARGET_BRANCH_NAME=develop CI_MERGE_REQUEST_SOURCE_BRANCH_NAME=feat2
  run_review
  [ "$status" -eq 0 ]
  grep -q "^A  feature2.txt" "$FAKE_LOG_DIR/claude.git_status"
  ! grep -q "develop-only.txt" "$FAKE_LOG_DIR/claude.git_status"
  [ ! -s "$FAKE_LOG_DIR/claude.git_range" ]
  [ "$(git -C "$WORK" symbolic-ref refs/remotes/origin/HEAD)" = "refs/remotes/origin/main" ]
}

@test "原本沒有 origin/HEAD 時，審查後也不會留下" {
  git -C "$WORK" symbolic-ref -d refs/remotes/origin/HEAD 2> /dev/null || true
  run_review
  [ "$status" -eq 0 ]
  [ ! -s "$FAKE_LOG_DIR/claude.git_range" ]
  ! git -C "$WORK" rev-parse -q --verify refs/remotes/origin/HEAD
}

@test "Claude 失敗時 origin/HEAD 也會還原" {
  git -C "$WORK" remote set-head origin main
  FAKE_CLAUDE_EXIT=1 run_review
  [ "$status" -ne 0 ]
  [ "$(git -C "$WORK" symbolic-ref refs/remotes/origin/HEAD)" = "refs/remotes/origin/main" ]
}

@test "語系指示含語系代碼並要求保留識別字與路徑" {
  REVIEW_LANGUAGE=ja run_review
  [ "$status" -eq 0 ]
  grep -q "BCP 47 tag 'ja'" "$FAKE_LOG_DIR/claude.args"
  grep -q "Keep code identifiers, file paths" "$FAKE_LOG_DIR/claude.args"
}

@test "以 JSON schema 要求結構化的結果，沒有問題時回報空清單" {
  REVIEW_LANGUAGE=ja run_review
  [ "$status" -eq 0 ]
  grep -qx -- "--json-schema" "$FAKE_LOG_DIR/claude.args"
  schema="$(grep -A1 -x -- "--json-schema" "$FAKE_LOG_DIR/claude.args" | tail -n 1)"
  [ "$(jq -r '.properties.findings.items.required | join(",")' <<< "$schema")" = "file,severity,short_summary,summary" ]
  [ "$(jq -r '.properties.findings.items.properties.severity.enum | join(",")' <<< "$schema")" = "important,pre_existing,nit" ]
  jq -e '.properties.findings.items.properties.summary.description | test("BCP 47 tag ja")' <<< "$schema"
  grep -q "empty findings array" "$FAKE_LOG_DIR/claude.args"
}

@test "從 schema 輸出（StructuredOutput）的真實結果取得 findings" {
  FAKE_CLAUDE_STREAM="$FIXTURES/real-structured.jsonl" REVIEW_DRY_RUN=true run_review
  [ "$status" -eq 0 ]
  [[ "$output" == *"審查完成：3 項 findings，耗時 7 秒"* ]]
  [[ "$output" == *"這次變更造成的問題（2）"* ]]
  [[ "$output" == *"既有問題（1）"* ]]
  [[ "$output" == *"a.py:5"* ]]
}

@test "Claude 在工作目錄中執行，看到的是 MR 的變更" {
  run_review
  [ "$status" -eq 0 ]
  [ "$(cat "$FAKE_LOG_DIR/claude.cwd")" = "$WORK" ]
  grep -q "^A  feature.txt" "$FAKE_LOG_DIR/claude.git_status"
  [ "$(cat "$FAKE_LOG_DIR/claude.git_head")" = "$BASE_SHA" ]
}

@test "審查結束後工作目錄回到原本的 commit" {
  run_review
  [ "$status" -eq 0 ]
  [ "$(git -C "$WORK" rev-parse HEAD)" = "$HEAD_SHA" ]
  [ -z "$(git -C "$WORK" status --porcelain)" ]
}

@test "Claude 失敗時工作目錄也會回到原本的 commit" {
  FAKE_CLAUDE_EXIT=1 run_review
  [ "$status" -ne 0 ]
  [ "$(git -C "$WORK" rev-parse HEAD)" = "$HEAD_SHA" ]
}

@test "目標分支在分岔後的 commit 不算在 MR 的變更內" {
  advance_main
  run_review
  [ "$status" -eq 0 ]
  grep -q "feature.txt" "$FAKE_LOG_DIR/claude.git_status"
  ! grep -q "later.txt" "$FAKE_LOG_DIR/claude.git_status"
  [ "$(cat "$FAKE_LOG_DIR/claude.git_head")" = "$BASE_SHA" ]
}

@test "沒有變更時略過，不呼叫 Claude 也不留言" {
  git -C "$WORK" checkout -q --detach origin/main
  run_review
  [ "$status" -eq 0 ]
  [[ "$output" == *"略過"* ]]
  [ "$(claude_calls)" -eq 0 ]
  [ -z "$(curl_calls)" ]
}

@test "本地沒有目標分支時會從遠端取得" {
  git -C "$WORK" update-ref -d refs/remotes/origin/main
  git -C "$WORK" branch -q -D main
  run_review
  [ "$status" -eq 0 ]
  [ "$(claude_calls)" -eq 1 ]
}

@test "本地的目標分支已含 PR 的合併時，仍以遠端的目標分支為基準" {
  # 模擬 Drone：沒有 origin/main，本地 main 指向已合併 PR 的 commit。
  git -C "$WORK" update-ref -d refs/remotes/origin/main
  git -C "$WORK" checkout -q main
  git -C "$WORK" merge -q --ff-only feat
  run_review
  [ "$status" -eq 0 ]
  [ "$(claude_calls)" -eq 1 ]
  grep -q "feature.txt" "$FAKE_LOG_DIR/claude.git_status"
  [ "$(git -C "$WORK" rev-parse main)" = "$HEAD_SHA" ]
}

@test "取不到目標分支時失敗並提示需要完整的 clone" {
  git -C "$WORK" update-ref -d refs/remotes/origin/main
  git -C "$WORK" branch -q -D main
  git -C "$WORK" remote set-url origin "$TEST_TMP/missing.git"
  run_review
  [ "$status" -ne 0 ]
  [[ "$output" == *"完整的 clone"* ]]
  [[ "$output" == *"git："* && "$output" == *"missing.git"* ]]
  [ "$(claude_calls)" -eq 0 ]
}

@test "從真實的輸出取得 findings，數量與順序正確" {
  REVIEW_DRY_RUN=true run_review
  [ "$status" -eq 0 ]
  [[ "$output" == *"4 項 findings"* ]]
  local first second
  first="$(printf '%s\n' "$output" | grep -n "calc.py:8" | head -1 | cut -d: -f1)"
  second="$(printf '%s\n' "$output" | grep -n "calc.py:5" | head -1 | cut -d: -f1)"
  [ "$first" -lt "$second" ]
}

@test "從執行結果取得估算金額" {
  REVIEW_DRY_RUN=true run_review
  [ "$status" -eq 0 ]
  [[ "$output" == *"US\$0.13"* ]]
}

@test "沒有估算金額時仍視為成功" {
  FAKE_CLAUDE_STREAM="$FIXTURES/no-cost.jsonl" REVIEW_DRY_RUN=true run_review
  [ "$status" -eq 0 ]
  [[ "$output" == *"無法取得"* ]]
}

@test "findings 缺少選填欄位時仍能處理" {
  FAKE_CLAUDE_STREAM="$FIXTURES/missing-fields.jsonl" REVIEW_DRY_RUN=true run_review
  [ "$status" -eq 0 ]
  [[ "$output" == *"2 項 findings"* ]]
}

@test "空的 findings 清單視為審查成功" {
  FAKE_CLAUDE_STREAM="$FIXTURES/no-findings.jsonl" run_review
  [ "$status" -eq 0 ]
  [[ "$(curl_calls)" == *"POST"* ]]
}

@test "Claude 以錯誤結束時失敗且不留言" {
  FAKE_CLAUDE_EXIT=1 FAKE_CLAUDE_STDERR="boom from claude" run_review
  [ "$status" -ne 0 ]
  [[ "$output" == *"Claude 執行失敗"* ]]
  [ -z "$(curl_calls)" ]
}

@test "沒有回報 findings 時失敗且不留言" {
  FAKE_CLAUDE_STREAM="$FIXTURES/no-report.jsonl" run_review
  [ "$status" -ne 0 ]
  [[ "$output" == *"無法取得審查結果"* ]]
  [[ "$output" == *"looked at the diff"* ]]
  [ -z "$(curl_calls)" ]
}

@test "Claude 認證失敗時指出是 token 的問題且不留言" {
  printf '%s\n' '{"type":"result","subtype":"success","is_error":false,"result":"Failed to authenticate. API Error: 401 Invalid bearer token"}' > "$TEST_TMP/auth.jsonl"
  FAKE_CLAUDE_STREAM="$TEST_TMP/auth.jsonl" run_review
  [ "$status" -ne 0 ]
  [[ "$output" == *"Claude 認證失敗"* ]]
  [[ "$output" == *"CLAUDE_CODE_OAUTH_TOKEN"* ]]
  [ -z "$(curl_calls)" ]
}

@test "審查成功時也列出被拒絕的工具呼叫" {
  cat > "$TEST_TMP/denied-ok.jsonl" << 'JSON'
{"type":"assistant","message":{"content":[{"type":"tool_use","name":"StructuredOutput","input":{"findings":[]}}]}}
{"type":"result","subtype":"success","is_error":false,"permission_denials":[{"tool_name":"Bash","tool_input":{"command":"npm view ws"}}]}
JSON
  FAKE_CLAUDE_STREAM="$TEST_TMP/denied-ok.jsonl" run_review
  [ "$status" -eq 0 ]
  [[ "$output" == *"被拒絕的工具呼叫：Bash npm view ws"* ]]
  [[ "$output" == *"審查完成：0 項 findings"* ]]
}

@test "沒有回報 findings 時列出被拒絕的工具呼叫" {
  cat > "$TEST_TMP/denied.jsonl" << 'JSON'
{"type":"result","subtype":"success","is_error":false,"result":"could not report","permission_denials":[{"tool_name":"Bash","tool_input":{"command":"git fetch origin"}}]}
JSON
  FAKE_CLAUDE_STREAM="$TEST_TMP/denied.jsonl" run_review
  [ "$status" -ne 0 ]
  [[ "$output" == *"被拒絕的工具呼叫：Bash git fetch origin"* ]]
}

@test "執行結果標示為錯誤時失敗且不留言" {
  FAKE_CLAUDE_STREAM="$FIXTURES/error-result.jsonl" run_review
  [ "$status" -ne 0 ]
  [ -z "$(curl_calls)" ]
}

@test "多次回報時採用最後一次，並略過不是 JSON 的行" {
  sed 's/"is_error":true/"is_error":false/' "$FIXTURES/error-result.jsonl" > "$TEST_TMP/multi.jsonl"
  FAKE_CLAUDE_STREAM="$TEST_TMP/multi.jsonl" REVIEW_DRY_RUN=true run_review
  [ "$status" -eq 0 ]
  [[ "$output" == *"new.py:9"* ]]
  [[ "$output" != *"old.py"* ]]
}
