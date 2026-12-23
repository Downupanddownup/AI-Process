# 新增细则（CreateReference）

条目须存在。id 仅接受字母、数字、下划线、连字符，重复即拒绝。细则正文不可嵌套引用。创建后可用 Update 在指定场景引用。

调用即执行。先展示变更并取得用户执行指令。将以下示例按实际情况改写为 UTF-8 JSON。

```json
{
  "key": "example_key",
  "id": "guide2",
  "name": "补充说明",
  "purpose": "说明适用范围",
  "body": "细则内容"
}
```

```powershell
app\cli\Knowledge\CreateReference\CreateReference.bat --request C:\Temp\request.json --out C:\Temp\result.txt
```

检查退出码、结果文件中的实际变化和 History。若提示已生效但日志失败，先复核文件，不要重复提交。
