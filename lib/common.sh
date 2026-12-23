# shellcheck shell=bash
# 共用的輸出與輔助函式。訊息一律寫到標準錯誤，標準輸出保留給 review 內容。

log() {
  printf '%s\n' "$*" >&2
}

die() {
  printf '錯誤：%s\n' "$*" >&2
  exit 1
}

# 輸出略過的原因並以成功狀態結束。
skip() {
  printf '略過：%s\n' "$*" >&2
  exit 0
}

# 從網址取出 scheme://host。
url_origin() {
  local url="$1"
  if [[ "$url" =~ ^(https?)://([^/]+) ]]; then
    printf '%s://%s' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
  fi
}

# 從網址取出主機名稱。
url_host() {
  local url="$1"
  if [[ "$url" =~ ^https?://([^/]+) ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
  fi
}

# 依平台與站台位址組出 API 位址。
api_url_for() {
  local platform="$1" origin="$2"
  case "$platform" in
    github)
      if [ "$origin" = "https://github.com" ]; then
        printf 'https://api.github.com'
      elif [[ "$origin" =~ ^https://([A-Za-z0-9-]+\.ghe\.com)$ ]]; then
        # GitHub Enterprise Cloud（資料落地）的 API 在 api.<tenant>.ghe.com。
        printf 'https://api.%s' "${BASH_REMATCH[1]}"
      else
        printf '%s/api/v3' "$origin"
      fi
      ;;
    gitlab) printf '%s/api/v4' "$origin" ;;
  esac
}

# 判定 Drone／Woodpecker 的 Git 平台：明確指定 > forge 類型 > 主機名稱。
resolve_platform() {
  local forge_type="$1" host="$2"
  if [ -n "${REVIEW_PLATFORM:-}" ]; then
    printf '%s' "$REVIEW_PLATFORM"
    return 0
  fi
  if [ -n "$forge_type" ]; then
    case "$forge_type" in
      github | gitlab) printf '%s' "$forge_type"; return 0 ;;
      *) die "目前只支援 GitHub 與 GitLab，這個 CI 回報的 forge 類型是「$forge_type」" ;;
    esac
  fi
  case "$host" in
    github.com) printf 'github' ;;
    gitlab.com) printf 'gitlab' ;;
    *) die "無法從主機「${host:-未知}」判定 Git 平台，請設定 REVIEW_PLATFORM（github 或 gitlab）" ;;
  esac
}

# 檢查解析出的必要內容是否齊全。
require_context() {
  local missing=() name
  for name in RV_PLATFORM RV_API_URL RV_PROJECT RV_NUMBER RV_TARGET_BRANCH; do
    [ -n "${!name:-}" ] || missing+=("$name")
  done
  if [ "${#missing[@]}" -gt 0 ]; then
    die "$RV_CONTEXT 情境缺少必要資訊：${missing[*]}"
  fi
}

# 以 Git 平台 token 執行 git。認證資訊只透過環境變數傳給 git，不放在指令引數中。
git_with_token() {
  (
    if [ -n "${RV_PLATFORM_TOKEN:-}" ]; then
      auth="$("${RV_PLATFORM}_clone_auth" | base64 | tr -d '\n')"
      export GIT_CONFIG_COUNT=1
      export GIT_CONFIG_KEY_0=http.extraHeader
      export GIT_CONFIG_VALUE_0="Authorization: Basic $auth"
    fi
    export GIT_TERMINAL_PROMPT=0
    git "$@"
  )
}
