# 构建独立 Code Review 报告

调用：`CodeReviewBuildReport.bat --project <项目路径> --theme <当前主题目录> --vcs <git|svn> --analysis <analysis.json> --expected-facts-fingerprint <指纹>`。

构建器复核事实，原子生成 `CodeReview_时间戳` 目录，复制固定查看器、保存完整快照和初始状态。AI 漏列的变化标为 unknown；不存在的 changeId 或事实指纹变化会失败。返回 `reportRoot` 与校验结果。
