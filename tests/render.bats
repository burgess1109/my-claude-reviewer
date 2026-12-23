#!/usr/bin/env bats
# review-publishing：由 findings 產生留言內容。

load helper

setup() {
  common_setup
  # shellcheck source=/dev/null
  . "$RV_HOME/lib/render.sh"
  REVIEW_LANGUAGE=zh-TW REVIEW_EFFORT=medium REVIEW_MODEL=sonnet RV_COST=0.81 RV_HEAD_SHA=abc1234def5678
  OUT="$TEST_TMP/comment.md"
}
teardown() { common_teardown; }

findings() {
  printf '%s' "$1" > "$TEST_TMP/findings.json"
  render_comment "$TEST_TMP/findings.json" "$OUT"
}

@test "zh-TW 使用繁體中文的固定文字" {
  findings '[{"file":"a.py","line":3,"severity":"important","short_summary":"標題","summary":"說明","failure_scenario":"情境"}]'
  grep -q "這次變更造成的問題" "$OUT"
  grep -q "失敗情境" "$OUT"
  grep -q "等級 medium" "$OUT"
}

@test "en 使用英文的固定文字" {
  REVIEW_LANGUAGE=en
  findings '[{"file":"a.py","line":3,"severity":"important","summary":"s","failure_scenario":"f"}]'
  grep -q "Issues introduced by this change" "$OUT"
  grep -q "Failure scenario" "$OUT"
}

@test "沒有內建固定文字的語系退回英文，findings 內文不變" {
  REVIEW_LANGUAGE=ja
  findings '[{"file":"a.py","line":3,"severity":"important","summary":"日本語の説明"}]'
  grep -q "Issues introduced by this change" "$OUT"
  grep -q "日本語の説明" "$OUT"
}

@test "欄位齊全的 finding 顯示全部資訊" {
  findings '[{"file":"src/a.py","line":13,"severity":"important","short_summary":"索引越界","summary":"完整說明","failure_scenario":"輸入空清單"}]'
  grep -qF '`src/a.py:13`' "$OUT"
  grep -q "索引越界" "$OUT"
  grep -q "完整說明" "$OUT"
  grep -q "輸入空清單" "$OUT"
}

@test "缺少行號與失敗情境時省略，沒有空白欄位" {
  findings '[{"file":"a.py","summary":"只有檔案與說明"}]'
  grep -qF '`a.py`' "$OUT"
  ! grep -q "a.py:" "$OUT"
  ! grep -q "失敗情境" "$OUT"
  ! grep -q "null" "$OUT"
  ! grep -q " — *$" "$OUT"
}

@test "只列出有項目的區塊，順序為這次變更、既有問題、小問題" {
  findings '[{"file":"a","severity":"important","summary":"A1"},{"file":"b","severity":"important","summary":"A2"},{"file":"c","severity":"pre_existing","summary":"P1"}]'
  local imp pre
  imp="$(grep -n "這次變更造成的問題（2）" "$OUT" | cut -d: -f1)"
  pre="$(grep -n "既有問題（1）" "$OUT" | cut -d: -f1)"
  [ "$imp" -lt "$pre" ]
  ! grep -q "小問題" "$OUT"
}

@test "區塊內維持輸入的順序" {
  findings '[{"file":"x","severity":"nit","summary":"N1"},{"file":"y","severity":"important","summary":"FIRST"},{"file":"z","severity":"important","summary":"SECOND"}]'
  local first second nit
  first="$(grep -n "FIRST" "$OUT" | cut -d: -f1)"
  second="$(grep -n "SECOND" "$OUT" | cut -d: -f1)"
  nit="$(grep -n "N1" "$OUT" | cut -d: -f1)"
  [ "$first" -lt "$second" ]
  [ "$second" -lt "$nit" ]
}

@test "全部沒有嚴重度時不分組，依原順序列出" {
  findings '[{"file":"a","summary":"ONE"},{"file":"b","summary":"TWO"}]'
  ! grep -q "^### " "$OUT"
  [ "$(grep -n "ONE" "$OUT" | cut -d: -f1)" -lt "$(grep -n "TWO" "$OUT" | cut -d: -f1)" ]
}

@test "部分沒有嚴重度的項目不會遺失" {
  findings '[{"file":"a","severity":"important","summary":"HAS"},{"file":"b","summary":"MISSING"}]'
  grep -q "HAS" "$OUT"
  grep -q "MISSING" "$OUT"
}

@test "沒有 findings 時說明沒有發現問題" {
  findings '[]'
  grep -q "沒有發現需要修改的地方" "$OUT"
  grep -q "等級 medium" "$OUT"
}

@test "結尾包含等級、模型、估算金額與 commit" {
  findings '[]'
  grep -q "等級 medium" "$OUT"
  grep -q "模型 sonnet" "$OUT"
  grep -qF 'US$0.81' "$OUT"
  grep -q "依 API 定價換算" "$OUT"
  grep -q "commit abc1234d" "$OUT"
  grep -q "自動產生" "$OUT"
}

@test "金額四捨五入到小數兩位並補零" {
  RV_COST=0.21033780000000002
  findings '[]'
  grep -qF 'US$0.21' "$OUT"
  RV_COST=1.5
  findings '[]'
  grep -qF 'US$1.50' "$OUT"
  RV_COST=0.005
  findings '[]'
  grep -qF 'US$0.01' "$OUT"
}

