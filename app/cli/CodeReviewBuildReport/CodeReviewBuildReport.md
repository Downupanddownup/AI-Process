# 构建独立 Code Review 报告

调用：`CodeReviewBuildReport.bat --project <项目路径> --theme <当前主题目录> --vcs <git|svn> --analysis <analysis.json> --expected-facts-fingerprint <指纹>`。

构建器复核事实，原子生成 `CodeReview_时间戳` 目录，复制固定查看器、保存完整快照和初始状态。AI 漏列的变化标为 unknown；不存在的 changeId 或事实指纹变化会失败。返回 `reportRoot` 与校验结果。

## 快照差异说明

可选 fileExplanations[].diffExplanations 采用真实 changeId 下的文件内 D02 编号。primaryPointId、text 必填，relatedPointIds 与 findingIds 限同一文件。按 diff_engine 的连续差异块编号，使用本次快照复核，不能传入 F1-D02 组合短号。
