# 🐳 Docker、Helm 與 Argo CD 容器化部署架構（v2）

---

## 🛠️ 容器、Helm Chart 與 GitOps 配置

| 項目 | 檔案 | 說明 |
| :--- | :--- | :--- |
| **建置忽略** | [.dockerignore](.dockerignore) | 排除 `.git/`、`target/` 與敏感檔案，精簡 Docker 建置上下文。 |
| **映像建置** | [Dockerfile](Dockerfile) | Multi-stage 建置（Java 26 / Spring Boot 4.1.4），原生相容 `linux/arm64`，切換至非 root 使用者（`uid=1000`）執行。 |
| **Chart 定義** | [Chart.yaml](charts/spring-boot-demo/Chart.yaml) | v2.0.0 Helm Chart 描述與版本資訊。 |
| **Chart 預設參數** | [values.yaml](charts/spring-boot-demo/values.yaml) | 預設參數（GHCR 倉庫、安全基線、可開關元件；不含任何明文機密）。 |
| **共用模板與驗證** | [_helpers.tpl](charts/spring-boot-demo/templates/_helpers.tpl) | 統一資源標籤與 Fail-Fast 必要參數檢查（Redis Host/Port/Secret）。 |
| **應用組態** | [configmap.yaml](charts/spring-boot-demo/templates/configmap.yaml) | 外部化非機密環境變數（`REDIS_HOST`、`REDIS_PORT`）。 |
| **服務帳號** | [serviceaccount.yaml](charts/spring-boot-demo/templates/serviceaccount.yaml) | 專用 `ServiceAccount` 並停用 `automountServiceAccountToken`。 |
| **應用部署** | [deployment.yaml](charts/spring-boot-demo/templates/deployment.yaml) | Spring Boot 主容器（`startup`/`liveness`/`readiness` 探針、資源配額、唯讀根目錄 + `/tmp` `emptyDir`）與預設關閉之選配 Pinggy Tunnel。 |
| **負載平衡** | [service.yaml](charts/spring-boot-demo/templates/service.yaml) | `LoadBalancer` 服務，於 OrbStack 映射本機 `8080` 埠。 |
| **內部快取** | [redis.yaml](charts/spring-boot-demo/templates/redis.yaml) | 加固版叢集內 Redis（`redis:7.4-alpine`、`uid=999`、唯讀根目錄、強制密碼認證 Fail-Fast）與內部 `ClusterIP` 服務；可透過 `redis.enabled: false` 切換外部 Redis。 |
| **指標採集** | [servicemonitor.yaml](charts/spring-boot-demo/templates/servicemonitor.yaml) | `monitoring.coreos.com/v1` 跨命名空間指標採集規則（預設啟用、可開關）。 |
| **Argo CD 權限邊界** | [project.yaml](gitops/argocd/project.yaml) | `AppProject` 最小權限宣告（僅限本 Repo 與 `spring-boot-demo` Namespace、零 cluster-scoped 權限、排除 `Secret`）。 |
| **Argo CD 應用宣告** | [application.yaml](gitops/argocd/application.yaml) | Multi-Source `Application`，追蹤 `main` 分支 `charts/` 與 `gitops/`，啟用 `Auto-Sync + Prune + Self-Heal`。 |
| **環境覆寫與 Tag 目標** | [values-orbstack.yaml](gitops/apps/spring-boot-demo/values-orbstack.yaml) | OrbStack 環境參數覆寫與不可變映像標籤（`image.tag`）唯一更新目標檔。 |

---

## 🤝 核心技術分工

