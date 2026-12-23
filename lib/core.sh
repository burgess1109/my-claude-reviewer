# shellcheck shell=bash disable=SC2034
# 審查核心：準備比較基準、執行 code-review skill、解析執行結果。

# Claude 審查時可用的工具：讀取、搜尋，以及唯讀用途的 git 子指令。
# 不開放整個 git：git 可以透過 -c alias、外部 diff 等方式執行任意程式。
CORE_ALLOWED_TOOLS="Read,Grep,Glob,Bash(git diff:*),Bash(git log:*),Bash(git show:*),Bash(git status:*),Bash(git blame:*),Bash(git merge-base:*),Bash(git rev-parse:*),Bash(git ls-files:*)"
# 不讓讀取類工具接觸其他程序的環境變數。
CORE_DISALLOWED_TOOLS="Read(//proc/**)"

# 找出目標分支可用的 ref。優先使用遠端的狀態：有些 CI（例如 Drone）會把 PR 合併進
# 本地的目標分支，本地分支因此不能當作比較基準，只在完全取不到遠端時才退而使用。
# 沒有認證資訊的 fetch 失敗時（例如 Woodpecker 的私有 repo），改用 Git 平台 token 再試一次。
_core_target_ref() {
  local target="$RV_TARGET_BRANCH" errlog="$RV_TMP/fetch.err"
  local spec="+refs/heads/$target:refs/remotes/origin/$target"
  if git rev-parse -q --verify "refs/remotes/origin/$target" > /dev/null; then
    printf 'origin/%s' "$target"
    return 0
  fi
  if GIT_TERMINAL_PROMPT=0 git fetch -q origin "$spec" 2> "$errlog"; then
    printf 'origin/%s' "$target"
    return 0
  fi
  if [ -n "${RV_PLATFORM_TOKEN:-}" ] && git_with_token fetch -q origin "$spec" 2>> "$errlog"; then
    printf 'origin/%s' "$target"
    return 0
  fi
  if git rev-parse -q --verify "refs/heads/$target" > /dev/null; then
    printf '%s' "$target"
    return 0
  fi
  return 1
}

# 進入工作目錄並算出分岔點。沒有任何變更時直接略過。
core_prepare() {
  cd "${RV_WORKDIR:-$PWD}" || die "無法進入工作目錄"
  git rev-parse --git-dir > /dev/null 2>&1 || die "工作目錄不是 git repo，請確認 CI 有 checkout 程式碼"

  local ref
  if ! ref="$(_core_target_ref)"; then
    [ -s "$RV_TMP/fetch.err" ] && sed 's/^/git：/' "$RV_TMP/fetch.err" >&2
    die "取不到目標分支 $RV_TARGET_BRANCH：本地沒有這個分支，從遠端取得也失敗（git 的訊息如上）。請確認 CI 使用完整的 clone，且 Git 平台 token 有讀取 repo 的權限"
  fi
  RV_BASE_SHA="$(git merge-base "$ref" HEAD 2> /dev/null)" \
    || die "無法計算與目標分支 $RV_TARGET_BRANCH 的分岔點，請確認 CI 使用完整的 clone（不要淺層 clone）"

  RV_ORIG_HEAD="$(git rev-parse HEAD)"
  [ -n "${RV_HEAD_SHA:-}" ] || RV_HEAD_SHA="$RV_ORIG_HEAD"
  if git diff --quiet "$RV_BASE_SHA" HEAD; then
    skip "來源分支相對於目標分支 $RV_TARGET_BRANCH 沒有變更"
  fi
}

# 把 HEAD 與 origin/HEAD 還原到審查前的狀態（core_run 會暫時移動它們）。
core_restore() {
  if [ -n "${RV_RESTORE_HEAD:-}" ]; then
    git reset -q --soft "$RV_RESTORE_HEAD" 2> /dev/null || true
    RV_RESTORE_HEAD=""
  fi
  case "${RV_RESTORE_ORIGIN_HEAD:-}" in
    "") ;;
    none) git update-ref -d --no-deref refs/remotes/origin/HEAD 2> /dev/null || true ;;
    sym:*)
      git update-ref -d --no-deref refs/remotes/origin/HEAD 2> /dev/null || true
      git symbolic-ref refs/remotes/origin/HEAD "${RV_RESTORE_ORIGIN_HEAD#sym:}" 2> /dev/null || true
      ;;
    sha:*) git update-ref --no-deref refs/remotes/origin/HEAD "${RV_RESTORE_ORIGIN_HEAD#sha:}" 2> /dev/null || true ;;
  esac
  RV_RESTORE_ORIGIN_HEAD=""
}

