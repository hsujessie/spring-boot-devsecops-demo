# `spring-boot-demo` v1 → v2 GitOps 演進計畫

> 本檔為 DevOps 實作與驗證的輕量追蹤清單。每個階段開始前先確認架構決策，實作後透過獨立 `sub-agent` 或獨立對話逐項驗收並填寫狀態（`PASS` / `FAIL` / `BLOCKED` / `NOT RUN`）。

## 1. 架構決策紀錄（開工前拍板）

| 決策項目 | 選項範例 | 決定結果 | 決定日期 |
|---|---|---|---|
| Spring Boot 建置工具與 Java 版本 | Maven (`./mvnw`) / Gradle (`./gradlew`)、Java 17 / 21 | Maven (`./mvnw`, 3.9.16)、Java 26（Spring Boot 4.1.4，原 4.1.0 因階段 3 Trivy CRITICAL 漏洞修補升級） | 2026-12-24 |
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

- [x] 盤點並升級既有 `.github/workflows/security.yml`（CI Workflow，觸發於 PR 與整合分支推送）：
  - 執行 Spring Boot 建置與既有單元測試。
  - 執行 `Semgrep`（SAST）。
  - 執行 `helm lint` 與 `kube-linter`（K8s／Helm 安全與最佳實務）。
  - 執行 `Trivy`（檔案系統／設定檔掃描 + 映像弱點掃描）。
- [x] 設定映像建置與推送（依決策推送至目標 Registry，附不可變 Tag 如 Git SHA）。
- [x] 確認 Workflow 中**不包含**任何 `kubectl apply` 或 `helm upgrade` 直推叢集步驟。
- [x] **驗收標準**：
  - 正常 PR 觸發 CI 全數綠燈。
  - 負向驗證：刻意引入一項符合第 1 節阻斷門檻之違規（例如 Trivy `CRITICAL` 項目、`kube-linter` 或 `Semgrep` 違規，於測試分支）確認 CI 會正確攔截失敗。

### 階段 4：OrbStack Kubernetes + Argo CD GitOps Pull 部署

- [x] 於本機 OrbStack Kubernetes 安裝並確認 Argo CD 就緒。
- [x] 建立獨立 `gitops/` 目錄（含環境部署設定與 `gitops/argocd/` 的 `Application` / `AppProject`），明確定義 CI 更新映像 Tag 的目標檔案，並由 Argo CD 追蹤 `main` 分支 `gitops/` 目錄。
- [x] 完成 Pull 同步，確認應用在 OrbStack Kubernetes 正常啟動（`Running` / `Ready`）。
- [x] 測試 GitOps 核心行為：
  - 修改 Git 宣告（如 replica 數或設定）→ Argo CD 自動／手動 Pull 同步生效。
  - 漂移測試（Drift）：手動以 `kubectl` 改動叢集資源 → 觀察 Argo CD 偵測 OutOfSync 並回復（若啟用 Self-Heal）。
  - Rollback 測試：透過 Git revert 或 Argo CD 回滾至上一版。
