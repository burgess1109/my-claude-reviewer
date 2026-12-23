# 把 findings 陣列排成 Markdown 留言。
# 輸入：findings 陣列。參數：$t（固定文字）、$effort、$model、$cost（字串，可為空）、$commit。

def money:
  (. * 100 | round) as $c
  | "\($c / 100 | floor).\($c % 100 | tostring | if length < 2 then "0" + . else . end)";

def location:
  if (.file // "") == "" then ""
  else "`" + .file + (if .line != null then ":" + (.line | tostring) else "" end) + "`"
  end;

# GitLab 會把留言中行首的 /指令（例如 /approve、/merge）當成 quick action 執行。
# findings 的文字來自模型，可能照抄 MR 的內容，所以把程式碼區塊以外、行首的斜線轉義。
#
# 「程式碼區塊」採最保守的認定，只有各種解讀都一致的形式才算：開頭是行首剛好三個反引號
# （可接語言名稱），而且之後第一個只由反引號組成的行剛好是 ```。其他寫法（~~~、縮排的圍欄、
# 四個以上的反引號、沒有結尾的圍欄）一律當成一般文字處理，裡面行首的斜線也會被轉義，
# 代價只是程式碼中多顯示一個反斜線。
def neutralize:
  split("\n") as $l
  | reduce range(0; $l | length) as $i ({code_until: -1, out: []};
      $l[$i] as $line
      | if $i <= .code_until then .out += [$line]
        elif ($line | test("^```[^`]*$")) then
          (first(range($i + 1; $l | length) | select($l[.] | test("^ {0,3}`{3,}\\s*$"))) // -1) as $close
          | (if $close > 0 and $l[$close] == "```" then .code_until = $close else . end)
          | .out += [$line]
        elif ($line | test("^\\s*/[A-Za-z]")) then .out += [$line | sub("/"; "\\/")]
        else .out += [$line]
        end)
  | .out | join("\n");

def oneline: gsub("\\s*\n\\s*"; " ");

def item($n):
  ([location, (.short_summary // "" | oneline)] | map(select(. != "")) | join(" — ")) as $head
  | [ "**\($n).** " + $head | sub(" +$"; "") ]
    + (if (.summary // "") != "" then [.summary | neutralize] else [] end)
    + (if (.failure_scenario // "") != ""
       then ["> **" + $t.failure_scenario + "**：" + (.failure_scenario | gsub("\n"; "\n> "))]
       else [] end)
  | join("\n\n");

def items:
  to_entries | map(.key as $i | .value | item($i + 1)) | join("\n\n");

def section($title):
  if length == 0 then empty
  else "### " + $title + "（" + (length | tostring) + "）\n\n" + items
  end;

def body:
  if length == 0 then $t.no_findings
  elif any(.[]; .severity != null) then
    [ (map(select(.severity == "important")) | section($t.group_important)),
      (map(select(.severity == "pre_existing")) | section($t.group_pre_existing)),
      (map(select(.severity == "nit")) | section($t.group_nit)),
      (map(select(.severity as $s | ["important", "pre_existing", "nit"] | index($s) | not))
        | section($t.group_other))
    ] | join("\n\n")
  else items
  end;

def footer:
  ( if $cost == "" then $t.cost_unknown
    else "US$" + ($cost | tonumber | money) + "（" + $t.cost_note + "）"
    end ) as $c
  | "---\n_" + $t.generated + "_\n\n_"
    + ([ $t.effort + " " + $effort,
         $t.model + " " + $model,
         $t.cost + " " + $c ]
       + (if $commit != "" then [$t.commit + " " + $commit[0:8]] else [] end)
       | join("｜"))
    + "_";

"## " + $t.title + "\n\n" + body + "\n\n" + footer
