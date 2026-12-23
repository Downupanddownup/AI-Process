# 删除指定细则目录（DeleteReference）

先用 ReferenceUsage 查看影响并展示待删除内容。任一正文仍引用就拒绝删除并列出所在文件和行号。正文无法读取时不得删除。

调用即执行。先展示变更并取得用户执行指令。将以下示例按实际情况改写为 UTF-8 JSON。

```json
{
  "key": "example_key",
  "id": "guide"
}
```

```powershell
app\cli\Knowledge\DeleteReference\DeleteReference.bat --request C:\Temp\request.json --out C:\Temp\result.txt
```

检查退出码、结果文件中的实际变化和 History。若提示已生效但日志失败，先复核文件，不要重复提交。
