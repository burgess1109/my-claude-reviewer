IMAGE ?= my-claude-reviewer
SHELL_FILES = bin/review docker-entrypoint.sh lib/*.sh lib/context/*.sh lib/platform/*.sh tests/bin/* tests/*.bash

.PHONY: build test lint check unit shellcheck

# 建置正式 image。
build:
	docker build -t $(IMAGE) .

# 在容器內執行測試與靜態檢查（本機不需要安裝 bats 或 shellcheck）。
test:
	docker build --target test -t $(IMAGE):test .
	docker run --rm $(IMAGE):test make unit

lint:
	docker build --target test -t $(IMAGE):test .
	docker run --rm $(IMAGE):test make shellcheck

# 以下目標在已安裝 bats 與 shellcheck 的環境中直接執行。
check: shellcheck unit

unit:
	bats tests

shellcheck:
	shellcheck -x $(SHELL_FILES)