# skill 除了待提交的變更，還會看 origin/HEAD...HEAD。MR 的目標不是預設分支時，
# 那個範圍會帶出目標分支本身的變更，所以審查期間把 origin/HEAD 暫時指到分岔點。
_core_pin_origin_head() {
  local saved
  if saved="$(git symbolic-ref -q refs/remotes/origin/HEAD)"; then
    RV_RESTORE_ORIGIN_HEAD="sym:$saved"
    git symbolic-ref -d refs/remotes/origin/HEAD
  elif saved="$(git rev-parse -q --verify refs/remotes/origin/HEAD)"; then
    RV_RESTORE_ORIGIN_HEAD="sha:$saved"
  else
    RV_RESTORE_ORIGIN_HEAD="none"
  fi
  git update-ref --no-deref refs/remotes/origin/HEAD "$RV_BASE_SHA"
}

# 列出不該讓 Claude 看到的環境變數：PLUGIN_ 設定與各種憑證。Claude 自己的 token 必須保留。
_core_secret_env_names() {
  local name
  for name in $(compgen -e); do
    case "$name" in
      CLAUDE_CODE_OAUTH_TOKEN) ;;
      PLUGIN_* | REVIEW_PLATFORM_TOKEN | *TOKEN* | *PASSWORD* | *SECRET* | *NETRC* | *CREDENTIAL* | *_KEY) printf '%s\n' "$name" ;;
    esac
  done
}

# 結構化結果的格式。skill 在非互動模式下不一定會呼叫自己的回報工具（實測只以文字回覆），
# 所以用 --json-schema 要求以這個格式輸出；欄位與 skill 回報工具的欄位相同。
_core_findings_schema() {
  jq -cn --arg lang "$REVIEW_LANGUAGE" '
    ("Written in the language with BCP 47 tag \($lang). ") as $l
    | {type: "object", required: ["findings"], properties: {findings: {
        type: "array",
        description: "Verified findings, most severe first. Empty when the review finds no issues. Each finding covers exactly one defect at one location; report separate defects as separate findings instead of folding them into another finding.",
        items: {type: "object", required: ["file", "severity", "short_summary", "summary"], properties: {
          file: {type: "string", description: "Repo-relative path"},
          line: {type: "integer", description: "1-indexed line the finding anchors to"},
          severity: {type: "string", enum: ["important", "pre_existing", "nit"],
            description: "important: a bug the change adds or makes worse; pre_existing: a bug that was there before the change; nit: a minor issue"},
          category: {type: "string"},
          short_summary: {type: "string", description: ($l + "One-line title of the defect, at most 60 characters.")},
          summary: {type: "string", description: ($l + "Statement of the defect and how to fix it.")},
          failure_scenario: {type: "string", description: ($l + "Concrete inputs or state that lead to the wrong result.")}
        }}}}}'
}

