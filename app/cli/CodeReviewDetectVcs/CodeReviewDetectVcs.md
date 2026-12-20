# 检测 Code Review 工作副本

调用：`CodeReviewDetectVcs.bat --project <项目路径>`。

输出 JSON：`available`、`roots`、`requiresChoice` 和本机命令路径。同时存在 Git 与 SVN 时必须把选择交给用户；后续 ExportFacts 使用用户选定的 `--vcs`。只读，不访问远程仓库。
