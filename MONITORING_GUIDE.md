# 📊 Prometheus 與 Grafana 監控指南（v2）

---

## 🛠️ 應用端監控配置

| 項目 | 檔案 | 說明 |
| :--- | :--- | :--- |
| **Maven 依賴** | [pom.xml](pom.xml) | 引入 `spring-boot-starter-actuator` 與 `micrometer-registry-prometheus`。 |
| **參數配置** | [application.properties](src/main/resources/application.properties) | 開放 `health`、`info`、`prometheus` 端點、啟用 Liveness / Readiness 探針並標記應用名稱。 |
| **CRD 宣告** | [servicemonitor.yaml](charts/spring-boot-demo/templates/servicemonitor.yaml) | 定義 Prometheus 每 15 秒跨命名空間採集（Scrape）規則（透過 `serviceMonitor.enabled` 控制，預設開啟）。 |
| **GitOps 權限** | [project.yaml](gitops/argocd/project.yaml) | `AppProject` 白名單納入 `monitoring.coreos.com/ServiceMonitor`，由 Argo CD 宣告式同步管理。 |

---

## 🤝 監控元件分工

| 元件 | 角色 | 功能 |
| :--- | :--- | :--- |
| **Spring Boot Actuator** | 指標生產者 | 收集應用內部指標（HTTP 請求、回應延遲、Tomcat 連線池、健康度）。 |
| **Micrometer Prometheus** | 格式轉換器 | 將 Actuator 內部度量轉換為 Prometheus 標準格式（OpenMetrics）。 |
| **Prometheus** | 收集器與 TSDB | 跨命名空間定時採集 `/actuator/prometheus` 並儲存時序資料。 |
| **Grafana** | 視覺化平台 | 查詢 Prometheus 數據並渲染即時儀表板與圖表。 |

---

## 🏗️ 監控架構

```text
┌────────────────────── OrbStack Kubernetes 叢集 (linux/arm64) ──────────────────────┐
│                                                                                    │
│  【應用程式命名空間: spring-boot-demo】（由 Argo CD Pull 同步管理）                 │
│   ├── [Spring Boot] (主程式，non-root) ──► 暴露 /actuator/prometheus (:8080)       │
│   ├── [Redis] (ClusterIP 內網快取資料庫，強制密碼認證)                              │
│   ├── [ServiceMonitor] (CRD 跨命名空間指標採集規則)                                │
│   └── [Tunnel] (選配 SSH 反向隧道，預設關閉 tunnel.enabled=false)                  │
│                                                                                    │
│                                 ▲ (跨命名空間內網指標採集)                         │
│                                 │                                                  │
│  【監控命名空間: monitoring】（本機一次性 Helm 初始化）                             │
│   ├── [Prometheus] (TSDB 時序庫)                                                   │
│   ├── [Node Exporter] (主機 CPU / 記憶體 / 磁碟監控)                               │
│   ├── [Kube-State-Metrics] (K8s Pod 狀態與重啟次數)                                │
│   └── [Grafana] (視覺化平台) ──► http://localhost:3000                             │
│                                                                                    │
└────────────────────────────────────────────────────────────────────────────────────┘
```

---

## 🛡️ 網路隔離與資安邊界

```text
┌──────────────────────── 本機開發環境 (macOS / OrbStack) ───────────────────────────┐
│                                                                                    │
│   開發者 ──► OrbStack LoadBalancer (http://localhost:8080) ──► [Spring Boot 主程式] │
│          ──► OrbStack LoadBalancer (http://localhost:3000) ──► [Grafana 視覺化平台] │
│          ──► kubectl port-forward (https://localhost:8443) ──► [Argo CD Web UI]    │
│   (若需臨時外網公開測試，可手動於 values 啟用 tunnel.enabled=true 掛載 Pinggy)      │
│                                                                                    │
├──────────────────────── 內部隔離區 (K8s Private Network) ──────────────────────────┤
│                                                                                    │
│   [Spring Boot 主程式] ──(ClusterIP:6379 + Secret 密碼)──► [Redis 快取資料庫]      │
│         │                                                                          │
│         └───(ServiceMonitor 內網採集)──────► [Prometheus] (外網隔離)               │
│                                                     │                              │
│                                                     ▼ (內部 PromQL 查詢)           │
│                                                [Grafana 視覺化平台]                │
│                                                                                    │
└────────────────────────────────────────────────────────────────────────────────────┘
```

