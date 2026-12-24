# ☕️ Spring Boot DevSecOps & GitOps (v2)

* ☕ **應用架構**：Java 26 + Spring Boot 4.1.4 + Redis 快取計數器（`linux/arm64` 非 root 容器）。
* 🛡️ **DevSecOps CI**：GitHub Actions（`ubuntu-24.04-arm`）整合 Semgrep SAST、Trivy（`fs` / `config` / `image`，`CRITICAL` 阻斷）、`helm lint --strict`、`kube-linter` 與不可變 `sha-<GITHUB_SHA>` 映像推送至 GHCR。
* 🔄 **GitOps Pull CD**：本機 **OrbStack Kubernetes** 透過 **Argo CD**（Multi-Source）拉取 `main` 分支 `gitops/` 與 `charts/spring-boot-demo/`，啟用 `Auto-Sync + Prune + Self-Heal`。
* 📊 **可觀測性**：Spring Boot Actuator（Liveness / Readiness / Prometheus）整合 `kube-prometheus-stack` 跨命名空間 `ServiceMonitor` 與 Grafana 視覺化監控。

---

## 📂 專案目錄結構

```text
spring-boot-demo/
│
├── .github/
│   └── workflows/
│       └── security.yml                        # GitHub Actions DevSecOps CI（不直推叢集）
│
├── charts/spring-boot-demo/                    # v2 加固 Helm Chart（唯一模板事實來源）
│   ├── Chart.yaml                              # Chart 定義（v2.0.0）
│   ├── values.yaml                             # 預設參數（不含任何明文機密）
│   └── templates/
│       ├── _helpers.tpl                        # 共用標籤與 Fail-Fast 參數解析
│       ├── configmap.yaml                      # 外部化非機密連線參數（REDIS_HOST / REDIS_PORT）
│       ├── deployment.yaml                     # Spring Boot 主容器（非 root / 唯讀根目錄）與選配 Tunnel
│       ├── redis.yaml                          # 加固版叢集內 Redis（預設啟用、可切換外部 Redis）
│       ├── service.yaml                        # LoadBalancer 服務（映射 8080 埠）
│       ├── serviceaccount.yaml                 # 最小權限 ServiceAccount（關閉 Token 自動掛載）
│       └── servicemonitor.yaml                 # Prometheus 跨命名空間指標採集規則（可開關）
│
├── gitops/                                     # Argo CD 追蹤之獨立 GitOps 宣告目錄
│   ├── argocd/
│   │   ├── project.yaml                        # AppProject（最小權限白名單，排除 Secret）
│   │   └── application.yaml                    # Application（Multi-Source，Auto-Sync + Prune + Self-Heal）
│   └── apps/
│       └── spring-boot-demo/
│           └── values-orbstack.yaml            # OrbStack 環境覆寫與映像 Tag（image.tag）更新目標檔
│
├── docs/
│   └── v2-gitops-plan.md                       # v1 → v2 四階段演進計畫與驗證紀錄
│
├── src/
│   ├── main/
│   │   ├── java/com/example/demo/
│   │   │   ├── DemoApplication.java            # Spring Boot 主程式進入點
│   │   │   ├── ServletInitializer.java         # Servlet 容器初始化類別
│   │   │   └── rest/
│   │   │       └── FunRestController.java      # 首頁 REST API（整合 Redis 計數器）
│   │   └── resources/
│   │       └── application.properties          # 外部化 Redis 連線（Fail-Fast）與 Actuator 探針設定
│   └── test/
│
├── .dockerignore                               # 排除無關與敏感檔案，精簡建置上下文
├── Dockerfile                                  # Multi-stage ARM64 非 root 容器定義檔
├── pom.xml                                     # Maven 專案設定檔（Java 26 / Spring Boot 4.1.4）
├── AGENTS.md                                   # AI 協作與紅線規範
├── DOCKER_K8S_GUIDE.md                         # Docker、Helm 與 Argo CD 容器化部署架構指南
└── MONITORING_GUIDE.md                         # Prometheus 與 Grafana 監控指南
```

---

## 🏗️ 系統架構與 GitOps Pull 流程

