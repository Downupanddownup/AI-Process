以下路径相对于 AI Process 根目录。先看与问题相关的一行。维护已有报告时，先看这份报告实际携带的内容。维护后续生成方式时，再核对当前项目源码。

| 现象 | 先查什么 | 维护位置 |
|---|---|---|
| AI 不知道用哪个工具、填错目录或反复检查界面 | 用户实际复制的引用或正文、引用细则、命令说明是否互相矛盾 | app/modules/knowledge/data/code_review_report/ 下的 body.txt、references/report_contract/body.md、references/explanation_guide/body.md 和 references/delivery_checklist/body.md。用 app/cli/Knowledge/ 下的 Reference、Show 核对真实入口 |
| 选错工作副本、文件遗漏或归属可疑 | 比较执行记录、版本状态、facts.json、changes.diff 和 analysis.json。区分采集遗漏和人为分类 | app/code_review/ 下的 detect_vcs.py、vcs/、workflow.py。核对 tests/test_workflow.py、test_vcs_git.py、test_vcs_svn.py 和 test_svn_unversioned.py |
| 分组错误、引用失效、快照缺失或生成失败 | 核对批次、编号映射、前后指纹、纳入清单和报告 data/report.json | app/code_review/ 下的 workflow.py、report_builder.py、report_validator.py、snapshot_store.py 和 template_manifest.json。核对 tests/test_report_builder.py、test_snapshots.py |
| 软件打开后顺序、差异或进度异常 | 区分报告数据、当时快照、当前工作区和 state/review.json；确认是否仅旧报告出现 | app/code_review/ 下的 report_view.py、review_navigation.py、diff_view.py、refresh_service.py、review_state.py。核对 tests/test_viewer.py、test_review_state.py |
| 人引用了意见，但结果没写对 | 核对所选原文、位置、目标回复文件和实际追加结果 | app/code_review/ 下的 review_feedback.py、feedback_dialog.py 和 tests/test_review_feedback.py |

组合入口说明在 app/cli/CodeReview/CodeReview.md。prepare 负责准备材料，deliver 负责接收分析、构建与校验，可按约定打开。以下基础能力仍能单独使用，说明文件位于 app/cli/ 下对应的同名目录。

| 能力 | 可单独解决的问题 |
|---|---|
| CodeReviewDetectVcs | 确认 Git、SVN 根目录及是否需要用户选择 |
| CodeReviewExportFacts | 对照真实路径、状态和内容指纹排查采集遗漏 |
| CodeReviewBuildReport | 用真实变更标识的分析与预期指纹构建独立报告，区别于组合入口使用的短编号草稿 |
| CodeReviewValidateReport | 复查已有报告的结构、引用、快照、状态和入口 |
| CodeReviewOpenReport | 重新打开已有报告，避免因启动失败而重做业务分析 |

若需修改知识库，按 app/modules/knowledge/data/knowledge_capabilities/body.txt 核对分类、完整目标内容和现有细则。更新时保留仍需使用的细则。代码质量判断参照 app/modules/knowledge/data/maintainable_code_quality/body.txt。以上是定位线索，文件迁移时按职责查找现行入口。

## 快照差异说明

先区分内容选择、编号和显示。选点与详略查 code_review_report/references/explanation_guide/body.md，字段查 report_contract。编号沿 workflow.py、diff_points.py、diff_explanation_validation.py、report_builder.py、report_validator.py 核对。显示与引用查 diff_explanation_view.py、diff_view.py、review_feedback.py。独立报告缺文件查 template_manifest.json。更新知识时保留写作细则独立文件与正文引用，展示完整目标及细则增改删清单供人工复核。