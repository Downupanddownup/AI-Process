# 永久删除知识（Delete）

永久删除一条已经停用的知识。AI必须针对本次删除取得用户单独明确授权后调用。

```powershell
Start-Process -FilePath "app\cli\Knowledge\Delete\Delete.bat" -ArgumentList '--request','C:\Temp\delete.json' -WindowStyle Hidden -Wait
```

`--out 路径`可指定结果文件，默认`%TEMP%\AIProcess-Knowledge\delete.txt`。

请求JSON：`{"key":"example_key"}`。

目标必须为`disabled`，不能是隐藏样例。如果其他条目通过`mergedInto`指向该目标，接口会拒绝删除并指出需先处理的来源key。只删除该知识目录，不删除复制或维护历史。成功后写`maintenance.jsonl`。
