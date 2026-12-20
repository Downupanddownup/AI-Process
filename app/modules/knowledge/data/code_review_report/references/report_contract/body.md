analysis.json 根字段：taskSummary、fileExplanations、businessGroups、qualityFindings，可选 exclusions 和 unresolved。

fileExplanations 每项必须包含 changeId、origin、summary、functions。origin 只能是 ai、preexisting、mixed、unknown。只有 ai 和 mixed 计入当轮审阅；mixed 的完整差异可能含原有修改，必须明确提示。functions 使用 name 和 summary 说明相关函数，不抄整段代码。

businessGroups 每项包含 id、title、fileIds。同一文件可进入多个业务组；通用工具和中间件可放技术支撑组。fileIds 只能引用已纳入的 changeId。

businessGroups 数组和组内 fileIds 数组同时是人工推荐阅读顺序，查看器按此顺序展示和翻页。组间先排决定其他流程的主规则或共享约束，再排依赖分支；相互独立时优先高风险、混合归属和有明确疑点的组。组内先排理解所需的字段与接口，再排核心判断、写入、调用方及相关测试，机械改动靠后。顺序取决于本次任务含义，不按扩展名、类名或行数机械排列。

qualityFindings 每项包含 id、changeId、basis、consequence、status，建议补充 location。status 区分 inference 与 verified。建议必须能回到真实位置，不能只写泛泛风格意见。

不得修改 facts，不得遗漏 VCS 变化后宣称范围完整。工具会将漏列项补为 unknown 并给出警告。