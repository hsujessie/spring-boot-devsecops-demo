---
name: v2-gitops-workflow
description: >-
  Project runbook for evolving spring-boot-demo from v1 script deployment to v2
  GitOps (ARM64 non-root container, Helm Chart, GitHub Actions DevSecOps CI,
  and OrbStack Kubernetes + Argo CD). Use this skill whenever the user says to
  read SKILL.md, resume the v2 GitOps plan, start or continue a stage, or run
  independent verification for a completed stage.
---

本 Skill 是本專案每次開啟新對話時的**標準作業程序（SOP）**。紅線規範與判定基準的唯一事實來源為 [AGENTS.md](../../../AGENTS.md)，架構決策與四階段清單為 [docs/v2-gitops-plan.md](../../../docs/v2-gitops-plan.md)，各階段驗證指令集中於 [verification-commands.md](./references/verification-commands.md)。本檔不重述其內容，僅定義開工、實作、驗收與交接步驟。

> **全域停止原則（最高優先）**  
> 執行任何步驟期間，只要發現以下任一情況——**漏洞、文件與現況衝突、範圍外牽連（含既有商業邏輯／API）、資安或環境阻斷、或任何不明確之處**——**一律立即停止所有寫入與高風險動作**（禁止猜測、降級安全設定、繞過檢查或自行 `git reset`／還原現場）。可先完成必要唯讀排查以定位問題，接著固定回報 **① 目前已異動檔案（現場狀態）② 問題與定位 ③ 影響與風險 ④ 可行選項與利弊**，**交由使用者（人）自行決定後才能繼續動作**。

---

## 1. 每次開工必做（Bootstrapping）

當使用者說「去讀 `SKILL.md`」或啟動新對話時，**先執行以下三步，再動手改任何檔案**：

1. **讀取唯一事實來源**：
   - 確認遵守 [AGENTS.md](../../../AGENTS.md) 的紅線與誠實驗證原則。
   - 讀取 [docs/v2-gitops-plan.md](../../../docs/v2-gitops-plan.md)，取得最新的**架構決策紀錄**、**各階段勾選進度**與**最近一次驗證紀錄**。若目標階段仍有 `【待確認】` 決策，立即停止並**交由使用者（人）決定後才能繼續**。
2. **檢查 Git 現況**：
   - 執行 `git branch --show-current` 與 `git status -s`，確認分支與工作目錄狀態。
   - 若目前位於 `main` 分支，或工作目錄存在未提交異動，**一律停止動作並交由使用者（人）自行決定處理方式後才能繼續**。
3. **簡短對齊現況並決定模式**：
   - 用 3–5 行回報：「目前分支／工作目錄狀態 → 已完成階段 → 下一個未完成階段」。
   - 若使用者已明確指定模式與階段且無上述阻斷狀況，直接進入對應模式；否則詢問本次要進行：
     - **模式 A：實作下一個階段**（小步修改並執行本機預檢）
     - **模式 B：獨立驗收已完成階段**（逐項實測並回填驗證紀錄）

---

## 2. 模式 A：階段實作 SOP

嚴格依 [docs/v2-gitops-plan.md](../../../docs/v2-gitops-plan.md) 的**架構決策紀錄**與**四階段順序**推進，一次只做一個階段（或階段內一個小步），不順手做範圍外重構：

1. **改檔前先交由使用者（人）決定**：列出預計新增／修改的檔案與預期影響，**交由使用者（人）自行決定並同意後才能開始修改檔案**；若發現專案現況與決策表衝突或存在疑問，依全域停止原則停下待人決定。
2. **實作與本機預檢**：
   - 新增或修改**所有文字檔（僅 Windows `.cmd` 與 `.bat` 除外）**一律使用 **LF** 換行符號，並遵守 `.gitattributes` 規範。
   - 依 [verification-commands.md](./references/verification-commands.md) 對應指令與該階段驗收標準進行本機檢查，按 `AGENTS.md` 第 4 節判定基準誠實回報狀態（`PASS` / `FAIL` / `BLOCKED` / `NOT RUN`）。**模式 A 不可勾選 `docs/v2-gitops-plan.md` 中「驗收標準」的 `- [x]`**，留給模式 B 獨立驗收。
3. **提交前交由使用者（人）決定**：呈現完整異動檔案清單、`git diff` 摘要與檢查結果，**交由使用者（人）決定後才執行本機 `git commit`**（絕不主動 `git push`）。
4. **銜接獨立驗收**：階段實作完成後，詢問使用者（人）是否要協助啟動獨立 `sub-agent` 依模式 B 進行獨立驗證（或由使用者自行另開新對話執行），**交由使用者（人）決定後才動作**。若由 `sub-agent` 執行，該 `sub-agent` 僅負責唯讀實測與回報證據，**禁止自行修改任何檔案或執行 `git commit`**，統一回到主對話交由使用者（人）決定後再回填計畫檔與提交。

---

## 3. 模式 B：獨立驗收 SOP

用於獨立 `sub-agent` 或新對話中審查與實測前一個階段的成果：**預設為只讀模式，禁止修改程式碼與設定檔**（若為 `sub-agent`，連 `docs/v2-gitops-plan.md` 亦不直接寫入且不執行 `git commit`，僅回報結果交由主對話與人決定），且**不可用靜態檢查替代實機驗證**：

1. **逐項實測**：依 [docs/v2-gitops-plan.md](../../../docs/v2-gitops-plan.md) 該階段的**驗收標準**與已拍板**架構決策**，搭配 [verification-commands.md](./references/verification-commands.md) 對應指令實際執行驗證（包含正向檢查與計畫要求的負向／漂移／回滾驗證）。
2. **誠實回報與異常停止**：依 `AGENTS.md` 第 4 節三項判定基準，僅使用 `PASS`、`FAIL`、`BLOCKED`、`NOT RUN` 四種狀態並附實際指令輸出摘要。若發現 `FAIL`、漏洞或設定衝突，**一律立即停止動作，不擅自修改程式碼或設定檔**，清楚列出錯誤訊息與定位，**交由使用者（人）自行決定後續處置後才能繼續**。
3. **回填計畫檔**：**經使用者（人）確認後**，由主對話（或新對話）更新 [docs/v2-gitops-plan.md](../../../docs/v2-gitops-plan.md)（`sub-agent` 僅回報結果，不直接寫入）：
   - 僅對實測確認 `PASS` 的項目勾選 `- [x]`；`FAIL`、`BLOCKED`、`NOT RUN` 項目**一律不可勾選**。
   - 無論結果為 `PASS`、`FAIL` 或 `BLOCKED`，皆須如實於第 3 節「驗證紀錄」新增一列（日期、階段、Commit SHA、檢查項目、狀態、證據摘要）。
4. **提交前交由使用者（人）決定**：呈現 `docs/v2-gitops-plan.md` 的 `git diff` 摘要，**交由使用者（人）決定後才執行本機 `git commit`**（絕不主動 `git push`）。

---

## 4. 收尾交接（End of Session）

每次對話結束前，簡短輸出以下四點：
1. 本次已完成項目與修改檔案。
2. 實際執行的驗證指令與狀態（`PASS` / `FAIL` / `BLOCKED` / `NOT RUN`）。
3. 是否已更新 `docs/v2-gitops-plan.md` 與本機 `git commit` 狀態。
4. 下次開啟新對話建議接著做的第一步。
