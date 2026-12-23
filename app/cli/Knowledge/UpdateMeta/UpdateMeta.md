# 修改条目公共信息（UpdateMeta）

name、purpose、domain、kind 至少提供一项非空文本，其余保留。状态请用 SetStatus。

调用即执行。先展示变更并取得用户执行指令。将以下示例按实际情况改写为 UTF-8 JSON。

```json
{
  "key": "example_key",
  "purpose": "新的用途"
}
```

```powershell
app\cli\Knowledge\UpdateMeta\UpdateMeta.bat --request C:\Temp\request.json --out C:\Temp\result.txt
```

检查退出码、结果文件中的实际变化和 History。若提示已生效但日志失败，先复核文件，不要重复提交。
