# AI 協作指引 — `spring-boot-demo`（v1 腳本部署 → v2 GitOps 演進）

本檔是專案根目錄的 AI 協作總入口，適用於所有協助本專案的 AI 工具。規則以「精簡、可執行、安全、誠實驗證」為原則，專注於基礎架構與 DevOps／GitOps 交付演進。

## 1. 專案目標與技術棧

- **演進目標**：將既有 `spring-boot-demo` 從 v1 腳本部署，演進為 v2 宣告式 GitOps 架構。
- **既有應用**：Spring Boot 3 REST API（以專案現有的 Maven 或 Gradle 設定為準）。
- **本機叢集環境**：macOS Apple Silicon（`linux/arm64`）上的 **OrbStack Kubernetes**。
- **交付與資安工具鏈**：
  - 容器：Multi-stage `Dockerfile`（非 root 執行、相容 `linux/arm64`）。
  - 封裝：Helm Chart。
  - CI 與資安掃描：GitHub Actions（整合 `Semgrep`、`Trivy`、`helm lint`、`kube-linter`）。
  - CD 與部署：Argo CD（GitOps Pull 模式）。

## 2. 不可逾越的紅線

1. **商業邏輯與 API 契約凍結**：不重寫、不重構既有 Spring Boot 商業邏輯與既有 REST API 契約（路徑、請求／回應格式、狀態碼）。僅允許為了容器化、健康探針（Actuator）或外部化組態進行最小必要調整，且動手前須先說明影響。
2. **ARM64 與非 root 容器基線**：
   - 基底映像與建置產物必須明確相容 `linux/arm64`（OrbStack Apple Silicon）。
   - `Dockerfile` 必須採用 Multi-stage build 並切換至非 root 使用者（`USER`）。
   - Kubernetes Pod／Container `securityContext` 預設套用最小權限：`runAsNonRoot: true`、`allowPrivilegeEscalation: false`、`capabilities.drop: ["ALL"]`（必要時加上 `readOnlyRootFilesystem: true`）。
3. **嚴守 GitOps Pull 模式**：GitHub Actions 僅負責建置、測試、資安掃描、映像推送與宣告式設定驗證；**禁止**在 CI 中直接執行 `kubectl apply` 或 `helm upgrade` 推送至叢集，所有叢集狀態一律由 Argo CD 拉取同步。
4. **機密零入版控**：密碼、Token、API Key、憑證、Kubeconfig 與私人 Registry 憑證一律透過環境變數或 Kubernetes Secret 外部注入，絕不寫入程式碼、`values.yaml`、Workflow、Log 或範例檔；缺少必要設定時應啟動即失敗（fail-fast）。
5. **禁止為綠燈繞過資安掃描**：不得為了讓 CI 通過而停用掃描規則、縮小掃描範圍、刪除既有測試，或加入無具體理由的抑制標記（如無依據的 `nosemgrep`、`.trivyignore`、`kube-linter` 忽略註解）。無法修正時須如實揭露原因與風險，由開發者決定。

## 3. 協作節奏（先確認、再動手、分開驗）

1. **先列決策再實作**：遇到規格未定的架構選擇（例如 Image Registry、Secret 方案、Trivy／Semgrep 阻斷門檻、Argo CD Auto-Sync／Self-Heal 策略、Namespace 規劃），AI 應先列出選項與利弊由開發者拍板，不得自行猜測定案。
2. **小步推進**：依 `docs/v2-gitops-plan.md` 的階段推進（Container → Helm → CI 資安 → Argo CD），每次只改動當次任務相關檔案，不順手做範圍外的大規模重構。
3. **實作與驗證分離**：寫完設定與程式後，建議開啟**新的 AI 對話**進行獨立審查與驗證，避免同一上下文陷入盲點。
4. **推版與高風險操作由人掌控**：
   - AI 不主動執行 `git push`、`git push --force`、合併 PR，或對 Kubernetes 叢集／資料庫執行破壞性刪除（`kubectl delete namespace`、清庫等）。
   - 準備提交或推版前，先呈現完整異動檔案清單、`git diff` 摘要與實際檢查結果，待開發者確認後執行。

## 4. 誠實驗證原則

回報任何檢查與測試結果時，僅使用以下四種狀態，**只有實機或實際工具跑完且符合預期才算 `PASS`**：

- `PASS`：已實際執行，結果與預期一致並附輸出摘要。
- `FAIL`：已實際執行，結果不符預期（附錯誤訊息與定位）。
- `BLOCKED`：環境未啟動（如 OrbStack／Argo CD 未就緒）、缺少憑證或前置條件而無法執行。
- `NOT RUN`：本次未執行（說明原因）。

> 特別注意：`docker build`、`helm lint` 或靜態掃描通過，**不等於** OrbStack Kubernetes 上的 Argo CD 部署與既有 REST API 驗證通過；兩者必須分開回報。

## 5. 常用檢查與驗證指令參考

> 實際指令依專案建置工具（Maven `./mvnw` 或 Gradle `./gradlew`）與 Chart 路徑微調。

- **Spring Boot 建置與既有單測（確認未破壞商業邏輯）**：
  - Maven：`./mvnw -DskipTests compile`（僅建置）／`./mvnw test`（單元測試）
  - Gradle：`./gradlew compileJava`（僅建置）／`./gradlew test`（單元測試）
- **容器建置與非 root／架構驗證**：
  - `docker build --platform linux/arm64 -t spring-boot-demo:local .`
  - `docker inspect --format '{{.Architecture}} {{.Config.User}}' spring-boot-demo:local`
- **Helm 與 K8s 靜態檢查**：
  - `helm lint charts/spring-boot-demo`
  - `helm template spring-boot-demo charts/spring-boot-demo | kube-linter lint -`
- **資安掃描（本機預檢，對齊 GitHub Actions）**：
  - `semgrep scan --config auto`
  - `trivy fs --scanners vuln,misconfig,secret .`
  - `trivy image spring-boot-demo:local`
- **OrbStack K8s 與 Argo CD 實機確認**：
  - `kubectl config current-context`（確認指向 `orbstack`）
  - `kubectl get pods,svc -n <namespace>`
  - `kubectl get application -n argocd`
