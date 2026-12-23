# shellcheck shell=bash disable=SC2034
# 測試共用的設定與輔助函式。
bats_require_minimum_version 1.5.0

FIXTURES="$BATS_TEST_DIRNAME/fixtures"

common_setup() {
  TEST_TMP="$(mktemp -d)"
  export FAKE_LOG_DIR="$TEST_TMP/log"
  mkdir -p "$FAKE_LOG_DIR"
  export PATH="$BATS_TEST_DIRNAME/bin:$PATH"
  export RV_HOME
  RV_HOME="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  REVIEW="$RV_HOME/bin/review"
  export HOME="$TEST_TMP/home"
  mkdir -p "$HOME"
  git config --global user.email test@example.com
  git config --global user.name test
  git config --global init.defaultBranch main
  git config --global advice.detachedHead false

  # 清掉可能影響情境偵測與參數的環境變數。
  local name
  for name in $(compgen -e); do
    case "$name" in
      REVIEW_* | PLUGIN_* | CI | CI_* | GITHUB_* | GITLAB_* | DRONE | DRONE_* | CLAUDE_* | FAKE_CLAUDE_* | FAKE_CURL_*) unset "$name" ;;
    esac
  done
  export CLAUDE_CODE_OAUTH_TOKEN="secret-claude-token-XYZ"
  export FAKE_CLAUDE_STREAM="$FIXTURES/real-medium.jsonl"
}

common_teardown() {
  rm -rf "$TEST_TMP"
}

# 建立遠端（bare）與工作目錄：main 上有基底 commit，feat 分支多一個變更並已取出。
make_repo() {
  ORIGIN="$TEST_TMP/origin.git"
  WORK="$TEST_TMP/work"
  git init -q --bare "$ORIGIN"
  git clone -q "$ORIGIN" "$WORK" 2> /dev/null
  (
    cd "$WORK" || exit 1
    echo base > base.txt
    git add . && git commit -qm base && git push -q origin HEAD:main
    git checkout -qb feat
    echo change > feature.txt
    git add . && git commit -qm "add feature" && git push -q origin feat
    git fetch -q origin
  )
  HEAD_SHA="$(git -C "$WORK" rev-parse HEAD)"
  BASE_SHA="$(git -C "$WORK" rev-parse origin/main)"
}

# 在 main 上加一個 feat 分岔之後的 commit。
advance_main() {
  local other="$TEST_TMP/other"
  git clone -q "$ORIGIN" "$other" 2> /dev/null
  (
    cd "$other" || exit 1
    git checkout -q main
    echo later > later.txt
    git add . && git commit -qm "later on main" && git push -q origin main
  )
  git -C "$WORK" fetch -q origin
}

gitlab_ci_env() {
  export GITLAB_CI=true
  export CI_MERGE_REQUEST_IID=42
  export CI_API_V4_URL=https://gitlab.example.com/api/v4
  export CI_PROJECT_ID=7
  export CI_MERGE_REQUEST_TITLE="Add feature"
  export CI_MERGE_REQUEST_SOURCE_BRANCH_NAME=feat
  export CI_MERGE_REQUEST_TARGET_BRANCH_NAME=main
  export CI_COMMIT_SHA="${HEAD_SHA:-abcdef1234567890}"
  export GITLAB_TOKEN=secret-gitlab-token-XYZ
}

claude_calls() {
  if [ -f "$FAKE_LOG_DIR/claude.calls" ]; then wc -l < "$FAKE_LOG_DIR/claude.calls" | tr -d ' '; else echo 0; fi
}

curl_calls() {
  cat "$FAKE_LOG_DIR/curl.calls" 2> /dev/null || true
}

# 在工作目錄中執行 review。
run_review() {
  cd "$WORK" || return 1
  run "$REVIEW" "$@"
}
