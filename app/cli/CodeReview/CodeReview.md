# 日常生成 Code Review 报告

在 AI Process 根目录运行。路径使用绝对路径，输出为 UTF-8 JSON。

1. `app\cli\CodeReview\CodeReview.bat prepare --project "<项目目录>"`
2. 阅读返回的 files（短编号、状态、路径）及 work 目录中的 changes.diff，对照任务记录和源码填写该目录的 analysis.json。facts.json 只读。分析契约见 app/modules/knowledge/data/code_review_report/references/report_contract/body.md。
3. `app\cli\CodeReview\CodeReview.bat deliver --work "<返回的 work>" --theme "<本次主题目录>" --open`

prepare 在系统临时目录内建立独立批次。双工作副本返回 requiresChoice、roots 和退出码 2，尚未采集。列出 Git HEAD 和 SVN BASE 的范围，由用户选择后重试 prepare 并追加 `--vcs git` 或 `--vcs svn`。用户本次已指定可直接带参。探测异常先排查。差异按 F 编号分段，可批量读取。二进制、编码异常和空差异关注状态及原文件。

deliver 自动核对批次和变化，生成前校验分析，发布前校验快照和成品。结果含 reportRoot、counts（按归属分别计数，纳入数为 ai 加 mixed）、attention、findings、validation。省略 --open 则仅生成。退出码 1 时读错误和输出。分析错误修正原草稿重试，工作区变化重新 prepare，按路径核对受影响的结论和编号，不覆盖旧草稿。仅启动失败保留成品，用 CodeReviewOpenReport 重试。launched 仅说明发出了启动请求。

临时材料含本地代码和草稿。交付后确认无需复用时可清理本批 work，不能将其随报告分发。

## 快照差异说明

prepare 返回 diffPoints，指向本批只读 diff_points.json。先读报告生成条目的 report_contract 和 explanation_guide，再按文件选点。按 F1-D02 格式填写 diffExplanations。错号重读原文后修正草稿，在当前批次重试。批次、指纹或规则不匹配时核对材料并按需重新准备。
