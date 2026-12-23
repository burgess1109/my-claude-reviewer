# shellcheck shell=bash
# 依 findings 以固定範本產生留言內容，不呼叫 Claude。

# 找出語系對應的固定文字；沒有內建時退回英文。
render_template_file() {
  local file="$RV_HOME/templates/$REVIEW_LANGUAGE.json"
  [ -f "$file" ] || file="$RV_HOME/templates/en.json"
  printf '%s' "$file"
}

# 用法：render_comment <findings.json> <輸出檔>
render_comment() {
  local findings="$1" out="$2"
  jq -r \
    --argjson t "$(cat "$(render_template_file)")" \
    --arg effort "$REVIEW_EFFORT" \
    --arg model "$REVIEW_MODEL" \
    --arg cost "${RV_COST:-}" \
    --arg commit "${RV_HEAD_SHA:-}" \
    -f "$RV_HOME/lib/render.jq" "$findings" > "$out"
}

# 把留言裁到 <上限> 個字元以內，寫到 <輸出檔>。有截斷時回傳 0，不需要截斷時回傳 1。
# 只截斷 findings 的部分，在行尾截斷；截斷處若在程式碼區塊內會補上結尾，
# 接著加上說明，結尾的審查資訊（等級、模型、估算金額、commit）保留。
render_truncate() {
  local in="$1" out="$2" max="$3" template
  if [ "$(jq -Rs 'length' "$in")" -le "$max" ]; then
    cp "$in" "$out"
    return 1
  fi
  template="$(render_template_file)"
  jq -Rsj --argjson max "$max" --argjson t "$(cat "$template")" '
    ("\n\n---\n_" + $t.generated) as $sep
    | split($sep) as $p
    | (if ($p | length) > 1
       then {body: ($p[:-1] | join($sep)), footer: ($sep + $p[-1])}
       else {body: ., footer: "\n"} end) as $d
    | ("\n\n_" + $t.truncated + "_") as $note
    | ([$max - ($d.footer | length) - ($note | length) - 8, 0] | max) as $room
    | $d.body[0:$room]
    | (if test("\n") then sub("\n[^\n]*$"; "") else . end)
    | (if ([splits("\n") | select(test("^\\s*```"))] | length) % 2 == 1 then . + "\n```" else . end)
    | . + $note + $d.footer
  ' "$in" > "$out"
  return 0
}
