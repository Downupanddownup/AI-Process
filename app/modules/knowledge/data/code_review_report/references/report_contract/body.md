日常只编辑 prepare 生成的 analysis.json。保留 batch，按 files 和 changes.diff 的 F1、F2 等短编号填写 changeId 和 fileIds。脚本负责还原真实标识。编号仅本批有效。

其余根字段：taskSummary、fileExplanations、businessGroups、qualityFindings。

fileExplanations 每项必须包含 changeId、origin、summary、functions。origin 只能是 ai、preexisting、mixed、unknown。只有 ai 和 mixed 计入当轮审阅；mixed 的完整差异可能含原有修改，必须明确提示。functions 使用 name 和 summary 说明相关函数，不抄整段代码。

businessGroups 每项包含 id、title、fileIds。同一文件可进入多个业务组；通用工具和中间件可放技术支撑组。fileIds 只能引用已纳入的 changeId。

businessGroups 数组和组内 fileIds 数组同时是人工推荐阅读顺序，查看器按此顺序展示和翻页。组间先排决定其他流程的主规则或共享约束，再排依赖分支；相互独立时优先高风险、混合归属和有明确疑点的组。组内先排理解所需的字段与接口，再排核心判断、写入、调用方及相关测试，机械改动靠后。顺序取决于本次任务含义，不按扩展名、类名或行数机械排列。

qualityFindings 每项包含 id、changeId、basis、consequence、status，建议补充 location。status 区分 inference 与 verified。建议必须能回到真实位置，不能只写泛泛风格意见。

不得修改 facts，不得遗漏 VCS 变化后宣称范围完整。日常 deliver 会拦截漏填、重复、无效引用和未分组的纳入文件。归属确实无法判断时明确填 unknown 并在 summary 说明原因。原有改动填 preexisting 并说明排除依据。无相关函数或质量建议可用空数组。建议只引用纳入文件。

旧版 BuildReport 仍使用真实 changeId，不需要 batch。旧入口漏列时自动补 unknown 并告警。

### 日常填写样例

假设 prepare 返回 F1（本次修改的重试逻辑）和 F2（原有配置改动）。保留草稿中的真实 batch 和文件编号。F2 要说明排除依据，不进业务组。functions 中每项是对象，fileIds 中每项是短编号字符串。

```json
{
  "batch": "保留工具生成的原值",
  "taskSummary": "限制短信发送失败后的重试次数",
  "fileExplanations": [
    {
      "changeId": "F1",
      "origin": "ai",
      "summary": "发送失败后最多重试两次，避免无限重试。",
      "functions": [
        {
          "name": "retry_send",
          "summary": "达到重试上限后返回失败。"
        }
      ]
    },
    {
      "changeId": "F2",
      "origin": "preexisting",
      "summary": "执行记录显示本机配置在任务开始前已修改，本次未改动。",
      "functions": []
    }
  ],
  "businessGroups": [
    {
      "id": "G1",
      "title": "发送失败后的重试",
      "fileIds": [
        "F1"
      ]
    }
  ],
  "qualityFindings": [
    {
      "id": "R1",
      "changeId": "F1",
      "location": "retry_send 的超时分支",
      "basis": "超时会再次发送，尚未确认服务端是否按请求标识去重。",
      "consequence": "若首次发送已成功但响应超时，用户可能收到重复短信。建议核实去重机制。",
      "status": "inference"
    }
  ]
}
```

样例只演示格式。建议必须有本次代码依据，没有可靠问题时将 qualityFindings 填为 []。