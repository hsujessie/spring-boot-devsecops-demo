# `spring-boot-demo` v1 → v2 GitOps 演進計畫

> 本檔為 DevOps 實作與驗證的輕量追蹤清單。每個階段開始前先確認架構決策，實作後透過獨立 `sub-agent` 或獨立對話逐項驗收並填寫狀態（`PASS` / `FAIL` / `BLOCKED` / `NOT RUN`）。

## 1. 架構決策紀錄（開工前拍板）

| 決策項目 | 選項範例 | 決定結果 | 決定日期 |
|---|---|---|---|
| Spring Boot 建置工具與 Java 版本 | Maven (`./mvnw`) / Gradle (`./gradlew`)、Java 17 / 21 | Maven (`./mvnw`, 3.9.16)、Java 26（Spring Boot 4.1.0） | 2026-12-23 |
| Container Registry | GHCR (`ghcr.io/<owner>/spring-boot-demo`) / Docker Hub / 本機 OrbStack | GHCR (`ghcr.io/hsujessie/spring-boot-devsecops-demo`) | 2026-12-23 |
| 映像架構支援 | 僅 `linux/arm64` / Multi-arch (`linux/arm64,linux/amd64`) | 僅 `linux/arm64` | 2026-12-23 |
| 資安掃描阻斷門檻（CI） | Trivy `CRITICAL,HIGH` 阻斷 / 僅 `CRITICAL` 阻斷 | 僅 `CRITICAL` 阻斷 | 2026-12-23 |
| Secret 管理方式 | 本機手動建立 K8s Secret / Sealed Secrets / External Secrets | 本機手動建立 K8s Secret | 2026-12-23 |
| Argo CD 同步策略 | Auto-Sync + Prune + Self-Heal / Manual Sync | Auto-Sync + Prune + Self-Heal | 2026-12-23 |
| Argo CD 追蹤分支與目錄 | `main` 分支 `charts/` 或獨立 `gitops/` 目錄 | `main` 分支獨立 `gitops/` 目錄 | 2026-12-23 |
| 目標 Kubernetes Namespace | 例如 `spring-boot-demo` | `spring-boot-demo` | 2026-12-23 |
| 既有附屬元件處理（Redis / ServiceMonitor / Tunnel） | 保留並加固 / 設成可開關 / 移出 | Redis 於 v2.0.0 保留並加固且設成可開關（`redis.enabled` 預設開啟）；ServiceMonitor 設成可開關（預設開啟）；Pinggy Tunnel 設成可開關（預設關閉） | 2026-12-24 |

---

## 2. 四階段實作與驗收清單

### 階段 1：容器化（Multi-stage 非 root + ARM64）

- [x] 新增 `.dockerignore`，排除 `.git/`、`target/`、本機設定與機密檔。
- [x] 盤點並升級既有 Multi-stage `Dockerfile`（Build stage + 精簡 Runtime stage），相容 `linux/arm64`。
- [x] 建立並切換至非 root 使用者（`USER` 非 `0`）。
- [x] 確認 Spring Boot 健康探針端點（如 `/actuator/health/liveness`、`/actuator/health/readiness`）與容器記憶體參數（如 `-XX:MaxRAMPercentage`）。
- [x] **驗收標準**：
  - 本機 `docker build --platform linux/arm64` 成功。
  - `docker inspect` 確認架構為 `arm64` 且執行身分非 root。
  - 啟動容器後健康探針與既有 REST API 行為與改動前一致。
  - 既有 Spring Boot 單元測試全數 `PASS`。

### 階段 2：Helm Chart 宣告式封裝

