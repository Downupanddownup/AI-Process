# 知识库维护历史（History）

只读查询`maintenance.jsonl`，了解知识新增、修改、合并、状态和删除结果。

```powershell
Start-Process -FilePath "app\cli\Knowledge\History\History.bat" -ArgumentList '--key','example_key' -WindowStyle Hidden -Wait
```

默认产物：`%TEMP%\AIProcess-Knowledge\History.md`。

## 参数

- `--key 知识key`：只显示涉及该key的事件。
- `--operation 操作`：按`create/update/update_meta/remove_maintenance/create_reference/update_reference/delete_reference/set_status/delete/merge`筛选。
- `--out 路径`：指定产物文件。

输出按时间倒序展示操作、keys、结果和失败原因。History不写知识资产或任何日志。

merge 仅供查询历史记录。新事件按操作可附场景或细则 ID，旧事件该列留空。unchanged 表示无文件变化。
