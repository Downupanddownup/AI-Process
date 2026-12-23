# 移除维护说明（RemoveMaintenance）

仅移除 maintenance.txt。请先明确展示将移除的内容并确认操作。若文件不存在则返回没有变化。使用正文和全部细则保留。

调用即执行。先展示变更并取得用户执行指令。将以下示例按实际情况改写为 UTF-8 JSON。

```json
{
  "key": "example_key"
}
```

```powershell
app\cli\Knowledge\RemoveMaintenance\RemoveMaintenance.bat --request C:\Temp\request.json --out C:\Temp\result.txt
```

检查退出码、结果文件中的实际变化和 History。若提示已生效但日志失败，先复核文件，不要重复提交。
