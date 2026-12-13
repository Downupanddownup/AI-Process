# 启用或停用知识（SetStatus）

修改一条已有知识的启用状态。调用即执行，AI须先取得用户指令。

```powershell
Start-Process -FilePath "app\cli\Knowledge\SetStatus\SetStatus.bat" -ArgumentList '--request','C:\Temp\status.json' -WindowStyle Hidden -Wait
```

`--out 路径`可指定结果文件，默认`%TEMP%\AIProcess-Knowledge\set_status.txt`。

请求JSON：

```json
{"key": "example_key", "status": "disabled"}
```

`status`只接受`enabled`或`disabled`。目标必须存在且不能是隐藏样例。停用后默认检索和F5不显示，Show和Reference拒绝；Search和Stats可显式查询。正文和历史复制日志不变。
