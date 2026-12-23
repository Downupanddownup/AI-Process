# 写入单个场景正文（Update）

scene 省略时写 usage，maintenance 用于新增或更新维护说明。body 是该场景完整非空正文。不得附带 maintenance、references 或公共信息。新引用先用 CreateReference 建好。删除维护内容另用 RemoveMaintenance。

调用即执行。先展示变更并取得用户执行指令。将以下示例按实际情况改写为 UTF-8 JSON。

```json
{
  "key": "example_key",
  "scene": "maintenance",
  "body": "这条知识的价值与修改规则。"
}
```

```powershell
app\cli\Knowledge\Update\Update.bat --request C:\Temp\request.json --out C:\Temp\result.txt
```

检查退出码、结果文件中的实际变化和 History。若提示已生效但日志失败，先复核文件，不要重复提交。
