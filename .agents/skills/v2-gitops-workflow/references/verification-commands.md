# 本機預檢與獨立驗收指令參考

> 本檔由 [SKILL.md](../SKILL.md) 於執行模式 A（本機預檢）與模式 B（獨立驗收）時按需查閱。所有驗證結果須依 [AGENTS.md](../../../../AGENTS.md) 第 4 節三項判定基準回報狀態；指令中之 `--severity` 與 `-n` 參數須以 [docs/v2-gitops-plan.md](../../../../docs/v2-gitops-plan.md) 第 1 節最新拍板值為準。

## 1. Spring Boot 建置與既有單測（依 [AGENTS.md](../../../../AGENTS.md) 第 2.1 條「商業邏輯與 API 契約凍結」紅線及第 4 節「既有行為基準」，驗證 `src/main/java/` 既有商業邏輯與 `src/test/` 單元測試未被破壞）
- 僅建置：`./mvnw -DskipTests compile`
- 單元測試：`./mvnw test`

## 2. 容器建置與非 root／ARM64 架構驗證
- ARM64 建置：`docker build --platform linux/arm64 -t spring-boot-demo:local .`
- 架構與執行身分檢查：`docker inspect --format '{{.Architecture}} {{.Config.User}}' spring-boot-demo:local`

## 3. Helm 與 Kubernetes 靜態檢查
- Helm 語法與結構檢查：`helm lint charts/spring-boot-demo`
- K8s 安全與最佳實務檢查：`helm template spring-boot-demo charts/spring-boot-demo | kube-linter lint -`

## 4. 資安掃描（本機預檢，對齊 GitHub Actions 與 `docs/v2-gitops-plan.md` 門檻）
- SAST 靜態掃描：`semgrep scan --config auto`
- 專案檔案系統掃描：`trivy fs --scanners vuln,misconfig,secret --severity CRITICAL .`
- Helm Chart 設定掃描：`trivy config --severity CRITICAL charts/spring-boot-demo`
- 容器映像弱點掃描：`trivy image --severity CRITICAL spring-boot-demo:local`

## 5. OrbStack Kubernetes 與 Argo CD 實機確認
- 確認叢集 Context（須為 `orbstack`）：`kubectl config current-context`
- 檢視應用 Pod 與 Service：`kubectl get pods,svc -n spring-boot-demo`
- 檢視 Argo CD Application 同步狀態：`kubectl get application -n argocd`
