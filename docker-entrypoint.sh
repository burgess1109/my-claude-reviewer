#!/usr/bin/env bash
# 沒有引數或引數是網址時執行 review；其他情況執行傳入的指令，
# 讓會以自己的 shell 啟動容器的 CI（例如 GitLab CI）也能使用這個 image。
set -e

if [ $# -eq 0 ]; then
  exec review
fi
case "$1" in
  http://* | https://* | -h | --help) exec review "$@" ;;
  *) exec "$@" ;;
esac
