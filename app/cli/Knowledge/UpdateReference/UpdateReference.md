# 修改指定细则（UpdateReference）

先用 ReferenceUsage 展示两侧影响，若只改变其中一侧，请改用 CreateReference 并调整对应正文。只更新已存在的 id，三个内容字段均必填，不允许嵌套引用。

调用即执行。先展示变更并取得用户执行指令。将以下示例按实际情况改写为 UTF-8 JSON。

```json
{
  "key": "example_key",
  "id": "guide",
  "name": "说明",
  "purpose": "适用范围",
  "body": "完整细则"
}
```

```powershell
app\cli\Knowledge\UpdateReference\UpdateReference.bat --request C:\Temp\request.json --out C:\Temp\result.txt
```

检查退出码、结果文件中的实际变化和 History。若提示已生效但日志失败，先复核文件，不要重复提交。