```text
┌────────────────────────────────────────────────────────────────────────────────────────┐
│                                                                                        │
│     [開發者] ──(1. PR / Merge to main)──► [GitHub Actions DevSecOps CI]                │
│                                                    │                                   │
│             ┌──────────────────────────────────────┴────────────────────────────┐      │
│             │ (2. Semgrep + Trivy fs/config/image + Helm/KubeLinter + ./mvnw)   │      │
│             └──────────────────┬────────────────────────────────────────────────┘      │
│                                ▼ (main 推送且全數通過後)                               │
│                  [GHCR: ghcr.io/hsujessie/spring-boot-devsecops-demo]                  │
│                  (不可變 linux/arm64 映像：sha-<GITHUB_SHA>)                           │
│                                │                                                       │
│     [開發者] ──(3. 更新 gitops/apps/spring-boot-demo/values-orbstack.yaml image.tag)──►│
│                                │                                       [GitHub Repo]   │
│                                │                                             │         │
│   ┌──────────────────── OrbStack Kubernetes (linux/arm64) ───────────────────┼────────┐│
│   │                                                                          │        ││
│   │  【argocd 命名空間】                                                     ▼ (Pull) ││
│   │   └── [Argo CD v3.6.7] ◄── 追蹤 main 分支 charts/ + gitops/ (Auto-Sync/Self-Heal) ││
│   │             │                                                                     ││
│   │             ▼ (宣告式同步；Secret 由本機手動建立、絕不入版控)                      ││
│   │  【spring-boot-demo 命名空間】              【monitoring 命名空間】               ││
│   │   ├── [Spring Boot] (2 replicas, non-root)   ├── [Prometheus] (TSDB 時序庫)       ││
│   │   ├── [Redis] (ClusterIP, non-root)          ├── [Node Exporter]                  ││
│   │   ├── [ConfigMap / ServiceAccount]         ├── [Kube-State-Metrics]             ││
│   │   ├── [Secret: spring-boot-demo-redis-secret]└── [Grafana] (localhost:3000)       ││
│   │   └── [ServiceMonitor] ────────────────────────► (跨命名空間抓取指標)             ││
│   │             │                                                                     ││
│   └─────────────┼─────────────────────────────────────────────────────────────────────┘│
│                 ▼ (OrbStack LoadBalancer: http://localhost:8080)                       │
│             [本機瀏覽器 / curl 驗證]（選配：開啟 tunnel.enabled 可啟用 Pinggy 隧道）   │
│                                                                                        │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

---

## 🌐 核心端點

| 端點路徑 | HTTP 方法 | 功能說明 | 備註 |
| :--- | :--- | :--- | :--- |
| `/` | `GET` | 首頁，累加 Redis 造訪計數並回傳結果 | 既有 REST API 契約驗證 |
| `/actuator/health/liveness` | `GET` | Kubernetes Startup / Liveness 探針端點 | 僅檢測應用存活（`200 UP`） |
| `/actuator/health/readiness` | `GET` | Kubernetes Readiness 探針端點 | 含 `readinessState` 與 `redis` 健康檢查 |
| `/actuator/health` | `GET` | 應用程式綜合健康狀態 | Actuator 健康端點 |
| `/actuator/prometheus` | `GET` | Prometheus 格式度量指標數據 | Prometheus 採集與 Grafana 呈現 |
| `/actuator/info` | `GET` | 應用程式基礎資訊 | Actuator 內建端點 |

---

## 🚀 快速開始（v2 OrbStack + Argo CD）

### 1. 前置準備
* 確認 macOS（Apple Silicon）已啟動 **OrbStack** 並啟用 Kubernetes，且 `kubectl` context 指向 `orbstack`：
  ```bash
  kubectl config current-context
  # 預期輸出：orbstack
  ```
* 若需於本機編譯或跑單測，確認已安裝 Java 26（可使用 `./mvnw test`，執行測試時需提供臨時環境變數 `REDIS_HOST`、`REDIS_PORT`、`REDIS_PASSWORD`）。

<div id="init-monitoring"></div>

### 2. 初始化監控平台（`kube-prometheus-stack`）
* 僅在全新搭建或重置 OrbStack 叢集時執行 1 次，提供 `ServiceMonitor` CRD 與 Prometheus / Grafana 平台。詳見 [MONITORING_GUIDE.md](MONITORING_GUIDE.md#helm-deploy)。
```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update

