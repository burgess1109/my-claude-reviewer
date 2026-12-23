# syntax=docker/dockerfile:1
FROM node:22-slim AS runtime

# Claude Code 的版本固定：code-review skill 回報 findings 的格式不是公開的穩定介面，
# 升級時要重新錄製 tests/fixtures 並跑過測試。
ARG CLAUDE_CODE_VERSION=2.1.353

RUN apt-get update \
    && apt-get install -y --no-install-recommends git curl jq ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && npm install -g "@anthropic-ai/claude-code@${CLAUDE_CODE_VERSION}" \
    && npm cache clean --force \
    && git config --system --add safe.directory '*'

COPY bin/ /opt/reviewer/bin/
COPY lib/ /opt/reviewer/lib/
COPY templates/ /opt/reviewer/templates/
COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
RUN ln -s /opt/reviewer/bin/review /usr/local/bin/review

ENTRYPOINT ["docker-entrypoint.sh"]

# 測試用：在與正式 image 相同的環境中執行 bats 與 shellcheck。
FROM runtime AS test
RUN apt-get update \
    && apt-get install -y --no-install-recommends bats shellcheck make \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY . /src
ENTRYPOINT []
CMD ["make", "check"]

# 預設的建置目標是正式 image。
FROM runtime