| 項目 | 傳輸路徑 (起點 ➔ 終點) | 安全防護機制 |
| :--- | :--- | :--- |
| **應用存取** | 本機 ➔ Spring Boot (`:8080`) | 透過 OrbStack 本機 `LoadBalancer` 存取；預設關閉對外 Pinggy Tunnel，降低暴露面。 |
| **Redis 快取** | Spring Boot ➔ Redis (`:6379`) | 走 `ClusterIP` 內網專用通訊與手動建立之 Kubernetes Secret 密碼認證，外網隔離。 |
| **指標採集** | Prometheus ➔ Spring Boot (`:8080`) | 透過 `ServiceMonitor` 跨命名空間內網採集，無對外公開通訊埠。 |
| **儀表板查詢** | Grafana ➔ Prometheus (`TSDB`) | 執行內部 PromQL 查詢，服務僅限本地 `localhost:3000` 存取並由環境變數注入管理密碼。 |

---

<div id="helm-deploy"></div>

## 🏢 監控平台部署與 Argo CD 前置關聯

> 💡 **快速安裝指引**：具體 Helm 部署指令請參閱 [README.md 快速開始 - 2. 初始化監控平台](README.md#init-monitoring)。

* 🎯 **核心作用**：在獨立的 `monitoring` 命名空間建立常駐的 Prometheus 與 Grafana 平台，並向 Kubernetes 註冊 `monitoring.coreos.com/v1`（`ServiceMonitor`）CRD。
* ⚠️ **與 Argo CD 同步的前置順序**：因 [values-orbstack.yaml](gitops/apps/spring-boot-demo/values-orbstack.yaml) 維持 `serviceMonitor.enabled: true`，**必須先完成 `kube-prometheus-stack` 安裝（確保 `ServiceMonitor` CRD 已存在）再由 Argo CD 同步應用**；否則 Argo CD 會因叢集缺少該 CRD 而回報 `SyncFailed`。若在無監控平台的測試環境，可於環境覆寫檔暫設 `serviceMonitor.enabled: false`（Spring Boot 端點 `/actuator/prometheus` 仍可正常存取）。

| 參數設定 | 說明 |
| :--- | :--- |
| `--namespace monitoring` | 將監控組件與業務應用程式（`spring-boot-demo`）實體隔離。 |
| `--set grafana.service.type=LoadBalancer`<br>`--set grafana.service.port=3000` | 自動綁定本地 `3000` 埠，瀏覽器可直接透過 `http://localhost:3000` 存取。 |
| `--set prometheus...serviceMonitorSelectorNilUsesHelmValues=false` | **關鍵設定**。允許 Prometheus 自動跨命名空間採集 `spring-boot-demo` 下的 Spring Boot Actuator 指標。 |
| `--set grafana.adminPassword="${GRAFANA_ADMIN_PASSWORD:?...}"` | 透過本機環境變數注入 Grafana 管理員密碼並採 Fail-Fast 檢查（切勿將明文密碼寫入指令檔或版控）。 |

---

## 📂 Grafana 常用儀表板

| 監控項目 | 儀表板 / ID | 核心指標 |
| :--- | :--- | :--- |
| **K8s 叢集與節點** | 內建 `Compute Resources` & `Node Exporter` | 叢集 CPU/記憶體配額、Pod 狀態、主機 I/O 負載。 |
| **Spring Boot / JVM** | Dashboard ID **`11378`** (*JVM Micrometer*) | JVM Heap、GC 暫停、HTTP 請求量 (RPS) 與 Tomcat 連線數。 |

---

## 📈 常用 PromQL 與流量驗證

| 監控指標 | PromQL 查詢語法 | 說明 |
| :--- | :--- | :--- |
| **JVM Heap 記憶體** | `jvm_memory_used_bytes{area="heap"} / jvm_memory_max_bytes{area="heap"} * 100` | 計算堆積記憶體使用百分比 (%)。 |
| **系統 CPU 使用率** | `system_cpu_usage * 100` | 監控主機/容器整體 CPU 負載 (%)。 |
| **每秒請求量 (RPS)** | `rate(http_server_requests_seconds_count[1m])` | 統計最近 1 分鐘 HTTP 吞吐率。 |

**流量模擬測試**（發送 30 次請求以觀察 Grafana 即時波形）：
```bash
for i in {1..30}; do curl -s http://localhost:8080/ > /dev/null; done
```
