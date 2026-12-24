# ─── 階段一：Build 階段 (Multi-stage Build) ───
# 使用官方 Maven + Eclipse Temurin 26 映像進行編譯（相容 linux/arm64）
FROM maven:3-eclipse-temurin-26 AS builder

WORKDIR /app

# 先複製 pom.xml 預先下載依賴以充分利用 Docker Layer 快取
COPY pom.xml .
RUN mvn dependency:go-offline -B

# 複製原始碼並打包可執行 JAR（單元測試於獨立驗收與 CI 階段執行）
COPY src ./src
RUN mvn clean package -DskipTests -B

# ─── 階段二：Runtime 階段（精簡非 root 執行環境） ───
# 使用 JRE Alpine 輕量映像，不包含開發編譯工具以縮小攻擊面
FROM eclipse-temurin:26-jre-alpine

WORKDIR /app

# 套用 Alpine 資安套件修補、建立非 root 專用帳號與群組（明確 UID/GID 1000，對齊 K8s SecurityContext），並寫入唯讀 Fail-Fast 啟動入口
RUN apk upgrade --no-cache \
 && addgroup -g 1000 -S appgroup && adduser -u 1000 -S appuser -G appgroup \
 && printf '%s\n' \
    '#!/bin/sh' \
    'set -eu' \
    'missing=""' \
    '[ -n "${REDIS_HOST:-}" ] || missing="${missing:+$missing, }REDIS_HOST"' \
    '[ -n "${REDIS_PORT:-}" ] || missing="${missing:+$missing, }REDIS_PORT"' \
    '[ -n "${REDIS_PASSWORD:-}" ] || missing="${missing:+$missing, }REDIS_PASSWORD"' \
    'if [ -n "$missing" ]; then' \
    '  echo "ERROR: Missing required environment variable(s): $missing" >&2' \
    '  exit 1' \
    'fi' \
    'exec java -XX:MaxRAMPercentage=75.0 -XX:InitialRAMPercentage=50.0 -Djava.io.tmpdir=/tmp -jar /app/app.jar "$@"' \
    > /app/docker-entrypoint.sh \
 && chmod 555 /app/docker-entrypoint.sh

# 以非 root 擁有權且唯讀權限複製建置產物，減少多餘映像層並相容 readOnlyRootFilesystem
COPY --from=builder --chown=1000:1000 --chmod=444 /app/target/*.jar /app/app.jar

# 切換為數值非 root 身分執行（滿足 K8s runAsNonRoot: true）
USER 1000:1000

EXPOSE 8080

# 容器存活檢查（僅探測 liveness，避免外部依賴短暫異常誤殺容器）
HEALTHCHECK --interval=30s --timeout=3s --start-period=30s --retries=3 \
  CMD wget -q --spider http://127.0.0.1:8080/actuator/health/liveness || exit 1

# 使用 exec 形式入口：先驗證必要環境變數（Fail-Fast），再以 exec java 成為 PID 1 接收 SIGTERM
ENTRYPOINT ["/app/docker-entrypoint.sh"]
