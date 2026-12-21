# 导出 Code Review 版本事实

调用：`CodeReviewExportFacts.bat --project <项目路径> --vcs <git|svn> [--out <facts.json>]`。

输出稳定 `changeId`、变化类型、前后路径、内容指纹、二进制标记和 `factsFingerprint`。本命令用于单独导出，日常使用 CodeReview 的 prepare 获取差异和草稿，不修改 facts。Git 包含暂存与未跟踪语义；SVN 使用本地 BASE。退出码 0 成功、1 失败。