- [x] 標記或移除 v1 舊版部署腳本，更新專案 README 說明 v2 操作方式。
- [x] **驗收標準**：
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
| 2026-12-24 | 階段 3 | `12f6108` | Commit 範圍／紅線／LF 格式審查、`.github/workflows/security.yml` 靜態資安審查、本機 `./mvnw test`（Java 26 / Spring Boot 4.1.4）與 `helm lint --strict` | PASS | 僅異動 `security.yml`/`Dockerfile`/`pom.xml` 且皆純 LF、`src/` 零異動、零明文機密／抑制標記／`kubectl apply`/`helm upgrade`；Actions 全數 40 碼 SHA 釘選、最小權限隔離、`ubuntu-24.04-arm`；本機 `./mvnw test` 1/1 通過、`helm lint --strict` 0 failed；`test/ci-negative-check` 本機與遠端分支已清除（唯讀離線沙盒未執行 `git ls-remote`） |
| 2026-12-24 | 階段 3 | `987b6cd` / `12f6108` | GitHub Actions PR #1 實跑正向驗證（Run #25 CRITICAL 漏洞攔截 → 修補後 Run #26 全綠） | PASS | Run #25 (`51540043317`, `987b6cd`) 於 Step 14 Trivy `image` 攔截 11 項 CRITICAL CVE（Alpine `brotli-libs` 1 + JAR `netty`/`tomcat`/`spring-webmvc` 10）Exit 1；修補為 Spring Boot `4.1.4`＋`apk upgrade` 後 Run #26 (`51547147387`, `12f6108`) Steps 1–14 全數 PASS（`2m 10s`：Semgrep 0、Trivy fs/config/image 皆 0 CRITICAL、helm lint 0 failed、KubeLinter 3 案 0 errors、單測 1/1、`arch=arm64`/`user=1000:1000`），Steps 15–16 與 `push-ghcr` 於 PR 正確略過 |
| 2026-12-24 | 階段 3 | `473e9ed` | GitHub Actions Draft PR #2 負向驗證（刻意引入 `privileged: true` 並確認 CI 攔截與清理） | PASS | Run #27 (`51548684091`, Draft PR #2) 於 Step 7 `KubeLinter 0.8.3` 以 Exit 1 攔截 2 項違規（`privilege-escalation-container`、`privileged-container`），Steps 8–16 與 `push-ghcr` 全部略過；Draft PR #2 已確認 Closed 未合併 |
| 2026-12-24 | 階段 3 | `12f6108` | `push-ghcr` 實際推送不可變 ARM64 映像至 GHCR（需合併 PR #1 至 `main` 觸發） | NOT RUN | PR #1 尚未合併至 `main`，僅完成 `push-ghcr` YAML 靜態審查（`packages: write` 隔離、驗證產物 artifact 傳遞、`sha-<GITHUB_SHA>` Tag）；待合併 `main` 實跑成功後再補驗並勾選推送項目 |
| 2026-12-24 | 階段 4 | `34e2260` | Commit 範圍／5 條紅線／LF 與零機密審查、`helm lint --strict`＋`helm template`、`kube-linter` v0.8.3、`trivy fs`（`CRITICAL`）、Java 26 `./mvnw test` | PASS | 僅異動 `gitops/` 3 檔與 3 份文件並移除 `local_deploy.sh`，全數純 LF、`src/` 零異動、零明文機密與抑制標記；`AppProject` 排除 `Secret`、`application.yaml` 版控固定 `targetRevision: main`；`helm lint --strict`（預設與 `values-orbstack.yaml`）皆 0 failed、`helm template` 渲染 7 項資源；`kube-linter` 0.8.3 `No lint errors found!`；`trivy fs`（唯讀掛載本機 `~/.m2`、`--exit-code 1`）10 項目標皆 0 CRITICAL；Java 26 `./mvnw test` 1/1 通過 |
| 2026-12-24 | 階段 4 | `34e2260` | OrbStack 三命名空間實機狀態、ARM64／非 root／唯讀根目錄 `kubectl exec`、IPv4 `127.0.0.1:8080` REST API 與探針、Grafana／Prometheus 監控、Argo CD `status.history` 與 Drift Self-Heal 軌跡 | PASS | Context `orbstack`（`arm64`）；`argocd`（v3.6.7, 7/7）、`monitoring`（6/6）、`spring-boot-demo`（應用 2/2、Redis 1/1）全數 `Running`（0 restarts），`spring-boot-demo-redis-secret`（key: `redis-password`）就緒；`kubectl exec` 確認應用 `aarch64`/`uid=1000`、Redis `aarch64`/`uid=999` 且根目錄唯讀；避開本機 IPv6 `::1:8080` 既有 Java 程序以 IPv4 驗證 `GET /` 回應 `本站累計造訪次數：5`/`6`（`200`）、liveness/readiness `200 UP`、prometheus `200`；Grafana `localhost:3000/api/health` `200 ok`（v13.4.1）、Prometheus Active Targets `15/15 up`（含 2 顆應用 Pod）；Argo CD（叢集依方案 5-1 暫追蹤 `feature/v2-argocd-gitops`）呈 `Synced`/`Healthy`，`status.history` 與 controller 日誌實證 `3c530c4`→`4d7eb57`（scale 3）→`11:29:40Z` Drift `SelfHealAttemptsCount:2`→`34e2260`（revert 2） |
| 2026-12-24 | 階段 3（補驗） | `ed2dd61` | PR #1 合併 `main` 後實跑 `push-ghcr` 推送不可變 ARM64 映像至 GHCR 與公開 Manifest 驗證 | PASS | PR #1 於 `47d3fe3` 通過 Run #31（`51596138305`）後合併至 `main`（`ed2dd61b78df159a5816796ff2b3b03c2e458673`）；Run #32（`51597346839`）兩支 Job（`ci-security-scan` `159477260531` 16/16 步驟、`push-ghcr` `159478639797` 4/4 步驟）全數 `success`；`docker manifest inspect -v` 確認公開 GHCR 映像 `ghcr.io/hsujessie/spring-boot-devsecops-demo:sha-ed2dd61b78df159a5816796ff2b3b03c2e458673` 為 `linux/arm64`（digest `sha256:bda99bd50f2a2692cd5c57df61f79774c0db7cf796962bcf20c4a92d735c8e2b`） |
| 2026-12-24 | 階段 4（收尾驗證） | `93535e4` | Argo CD 切回追蹤 `main` 並以實際 GHCR Tag（`sha-ed2dd61`）完成端到端版更同步與實機驗證 | PASS | `kubectl apply -f gitops/argocd/application.yaml` 將雙來源 `targetRevision` 切回 `main`；更新 `values-orbstack.yaml` `.image.tag` 為 `sha-ed2dd61b78df159a5816796ff2b3b03c2e458673` 並推送 `main`（`93535e4`）後，Argo CD 自動同步至 `93535e4`（`Synced`/`Healthy`，`history id=3 target=main`）並於 50s 內完成零停機滾動更新；2 顆新 Pod 均實際自 GHCR 拉取（`imageID` 吻合 `sha256:bda99bd5...`、`0 restarts`）；`kubectl exec` 確認 `aarch64`/`uid=1000(appuser)`、`/app` 唯讀、`/tmp` 可寫；經 LoadBalancer `192.168.139.2:8080` 驗證 liveness/readiness `200 UP`、prometheus `200`、`GET /` 回應 `本站累計造訪次數：7`/`8`（`200`） |
| 2026-12-25 | 階段 3（維運補強，本機初驗） | 提交前工作樹，後續納入 `6df6aae` | `./mvnw test` 與 ARM64 API smoke test 初次執行 | FAIL | 主機預設 JDK 17 的 Surefire 回報 Java 26 class file version `70.0` 超出支援上限 `61.0`，測試執行 0 案。Smoke test 首次啟動時 `curl` 回報 `Empty reply from server`，原重試條件未涵蓋該錯誤。調整 readiness 重試條件後補驗 |
| 2026-12-25 | 階段 3（維運補強，本機補驗） | 提交前工作樹，後續納入 `6df6aae` | `./mvnw test`、ARM64 `docker build`／`inspect`、API smoke test 正負向驗證 | PASS | ARM64 Temurin 26.0.2.1 容器執行既有測試 `1/1` 通過。應用映像 `linux/arm64`、`USER 1000:1000`。搭配獨立 Redis 容器，readiness 通過，`GET /` 兩次 `HTTP 200`、計數 `1 → 2`。將預期計數改為 `99` 的負向測試以 Exit 1 拒絕不符的回應。測試用容器與網路皆已清理 |
| 2026-12-25 | 階段 2（維運補強） | 提交前工作樹，後續納入 `6df6aae` | `helm lint --strict`、Helm 渲染及 Redis AOF 容器替換 | PASS | 預設與 OrbStack lint 皆 0 failures。預設保留 `emptyDir`，外部 Redis 模式不渲染內部 Redis 或 PVC，缺主機與清空埠號時拒絕渲染。外部 Redis 主機、埠號各自變動時，應用 Pod template 的 ConfigMap 校驗值變更。OrbStack 渲染 `local-path` `256Mi` PVC、`Recreate` 與 AOF，空儲存容量以錯誤拒絕。以 Docker volume 替換 Redis 容器後，`uid=999`、唯讀根目錄的 Redis 從 AOF 讀回 `2` 並累加為 `3` |
| 2026-12-25 | 階段 2／3（獨立唯讀審查） | 提交前工作樹，後續納入 `6df6aae` | 獨立審查 Helm／Workflow 語法、PVC 渲染、部署前置條件及 CI 覆蓋 | PASS | `git diff --check`、Workflow YAML／Bash 語法、預設與 OrbStack Helm lint 及渲染斷言通過。當時叢集 AppProject 尚未允許 PVC，且既有 CI 未掃描 OrbStack 渲染結果。後續 CI 補上 OrbStack lint、KubeLinter 與 Trivy config，再於合併前更新 AppProject |
| 2026-12-25 | 階段 3（維運補強，本機 CI 預檢） | `6df6aae` | Workflow 語法、OrbStack Helm lint／KubeLinter／Trivy config | PASS | YAML 可解析且所有 `run` 區塊通過 `bash -n`。Helm lint 兩組 0 failures，KubeLinter 四組 0 errors。保留 Chart 預設掃描，並掃描實際 OrbStack values 渲染且包含 PVC 的 Kubernetes manifest，兩者均為 0 CRITICAL |
| 2026-12-25 | 階段 3（PR #3 初驗） | `6df6aae` | GitHub Actions ARM64 CI | FAIL | [Run `51719712317`](https://github.com/hsujessie/spring-boot-devsecops-demo/actions/runs/51719712317) 的 Helm lint、KubeLinter 及 Trivy 組態掃描通過。`Set up JDK 26` 收到 `Adoptium API temporarily offline`，後續 Maven、映像建置與 smoke test 略過 |
| 2026-12-25 | 階段 3（PR #3 補驗） | `100d707` | 改用 Azul Zulu 26 後執行 GitHub Actions ARM64 CI | PASS | [Run `51723431713`](https://github.com/hsujessie/spring-boot-devsecops-demo/actions/runs/51723431713) 成功。保留 Java 26 與既有測試及掃描門檻。Azul Zulu 安裝、Maven 測試、Helm／KubeLinter、OrbStack manifest 掃描、ARM64 映像建置、Trivy 映像掃描及 API smoke test 通過 |
| 2026-12-25 | 階段 3（`main` 發布） | `a372f49` | PR #3 合併後 CI、GHCR 發布與映像架構確認 | PASS | [Run `51723900131`](https://github.com/hsujessie/spring-boot-devsecops-demo/actions/runs/51723900131) 的驗證與 `push-ghcr` 工作成功。`docker manifest inspect -v` 確認 `sha-a372f49573de36ad2260817c06bf350014e8f54d` 為 `linux/arm64`，digest 為 `sha256:30f9dbc6d31117e86331553caf36fb8dce0eaa77beedeaeed5051cae49ee3b3a` |
| 2026-12-25 | 階段 4（維運補強，OrbStack 上線） | `a372f49` | AppProject 權限、Argo CD 同步、PVC 綁定、AOF 和 API | PASS | 合併前更新 AppProject 允許 `PersistentVolumeClaim`。Argo CD 雙來源從 `main` 同步至 `a372f49`，呈 `Synced`／`Healthy`，應用 `2/2`、Redis `1/1`。`spring-boot-demo-redis-data` 綁定至 `local-path`、`256Mi`。Redis `uid=999`，`appendonly=yes`、`appendfsync=everysec`、`aof_last_write_status=ok`。Liveness／readiness 為 `200 UP`，Prometheus 為 `200`，`GET /` 兩次為 `200`、計數 `1 → 2`。OrbStack 沿用既有應用映像 Tag `sha-ed2dd61…` |
| 2026-12-25 | 階段 4（維運補強，Redis Pod 替換） | `a372f49` | OrbStack Redis Pod 重建後由同一 PVC 保留計數 | PASS | 刪除單一 Redis Pod 後由 Deployment 重建，Pod UID 從 `9f31ca42-e1bf-4833-80f2-acb0476d6350` 變為 `e4a995de-c52d-4a2f-bb69-7cf1ce193882`。PVC 維持 `Bound` 並沿用同一 PV `pvc-1b137683-857e-4ab1-8441-459702e9e44a`。`page_views` 重建前為 `2`，從 AOF 讀回 `2`，下一次 `GET /` 為 `HTTP 200`、計數 `3`。Readiness 為 `200 UP`，Argo CD 維持 `Synced`／`Healthy` |
| 2026-12-25 | 階段 4（維運補強，驗證範圍） | `a372f49` | 實際切換或回滾 Redis 主機、埠號後的自動滾動更新 | NOT RUN | 此次 OrbStack 切換的是 Redis 儲存方式，仍使用叢集內 Redis Service。主機或埠號變更觸發 Pod template 校驗值變化已完成 Helm 渲染驗證 |