- [x] 盤點並升級既有 `charts/spring-boot-demo/`（`Chart.yaml`、`values.yaml`、`templates/`），保留必要既有元件並依決策加固。
- [x] 定義 `Deployment`、`Service`、`ServiceAccount`，並配置 `livenessProbe`、`readinessProbe`、`resources`（requests / limits）。
- [x] 設定 Pod／Container `securityContext`：`runAsNonRoot: true`、`allowPrivilegeEscalation: false`、`capabilities.drop: ["ALL"]`、`readOnlyRootFilesystem: true`（掛載 `emptyDir` 至 `/tmp` 或明確宣告的可寫路徑；若有例外須依 `AGENTS.md` 第 2.2 條註解技術原因並由使用者（人）決定）。
- [x] 外部化環境組態（`ConfigMap` / `Secret` 引用），`values.yaml` 不含任何明文機密。
- [x] **驗收標準**：
  - `helm lint charts/spring-boot-demo` 無錯誤與警告。
  - `helm template ... | kube-linter lint -` 零違規（若有因套件架構限制無法修正之項目，須於 YAML 註解技術原因並經使用者（人）同意抑制）。
  - `trivy config charts/spring-boot-demo` 符合第 1 節已拍板阻斷門檻（`CRITICAL` 零違規）。

### 階段 3：GitHub Actions CI 與 DevSecOps 掃描

- [ ] 盤點並升級既有 `.github/workflows/security.yml`（CI Workflow，觸發於 PR 與整合分支推送）：
  - 執行 Spring Boot 建置與既有單元測試。
  - 執行 `Semgrep`（SAST）。
  - 執行 `helm lint` 與 `kube-linter`（K8s／Helm 安全與最佳實務）。
  - 執行 `Trivy`（檔案系統／設定檔掃描 + 映像弱點掃描）。
- [ ] 設定映像建置與推送（依決策推送至目標 Registry，附不可變 Tag 如 Git SHA）。
- [ ] 確認 Workflow 中**不包含**任何 `kubectl apply` 或 `helm upgrade` 直推叢集步驟。
- [ ] **驗收標準**：
  - 正常 PR 觸發 CI 全數綠燈。
  - 負向驗證：刻意引入一項符合第 1 節阻斷門檻之違規（例如 Trivy `CRITICAL` 項目、`kube-linter` 或 `Semgrep` 違規，於測試分支）確認 CI 會正確攔截失敗。

### 階段 4：OrbStack Kubernetes + Argo CD GitOps Pull 部署

- [ ] 於本機 OrbStack Kubernetes 安裝並確認 Argo CD 就緒。
- [ ] 建立獨立 `gitops/` 目錄（含環境部署設定與 `gitops/argocd/` 的 `Application` / `AppProject`），明確定義 CI 更新映像 Tag 的目標檔案，並由 Argo CD 追蹤 `main` 分支 `gitops/` 目錄。
- [ ] 完成 Pull 同步，確認應用在 OrbStack Kubernetes 正常啟動（`Running` / `Ready`）。
- [ ] 測試 GitOps 核心行為：
  - 修改 Git 宣告（如 replica 數或設定）→ Argo CD 自動／手動 Pull 同步生效。
  - 漂移測試（Drift）：手動以 `kubectl` 改動叢集資源 → 觀察 Argo CD 偵測 OutOfSync 並回復（若啟用 Self-Heal）。
  - Rollback 測試：透過 Git revert 或 Argo CD 回滾至上一版。
- [ ] 標記或移除 v1 舊版部署腳本，更新專案 README 說明 v2 操作方式。
- [ ] **驗收標準**：
  - Pod 實際以非 root 運行且架構為 `arm64`。
  - 既有 Spring Boot REST API 於 OrbStack 叢集上回應與 v1 一致。

---

## 3. 驗證紀錄（實測後回填）

