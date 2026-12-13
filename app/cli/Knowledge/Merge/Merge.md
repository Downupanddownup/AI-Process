# 合并知识（Merge）

按已审阅的完整目标草稿合并两条知识。AI必须先向用户展示草稿，用户明确批准后才能调用。

## 调用

```powershell
Start-Process -FilePath "app\cli\Knowledge\Merge\Merge.bat" -ArgumentList '--request','C:\Temp\merge.json' -WindowStyle Hidden -Wait
```

`--out 路径`可指定结果文件，默认`%TEMP%\AIProcess-Knowledge\merge.txt`。

## 请求JSON

```json
{
  "sourceKey": "source_key",
  "targetKey": "target_key",
  "target": {
    "name": "合并后的名称",
    "purpose": "合并后的用途",
    "domain": "通用",
    "kind": "概念澄清",
    "body": "用户已审阅的完整目标正文",
    "references": []
  }
}
```

目标必须启用，来源与目标不能相同，隐藏样例不能参与。执行后目标按草稿更新，来源变为`disabled`并记录`mergedInto`，来源正文指向目标正文路径。历史复制日志不变。成功后写`maintenance.jsonl`。
