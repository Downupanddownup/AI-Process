# 校验 Code Review 报告成品

调用：`CodeReviewValidateReport.bat --report <报告目录>`。

检查数据版本、文件与业务引用、质量建议、快照指纹、审阅状态、BAT 和独立查看器入口。输出 `valid`、`errors`、`warnings`、`requiresAttention`；结构无效时退出码为 1。存在未知归属仍可查看，但交付时必须说明。