@test "金額未知時顯示為無法取得，其餘資訊照常" {
  RV_COST=""
  findings '[]'
  grep -q "估算用量 無法取得" "$OUT"
  grep -q "模型 sonnet" "$OUT"
  ! grep -qF 'US$' "$OUT"
}

@test "相同輸入產生逐位元組相同的留言" {
  local json='[{"file":"a.py","line":1,"severity":"important","short_summary":"t","summary":"s","failure_scenario":"f"},{"file":"b.py","severity":"nit","summary":"n"}]'
  findings "$json"
  cp "$OUT" "$TEST_TMP/first.md"
  findings "$json"
  cmp "$OUT" "$TEST_TMP/first.md"
}

@test "含 Markdown 特殊字元與換行的內容不會破壞結構" {
  findings '[{"file":"a_b*.py","line":2,"severity":"important","short_summary":"use `x|y` | pipe","summary":"line1\n\n```py\ncode()\n```\n# not a heading owner","failure_scenario":"first\nsecond"}]'
  grep -qF 'a_b*.py:2' "$OUT"
  grep -qF 'code()' "$OUT"
  grep -q "^> second" "$OUT"
  [ "$(grep -c "^## Claude Code Review" "$OUT")" -eq 1 ]
  [ "$(tail -1 "$OUT" | grep -c "等級 medium")" -eq 1 ]
}

@test "真實輸出的 findings 可以完整排版" {
  jq -s '[.[] | select(.type=="assistant") | .message.content[] | select(.name=="ReportFindings") | .input.findings] | last' \
    "$FIXTURES/real-medium.jsonl" > "$TEST_TMP/findings.json"
  render_comment "$TEST_TMP/findings.json" "$OUT"
  grep -q "這次變更造成的問題（2）" "$OUT"
  grep -q "既有問題（1）" "$OUT"
  grep -q "小問題（1）" "$OUT"
}

@test "行首的斜線指令會被轉義，不會成為 GitLab 的 quick action" {
  findings '[{"file":"a.py","line":1,"severity":"important","short_summary":"標題\n/merge","summary":"說明\n/approve\n  /close\n結尾","failure_scenario":"情境\n/assign @someone"}]'
  ! grep -Eq "^[[:space:]]*/[a-z]" "$OUT"
  grep -qF '\/approve' "$OUT"
  grep -qF '\/close' "$OUT"
  grep -q "^> /assign" "$OUT"
  grep -q "標題 /merge" "$OUT"
}

@test "程式碼區塊內與不是指令形式的斜線維持原樣" {
  findings '[{"file":"a.py","severity":"important","summary":"前言\n```js\n/approve\n// comment\n```\n// 行首註解\n路徑 /usr/bin 在行中"}]'
  grep -qx "/approve" "$OUT"
  grep -qx "// comment" "$OUT"
  grep -qx "// 行首註解" "$OUT"
  grep -q "路徑 /usr/bin 在行中" "$OUT"
}

@test "不成對或形式特殊的圍欄不能讓斜線指令躲過轉義" {
  findings '[{"file":"a.py","severity":"important","summary":"一\n```\n```js\n```\n/approve\n```\n二\n    ```\n/merge\n三\n~~~\n/close\n~~~\n四\n````\n/assign me\n```\n五\n```\n/label x"}]'
  ! grep -Eq "^[[:space:]]*/[a-z]" "$OUT"
  for cmd in approve merge close assign label; do grep -qF "\\/$cmd" "$OUT"; done
}

@test "截斷後仍保留結尾的審查資訊" {
  jq -n '[range(0;40) | {file:"a.py",line:.,severity:"important",summary:("問題說明 " * 30)}]' > "$TEST_TMP/findings.json"
  render_comment "$TEST_TMP/findings.json" "$OUT"
  run render_truncate "$OUT" "$TEST_TMP/fitted.md" 3000
  [ "$status" -eq 0 ]
  [ "$(jq -Rs 'length' "$TEST_TMP/fitted.md")" -le 3000 ]
  grep -q "截斷" "$TEST_TMP/fitted.md"
  [ "$(tail -n 1 "$TEST_TMP/fitted.md")" = "$(tail -n 1 "$OUT")" ]
  tail -n 1 "$TEST_TMP/fitted.md" | grep -q "等級 medium｜模型 sonnet｜.*commit abc1234d"
  [ "$(grep -c "自動產生" "$TEST_TMP/fitted.md")" -eq 1 ]
}

@test "長度在上限內時不截斷" {
  findings '[]'
  run render_truncate "$OUT" "$TEST_TMP/fitted.md" 60000
  [ "$status" -eq 1 ]
  cmp "$OUT" "$TEST_TMP/fitted.md"
}

@test "超過上限時在行尾截斷、補上程式碼區塊結尾並加上說明" {
  {
    echo "## Claude Code Review"
    echo
    echo '```py'
    for i in $(seq 1 400); do echo "line $i of a very long code block 中文內容"; done
    echo '```'
  } > "$TEST_TMP/long.md"
  run render_truncate "$TEST_TMP/long.md" "$TEST_TMP/fitted.md" 2000
  [ "$status" -eq 0 ]
  [ "$(jq -Rs 'length' "$TEST_TMP/fitted.md")" -lt 2200 ]
  grep -q "截斷" "$TEST_TMP/fitted.md"
  [ "$(grep -c '^```' "$TEST_TMP/fitted.md")" -eq 2 ]
  # 截斷處是完整的一行。
  grep -q "^line [0-9]* of a very long code block 中文內容$" "$TEST_TMP/fitted.md"
  ! grep -q "中文內$" "$TEST_TMP/fitted.md"
}
