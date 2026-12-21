# 独立校验 Code Review 报告

调用 `CodeReviewValidateReport.bat --report <报告目录>` 复查已有报告。检查版本、引用、应审文件与快照一一对应、前后内容指纹、审阅状态、BAT 和查看器入口。返回 valid、errors、warnings、requiresAttention，校验失败退出码 1。新报告构建时已有校验，日常无需重复调用。