kubectl create namespace monitoring || true

# 請先於本機終端設定環境變數（勿將密碼寫入版控或使用弱密碼）：
# export GRAFANA_ADMIN_PASSWORD='<自訂強密碼>'
helm upgrade --install prometheus-stack prometheus-community/kube-prometheus-stack \
  --namespace monitoring \
  --set grafana.service.type=LoadBalancer \
  --set grafana.service.port=3000 \
  --set prometheus.prometheusSpec.serviceMonitorSelectorNilUsesHelmValues=false \
  --set grafana.adminPassword="${GRAFANA_ADMIN_PASSWORD:?請先設定 GRAFANA_ADMIN_PASSWORD}"
```

### 3. 安裝固定版本 Argo CD（`v3.6.7`）
```bash
kubectl create namespace argocd || true
kubectl apply -n argocd --server-side --force-conflicts \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.7/manifests/install.yaml

# 等待 Argo CD 元件就緒
kubectl wait --for=condition=Available deployment --all -n argocd --timeout=300s
```

### 4. 手動建立應用 Namespace 與 Redis Secret（機密零入版控）
* 本專案嚴守 Fail-Fast 與最小權限：`AppProject` 排除 `Secret` 且 `CreateNamespace=false`，部署前須先於本機手動建立 `spring-boot-demo` Namespace 與 `spring-boot-demo-redis-secret`：
```bash
kubectl create namespace spring-boot-demo || true

# 請先於本機終端設定環境變數（例如：read -rs REDIS_PASSWORD && export REDIS_PASSWORD）
kubectl create secret generic spring-boot-demo-redis-secret \
  -n spring-boot-demo \
  --from-literal=redis-password="${REDIS_PASSWORD:?請先設定 REDIS_PASSWORD}"
```
* 本專案 GHCR Package 與 GitHub Repo 目前皆為 **Public**，無需額外建立 `imagePullSecret` 或 Argo CD Repo Secret；若未來改為 Private，請於對應 Namespace 手動建立最小權限 Secret 並在 `values-orbstack.yaml` 引用名稱（切勿入版控）。

### 5. 套用 Argo CD `AppProject` 與 `Application`（Pull 同步）
```bash
kubectl apply -f gitops/argocd/project.yaml
kubectl apply -f gitops/argocd/application.yaml

# 確認 Argo CD 同步狀態與應用 Pod 就緒
kubectl get application -n argocd
kubectl get pods,svc,servicemonitor -n spring-boot-demo
```

### 6. 存取應用、Argo CD UI 與 Grafana
* **Spring Boot 應用**（OrbStack `LoadBalancer`）：
  - 首頁 API：`curl http://localhost:8080/`
  - 健康探針：`curl http://localhost:8080/actuator/health/liveness`、`curl http://localhost:8080/actuator/health/readiness`
  - Prometheus 指標：`curl http://localhost:8080/actuator/prometheus`
* **Argo CD Web UI**（`ClusterIP` + `port-forward`）：
  ```bash
  # 取得初次登入密碼（帳號 admin）
  kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d && echo

  # 本機轉發至 https://localhost:8443
  kubectl port-forward svc/argocd-server -n argocd 8443:443
  ```
* **Grafana 儀表板**：`http://localhost:3000`（帳號 `admin`，密碼為第 2 步透過 `GRAFANA_ADMIN_PASSWORD` 注入之值）。

### 7. 日常版更與回滾（GitOps 流程）
* **發布新版本映像**：待 `main` 分支 CI 通過並將 `ghcr.io/hsujessie/spring-boot-devsecops-demo:sha-<GITHUB_SHA>` 推送至 GHCR 後，透過 PR／Commit 更新 [gitops/apps/spring-boot-demo/values-orbstack.yaml](gitops/apps/spring-boot-demo/values-orbstack.yaml) 的 `image.tag`，Argo CD 將自動 Pull 並滾動更新。
* **組態調整與回滾**：直接修改 `values-orbstack.yaml`（例如 `replicaCount`）並推送至 `main` 即可觸發自動同步；如需回滾，執行 `git revert` 並推送至 `main`，Argo CD 即自動回復至上一版宣告狀態。
* *(註：v1 推式部署腳本 `local_deploy.sh` 已於 v2 移除。)*
