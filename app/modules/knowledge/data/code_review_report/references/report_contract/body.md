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

## 快照差异说明

prepare 返回 diffPoints 路径。diff_points.json 按 files.F1.points 等列出本批次差异点。before、after 为两侧源码闭区间，缺失为 null。reason 解释无点原因。清单只读，不改 batch、事实或范围。

fileExplanations 项下可选 diffExplanations 数组。每项必填 primaryPointId、非空 text，可选 relatedPointIds、findingIds。只引用本批本文件可用点，关联点不重复、不含主点；建议编号必须唯一且属于同一文件。仅 ai、mixed 可挂说明。新增、整文件删除和无点文件不填或填空数组。

text 沿用一个字符串，JSON 中用 \n 分隔“改了什么”和“为什么改”两行，解码后为真实换行。旧报告仍按原文读取。

示例（假定 F1 有对应位置）：

~~~json
"diffExplanations": [
  {"primaryPointId":"F1-D02","relatedPointIds":["F1-D03"],"text":"改了什么　设置重试上限并在耗尽次数后退出。\n为什么改　持续失败时，无限重试会占用发送任务。"},
  {"primaryPointId":"F1-D04","text":"改了什么　删除调用方的重复检查。\n为什么改　根据代码推测，校验已经下移。还有哪些入口绕过下游校验仍待核实。"}
]
~~~

成品由工具生成说明编号和快照范围。独立 build-report 使用真实 changeId 和文件内 D02 形式，不能混用组合命令短号。