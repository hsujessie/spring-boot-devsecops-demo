本檔是專案根目錄的 AI 協作總入口，適用於所有協助本專案的 AI 工具。
### 相關文件索引
- 專案執行手冊（每次開工、階段實作與獨立驗收的固定 SOP）：`.agents/skills/v2-gitops-workflow/SKILL.md`
- 驗證指令參考： `.agents/skills/v2-gitops-workflow/references/verification-commands.md`
- 專案進度與架構決策： `docs/v2-gitops-plan.md`。

## 1. 專案目標與技術棧

- **演進目標**：將既有 `spring-boot-demo` 從 v1 腳本部署，演進為 v2 宣告式 GitOps 架構。
- **既有應用**：Spring Boot 4.1.0 / Java 26 REST API（以專案 `pom.xml` 與 Maven Wrapper `./mvnw` 為準）。
- **本機叢集環境**：macOS Apple Silicon（`linux/arm64`）上的 **OrbStack Kubernetes**。
- **交付與資安工具鏈**：
  - 容器：Multi-stage `Dockerfile`（非 root 執行、相容 `linux/arm64`）。
  - 封裝：Helm Chart。
  - CI 與資安掃描：GitHub Actions（整合 `Semgrep`、`Trivy`、`helm lint`、`kube-linter`）。
  - CD 與部署：Argo CD（GitOps Pull 模式）。

## 2. 不可逾越的紅線

1. **商業邏輯與 API 契約凍結**：
   - **禁止修改**：不得修改 `src/main/java/` 內的商業邏輯與既有 REST API 契約（路徑、請求／回應格式、狀態碼），亦不得刪除 `src/test/` 既有測試，或以任何方式削弱測試覆蓋與驗證力，包含：加入 `@Disabled`／`@Ignore` 停用測試、刪除或放寬斷言（assertion）、註解失敗測試案例，或在驗收階段以 `-DskipTests`／`-Dmaven.test.skip=true` 跳過測試以偽裝通過。
   - **僅允許修改以下組態與交付檔**（且改檔前須先說明影響，**交由使用者（人）決定後才能修改**）：
     - `src/main/resources/application*.properties`（或 `.yml`）：僅限設定 Actuator 健康探針（liveness／readiness）與透過環境變數外部化組態（僅限外部依賴的連線主機、埠號、逾時與認證憑證參數，例如 `REDIS_HOST`、`REDIS_PORT`、`REDIS_PASSWORD`）。
     - `pom.xml`：僅限因資安漏洞修補（依賴升級）或健康探針所需之必要依賴調整。
     - 交付與基礎架構檔：`Dockerfile`、`.dockerignore`、`charts/`、`gitops/`、`.github/workflows/`。
2. **ARM64 與非 root 容器基線**：
   - 基底映像與建置產物必須明確相容 `linux/arm64`（OrbStack Apple Silicon）。
   - `Dockerfile` 必須採用 Multi-stage build 並切換至非 root 使用者（`USER`）。
   - Kubernetes Pod／Container `securityContext` 預設套用最小權限：`runAsNonRoot: true`、`allowPrivilegeEscalation: false`、`capabilities.drop: ["ALL"]`，且 **`readOnlyRootFilesystem: true` 為預設必設項目**（應用程式寫入暫存檔須掛載 `emptyDir` 至 `/tmp` 或其他明確宣告的可寫路徑）；**僅當**容器內程式因套件架構限制而無法透過掛載可寫目錄啟動時，才可申請例外關閉，且須在對應 YAML 註解技術原因並**交由使用者（人）決定**。
3. **嚴守 GitOps Pull 模式**：GitHub Actions 僅負責建置、測試、資安掃描、映像推送與宣告式設定驗證；**禁止**在 CI 中直接執行 `kubectl apply` 或 `helm upgrade` 推送至叢集，所有叢集狀態一律由 Argo CD 拉取同步。
4. **機密零入版控與缺漏即失敗（Fail-Fast）**：
   - 密碼、Token、API Key、憑證、Kubeconfig 與私人 Registry 憑證一律透過環境變數或 Kubernetes Secret 外部注入，絕不寫入程式碼、`values.yaml`、Workflow、Log 或範例檔。
   - **必要設定範圍**：指應用程式與附屬元件啟動、連線或部署驗證不可或缺的外部組態與機密，具體包含：① 外部資料庫／快取連線位址、埠號與認證密碼（例如外部 Redis 的 `REDIS_HOST`、`REDIS_PORT`、`REDIS_PASSWORD`）；② 私有 Container Registry 拉取憑證（`imagePullSecret`）；③ 監控平台管理員密碼（`GRAFANA_ADMIN_PASSWORD`）；④ 任何第三方服務 API 金鑰或認證憑證。
   - **禁止提供硬編碼預設密碼或測試用後備憑證**；缺少上述任一必要設定時，應用或安裝指令須立即終止啟動並回報缺漏的設定名稱（fail-fast）。