| 日期 | 階段 | Commit | 檢查／驗證項目 | 結果（PASS/FAIL/BLOCKED/NOT RUN） | 備註／證據摘要 |
|---|---|---|---|---|---|
| 2026-12-24 | 階段 1 | `2ff0630` | Commit 紅線審查、LF 換行、`./mvnw test`、ARM64 `docker build` & `inspect`、Fail-Fast 5 案負向實測 | PASS | 僅異動 `.dockerignore`/`Dockerfile`/`application.properties` 且皆純 LF；`./mvnw test` 1/1 通過（Java 26.0.2）；映像 `arm64`、`USER 1000:1000`、context `984B`；全缺/單缺/空密碼 5 案皆 `EXIT=1` 並回報缺漏變數名 |
| 2026-12-24 | 階段 1 | `2ff0630` | 加固容器實機驗證（`--read-only`/`--tmpfs /tmp`/`--cap-drop=ALL`/`no-new-privileges`、探針、`GET /` API、Redis 停機負向測試） | PASS | 容器內 `uid=1000(appuser)`、PID 1 為 `java`、`/app` 唯讀、`/tmp` 可寫、`wget` HEALTHCHECK 通過；Redis 正常時 liveness/readiness 皆 `200 UP`、prometheus `200`、`GET /` 回應 `本站累計造訪次數：1`/`2`；停止 Redis 後 liveness 維持 `200 UP`、readiness 回傳 `503 DOWN`（Lettuce 預設約 60s 逾時）；暫存資源與映像已清空 |
| 2026-12-24 | 階段 1 | `2ff0630` | 本機 `trivy` 容器映像與檔案系統掃描（參考項目） | BLOCKED | 本機未安裝 `trivy`（`semgrep`、`kube-linter` 亦未安裝） |
| 2026-12-24 | 階段 2 | `d6b1473` | Commit 紅線／LF 格式審查、`helm lint --strict`、`helm template` 正向 3 案與 Fail-Fast 負向 4 案、`./mvnw test` | PASS | 僅異動 `charts/spring-boot-demo/` 9 檔且全純 LF、零明文機密與抑制註解；`helm lint --strict` 0 failed；預設／外部 Redis＋停用 ServiceMonitor／啟用 Tunnel＋imagePullSecrets 渲染正確；缺 Secret 名／Key／外部 Redis Host／Port 4 案皆 Fail-Fast；`./mvnw test` 1/1 通過（Java 26.0.2） |
| 2026-12-24 | 階段 2 | `d6b1473` | Docker 官方 `kube-linter`（3 種渲染輸出）、`trivy config`（`CRITICAL` 門檻＋`HIGH,CRITICAL` 報告）與 `redis:7.4-alpine` 加固容器實測 | PASS | `kube-linter` 0.8.3 三案皆 `No lint errors found!`；`trivy config` `CRITICAL`（`--exit-code 1`）與 `HIGH,CRITICAL` 皆 0 違規（Chart 6 模板與渲染檔皆 0）；`redis:7.4-alpine` 於 `--read-only`/`--user 999:999`/`--cap-drop=ALL`/`no-new-privileges` 下一般與含 `"`/`\`/`$`/`'`/空白密碼均正常啟動、`/tmp/redis.conf` 權限 `600`、`REDISCLI_AUTH` 探針通過、無密碼 `NOAUTH`/錯密碼 `WRONGPASS`、未設或空密碼皆 Exit 1 Fail-Fast |
| 2026-12-24 | 階段 2（延伸補強） | `194756c` | Commit 範圍與 LF 格式審查、`helm lint --strict`、`helm template` 三案（預設／自訂 Redis 埠 `6380`／啟用 Tunnel 獨立 `tunnel-tmp`）、官方 `kube-linter`＋`trivy config` 掃描、`redis:7.4-alpine` (`--port 6380`) 與 `alpine/git:v2.47.2` 加固容器實測、`./mvnw test` 回歸 | PASS | 僅異動 `templates/deployment.yaml` 與 `templates/redis.yaml`，Chart 9 檔純 LF、零明文機密與抑制註解；`helm lint --strict` 0 failed；`redis.service.port=6380` 於 ConfigMap/Service/containerPort/`--port`/雙探針 6 處一致；`tunnel.enabled=true` 掛獨立 `tunnel-tmp` (`16Mi`)、預設不宣告；`kube-linter` 0.8.3 三案皆 `No lint errors found!`、`trivy config` (`CRITICAL` 與 `HIGH,CRITICAL`) 6 模板皆 0 違規；加固 `redis:7.4-alpine` `--port 6380` 驗證 `PONG`/`NOAUTH`/`6379` 拒連、加固 `alpine/git:v2.47.2` 驗證 `uid=65534`/根唯讀/`/tmp` 可寫/內建 OpenSSH 9.9p2；`./mvnw test` 1/1 通過（Java 26.0.2） |