# 執行 code-review skill，結果寫到 $RV_TMP/findings.json 與 RV_COST。
#
# skill 審查的是「目前的 diff」。這裡把 HEAD 暫時移到分岔點，讓 MR／PR 的全部變更
# 成為待提交的變更，審查結束後再移回去；工作目錄的檔案內容不會改變。
#
# 工作目錄的內容由 MR／PR 的作者控制，所以：
# - 只載入使用者層級的設定（--setting-sources user），不載入專案內的 .claude/settings.json，
#   否則 MR 可以用 hook 或權限設定執行任意指令。CLAUDE.md 不受這個旗標影響，仍會載入。
# - Git 平台 token 等憑證不放進 Claude 的環境變數。
core_run() {
  local stream="$RV_TMP/claude.jsonl" errlog="$RV_TMP/claude.err" events="$RV_TMP/events.json"
  local instruction schema status=0 name
  local -a scrub=()
  instruction="The staged changes in this working tree are the complete change set of the merge request under review. Review exactly those changes. Report the result through the structured output: one entry per finding, in the order of severity, or an empty findings array when the review finds no issues. Every human-readable text field (summary, short_summary, failure_scenario) MUST be written in the language with BCP 47 tag '$REVIEW_LANGUAGE'. Keep code identifiers, file paths and quoted code unchanged."
  schema="$(_core_findings_schema)"
  while IFS= read -r name; do
    [ -n "$name" ] && scrub+=(-u "$name")
  done < <(_core_secret_env_names)

  RV_RESTORE_HEAD="$RV_ORIG_HEAD"
  git reset -q --soft "$RV_BASE_SHA"
  _core_pin_origin_head

  log "執行 code-review（等級 $REVIEW_EFFORT，模型 $REVIEW_MODEL，語系 $REVIEW_LANGUAGE）"
  env "${scrub[@]}" claude -p "/code-review $REVIEW_EFFORT" \
    --model "$REVIEW_MODEL" \
    --setting-sources user \
    --append-system-prompt "$instruction" \
    --allowedTools "$CORE_ALLOWED_TOOLS" \
    --disallowedTools "$CORE_DISALLOWED_TOOLS" \
    --json-schema "$schema" \
    --output-format stream-json --verbose \
    < /dev/null > "$stream" 2> "$errlog" || status=$?
  core_restore

  if [ "$status" -ne 0 ]; then
    tail -n 20 "$errlog" >&2
    die "Claude 執行失敗（狀態 $status）"
  fi

  # 逐行解析，略過不是 JSON 的行。
  jq -R 'fromjson? // empty' "$stream" | jq -s '.' > "$events"

  if [ "$(jq '[.[] | select(.type == "result" and .is_error == true)] | length' "$events")" -gt 0 ]; then
    jq -r '.[] | select(.type == "result") | .result // empty' "$events" >&2
    die "Claude 回報執行錯誤"
  fi

  jq '[.[] | select(.type == "assistant") | .message.content[]?
        | select(.type == "tool_use" and (.name == "StructuredOutput" or .name == "ReportFindings"))
        | .input.findings | select(type == "array")]
      | last' "$events" > "$RV_TMP/findings.json"
  if [ "$(jq -r 'type' "$RV_TMP/findings.json")" != "array" ]; then
    # 把 Claude 最後的回覆與被拒絕的工具呼叫印出來，否則無從判斷原因。
    log "Claude 最後的回覆："
    jq -r '[.[] | select(.type == "result") | .result | select(type == "string")] | last // "（沒有內容）"
           | .[0:2000]' "$events" | sed 's/^/  /' >&2
    jq -r '[.[] | select(.type == "result") | .permission_denials[]?
            | "  被拒絕的工具呼叫：\(.tool_name // "?") \(.tool_input.command // .tool_input.file_path // "")"]
           | unique | .[]' "$events" >&2
    jq -r '([.[] | select(.type == "system" and .subtype == "init")] | first) as $init
           | "  Claude Code 版本：\($init.claude_code_version // "未知")",
             "  呼叫過的工具：" + ([.[] | select(.type == "assistant") | .message.content[]?
               | select(.type == "tool_use") | .name] | join(", "))' "$events" >&2
    if jq -e '[.[] | select(.type == "result") | .result | select(type == "string")] | last // ""
              | test("Failed to authenticate|API Error: 401")' "$events" > /dev/null; then
      die "Claude 認證失敗：CLAUDE_CODE_OAUTH_TOKEN 無效或已過期，請以 claude setup-token 重新產生"
    fi
    die "無法取得審查結果：Claude 沒有回報結構化的 findings"
  fi

  RV_COST="$(jq -r '[.[] | select(.type == "result") | .total_cost_usd | select(type == "number")] | last // empty' "$events")"
  # 被拒絕的工具呼叫不影響結果，但列出來可以判斷允許的工具清單是否足夠。
  jq -r '[.[] | select(.type == "result") | .permission_denials[]?
          | "被拒絕的工具呼叫：\(.tool_name // "?") \(.tool_input.command // .tool_input.file_path // "")"]
         | unique | .[]' "$events" >&2
  log "審查完成：$(jq 'length' "$RV_TMP/findings.json") 項 findings$(jq -r '[.[] | select(.type == "result") | .duration_ms | select(type == "number")] | last // empty | "，耗時 \(. / 1000 | round) 秒"' "$events")"
}
