# 修改知识（Update）

按完整目标内容修改一条已有知识。调用即写入，AI必须先在对话中展示目标内容并取得执行指令。

## 调用

```powershell
Start-Process -FilePath "app\cli\Knowledge\Update\Update.bat" -ArgumentList '--request','C:\Temp\update.json' -WindowStyle Hidden -Wait
```

`--out 路径`可指定结果文件，默认`%TEMP%\AIProcess-Knowledge\update.txt`。

请求字段与Create相同：`key/name/purpose/domain/kind/body/references`。key必须已存在；现有`status`和`mergedInto`保留，状态修改请使用SetStatus。`references`是完整目标集合，省略的既有细则会被删除，AI应在调用前向用户说明这一影响。

只校验JSON、必填字段、目标存在及写后文件完整性。成功后写`maintenance.jsonl`。