5. **禁止為綠燈繞過資安掃描**：不得為了讓 CI 通過而停用掃描規則、縮小掃描範圍、刪除既有測試，或加入無具體理由的抑制標記（如無依據的 `nosemgrep`、`.trivyignore`、`kube-linter` 忽略註解）。無法修正時須如實揭露原因與風險，由使用者（人）決定。

## 3. 協作節奏（先確認、再動手、分開驗）

1. **先列決策再實作**：遇未定規格或未經使用者（人）確認的項目，一律立即停止並列出具體選項與利弊，須獲使用者（人）明確指示後才可繼續，不得自行猜測定案。
2. **小步推進**：依 `docs/v2-gitops-plan.md` 的階段推進（Container → Helm → CI 資安 → Argo CD），每次只改動當次任務相關檔案，不順手做範圍外重構。
3. **實作與驗證分離**：寫完設定與程式後，詢問使用者（人）是否啟動獨立 `sub-agent`（或另開新對話）進行只讀審查與實機驗證，避免同一上下文陷入盲點。
4. **高風險操作與不可自行主動執行清單**：
   未經使用者（人）明確決定與指示，AI **一律禁止自行主動執行**以下所有行為：
   - **Git 遠端與歷史改寫**：`git push`、`git push --force`、`git reset --hard`、`git checkout -- <file>`、刪除本機或遠端分支、建立或合併 Pull Request。
   - **本機改檔與提交**：
     - 修改任何既有檔案（動手前須先說明異動與影響）。
     - 執行 `git commit`（提交前須先呈現異動清單、`git diff` 摘要與檢查結果）。
   - **Kubernetes 破壞性與叢集狀態變更**：`kubectl delete`（包含 Namespace、Deployment、Pod、Service、Secret、ConfigMap、Application、AppProject）、`kubectl apply`、`kubectl edit`、`kubectl patch`、`helm upgrade`、`helm uninstall`。
   - **資料與快取清空**：對 Redis 執行 `FLUSHALL`／`FLUSHDB`，或刪除持久化儲存資源（PVC／PV）。
   - **外部平台與憑證異動**：新增、修改或刪除 GitHub Secrets、GHCR／Docker Hub 倉庫權限與 Token，或修改本機 Kubeconfig。

## 4. 誠實驗證原則

### 判定基準（預期標準）
所有檢查與驗證之「預期結果」，**一律以下列三項為唯一判定依據**：
1. **`docs/v2-gitops-plan.md`**：第 1 節已拍板的架構決策，以及第 2 節對應階段的驗收標準。
2. **`AGENTS.md` 第 2 節**：五條不可逾越的紅線。
3. **既有行為基準**：`src/test/` 全數單元測試，以及 v1 既有 REST API 的路徑、請求／回應格式與 HTTP 狀態碼。

### 驗證狀態定義
回報任何檢查與測試結果時，僅使用以下四種狀態，**只有實機或實際工具跑完且完全符合上述三項判定基準才算 `PASS`**：

- `PASS`：已實際執行對應指令或實機驗證（退出碼為 `0`），實際輸出**完全符合上述三項判定基準**（且未以停用規則、縮小掃描範圍或安全降級換取通過），並附實際輸出摘要。
- `FAIL`：已實際執行，但退出碼非 `0`，或實際輸出**違反上述任一判定基準**（未達 `docs/v2-gitops-plan.md` 驗收標準／架構決策、觸犯 `AGENTS.md` 紅線，或破壞既有測試／API 行為），並附完整錯誤訊息與問題定位。
- `BLOCKED`：環境未啟動（如 OrbStack／Argo CD 未就緒）、缺少憑證或前置條件未滿足而無法執行。
- `NOT RUN`：本次未執行（須說明原因）。

> 特別注意：`docker build`、`helm lint` 或靜態掃描通過，**不等於** OrbStack Kubernetes 上的 Argo CD 部署與既有 REST API 驗證通過；兩者必須分開回報。