| 技術 | 角色 | 功能 |
| :--- | :--- | :--- |
| **Docker** | 不可變容器映像 | 以 Multi-stage 建置精簡的 `linux/arm64` 非 root 映像，透過 GHCR 以不可變 `sha-<GITHUB_SHA>` 標籤管理版本。 |
| **Helm** | 宣告式模板封裝 | 封裝 Kubernetes 資源、最小權限 `securityContext` 與 Fail-Fast 參數檢查，作為所有環境的唯一模板事實來源。 |
| **Argo CD** | GitOps Pull 控制器 | 持續監聽 Git `main` 分支宣告狀態，自動拉取同步（`Auto-Sync`）、清理孤兒資源（`Prune`）並自動修復手動漂移（`Self-Heal`）。 |
| **Kubernetes (OrbStack)** | 本機容器編排叢集 | 於 Apple Silicon（`arm64`）執行 Pod 調度、探針自癒、內網隔離與本機 `LoadBalancer` 流量轉發。 |

---

## 🛡️ 容器與 Pod 安全基線（v2）

所有應用與叢集內附屬容器預設套用最小權限原則：
* `runAsNonRoot: true`（Spring Boot `uid/gid 1000`、Redis `uid/gid 999`、選配 Tunnel `uid/gid 65534`）
* `allowPrivilegeEscalation: false`、`capabilities.drop: ["ALL"]`、`seccompProfile.type: RuntimeDefault`
* `readOnlyRootFilesystem: true`（暫存與資料路徑透過具 `sizeLimit` 的 `emptyDir` 明確掛載，例如 `/tmp`、`/data`）
* `automountServiceAccountToken: false`（不暴露叢集 API Token 給應用容器）
* **機密零入版控與 Fail-Fast**：`REDIS_PASSWORD` 僅透過本機手動建立的 Kubernetes Secret（`spring-boot-demo-redis-secret` / key `redis-password`，`optional: false`）注入，缺漏時立即拒絕啟動。

---

## 🏗️ 容器與網路架構

```text
┌────────────────────── OrbStack Kubernetes 叢集 (linux/arm64) ──────────────────────┐
│                                                                                    │
│   ┌──【argocd 命名空間】────────────────────────────────────────────────────┐      │
│   │  [Argo CD v3.6.7] ◄── Pull main (charts/spring-boot-demo + gitops/)     │      │
│   │  (UI 透過 kubectl port-forward 8443:443 存取；AppProject 排除 Secret)    │      │
│   └────────────────────────────────────┬────────────────────────────────────┘      │
│                                        ▼ (Auto-Sync + Prune + Self-Heal)           │
│   ┌──【應用程式命名空間: spring-boot-demo】──────────────────────────────────┐      │
│   │                                                                         │      │
│   │   ┌── Pod (共 2 副本，non-root uid=1000，readOnlyRootFilesystem) ────┐  │      │
│   │   │  [spring-boot-demo 主容器] (:8080)  +  emptyDir (/tmp)           │  │      │
│   │   │  (選配 sidecar: tunnel，預設關閉 tunnel.enabled=false)            │  │      │
│   │   └────────┬───────────────────────────┬─────────────────────────────┘  │      │
│   │            │ (讀取組態／機密)           │ (內網讀寫計數: :6379)          │      │
│   │            ▼                           ▼                                │      │
│   │   ┌─────────────────────────┐   ┌───────────────────────────────────┐   │      │
│   │   │ [ConfigMap]             │   │ [Redis Service (ClusterIP :6379)] │   │      │
│   │   │ [Secret (手動建立)]     │   │    └──► [Redis Deployment]        │   │      │
│   │   │ [ServiceAccount]        │   │         (uid=999, 密碼認證, 外網隔離)│ │      │
│   │   └─────────────────────────┘   └───────────────────────────────────┘   │      │
│   │                                                                         │      │
│   │   [Service (LoadBalancer :8080)] ──► 本機 http://localhost:8080         │      │
│   │   [ServiceMonitor] ────────────────► monitoring/Prometheus 跨命名空間採集│      │
│   └─────────────────────────────────────────────────────────────────────────┘      │
│                                                                                    │
└────────────────────────────────────────────────────────────────────────────────────┘
```
