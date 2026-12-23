# shellcheck shell=bash disable=SC2034
# 外部參數的讀取與驗證。

# 正式名稱沒有值時，採用 PLUGIN_ 同義名稱的值。
_config_alias() {
  local name="$1" alt="$2"
  if [ -z "${!name:-}" ] && [ -n "${!alt:-}" ]; then
    printf -v "$name" '%s' "${!alt}"
  fi
}

config_load() {
  _config_alias CLAUDE_CODE_OAUTH_TOKEN PLUGIN_CLAUDE_TOKEN
  _config_alias REVIEW_MODEL PLUGIN_MODEL
  _config_alias REVIEW_EFFORT PLUGIN_EFFORT
  _config_alias REVIEW_LANGUAGE PLUGIN_LANGUAGE
  _config_alias REVIEW_PLATFORM_TOKEN PLUGIN_PLATFORM_TOKEN
  _config_alias REVIEW_PLATFORM PLUGIN_PLATFORM
  _config_alias REVIEW_DRY_RUN PLUGIN_DRY_RUN

  REVIEW_MODEL="${REVIEW_MODEL:-sonnet}"
  REVIEW_EFFORT="${REVIEW_EFFORT:-medium}"
  REVIEW_LANGUAGE="${REVIEW_LANGUAGE:-zh-TW}"
  REVIEW_PLATFORM="${REVIEW_PLATFORM:-}"
  REVIEW_PLATFORM_TOKEN="${REVIEW_PLATFORM_TOKEN:-}"
  REVIEW_DRY_RUN="${REVIEW_DRY_RUN:-false}"
}

# Claude token 的檢查與其他參數分開：不需要審查的事件（例如 push）要能先被略過。
config_require_claude_token() {
  if [ -z "${CLAUDE_CODE_OAUTH_TOKEN:-}" ]; then
    die "缺少 CLAUDE_CODE_OAUTH_TOKEN（請提供 claude setup-token 產生的 token）"
  fi
  export CLAUDE_CODE_OAUTH_TOKEN
}

config_validate() {
  case "$REVIEW_MODEL" in
    fable | opus | sonnet | haiku) ;;
    *)
      [[ "$REVIEW_MODEL" =~ ^claude-[a-z0-9.-]+$ ]] \
        || die "REVIEW_MODEL 必須是 fable、opus、sonnet、haiku，或完整的模型 ID（claude-...），收到：$REVIEW_MODEL"
      ;;
  esac

  case "$REVIEW_EFFORT" in
    low | medium | high | xhigh | max) ;;
    *) die "REVIEW_EFFORT 必須是 low、medium、high、xhigh、max 其中之一，收到：$REVIEW_EFFORT" ;;
  esac

  [[ "$REVIEW_LANGUAGE" =~ ^[A-Za-z]{2,3}(-[A-Za-z0-9]{1,8})*$ ]] \
    || die "REVIEW_LANGUAGE 必須是語系代碼（例如 zh-TW、en），收到的值不符合格式"

  case "$REVIEW_PLATFORM" in
    "" | github | gitlab) ;;
    *) die "REVIEW_PLATFORM 必須是 github 或 gitlab，收到：$REVIEW_PLATFORM" ;;
  esac

  case "$(printf '%s' "$REVIEW_DRY_RUN" | tr '[:upper:]' '[:lower:]')" in
    true | 1 | yes | on) REVIEW_DRY_RUN=true ;;
    false | 0 | no | off) REVIEW_DRY_RUN=false ;;
    *) die "REVIEW_DRY_RUN 必須是 true 或 false，收到：$REVIEW_DRY_RUN" ;;
  esac
}

# 依平台決定留言用的 token，結果放在 RV_PLATFORM_TOKEN（可能為空）。
config_resolve_platform_token() {
  RV_PLATFORM_TOKEN="$REVIEW_PLATFORM_TOKEN"
  if [ -z "$RV_PLATFORM_TOKEN" ]; then
    case "$RV_PLATFORM" in
      github) RV_PLATFORM_TOKEN="${GITHUB_TOKEN:-}" ;;
      gitlab) RV_PLATFORM_TOKEN="${GITLAB_TOKEN:-}" ;;
    esac
  fi
}

config_require_platform_token() {
  if [ -z "${RV_PLATFORM_TOKEN:-}" ]; then
    case "$RV_PLATFORM" in
      github) die "缺少 Git 平台 token，請設定 REVIEW_PLATFORM_TOKEN 或 GITHUB_TOKEN" ;;
      *) die "缺少 Git 平台 token，請設定 REVIEW_PLATFORM_TOKEN 或 GITLAB_TOKEN" ;;
    esac
  fi
}
