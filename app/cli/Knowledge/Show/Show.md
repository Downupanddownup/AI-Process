# 读取知识正文（Show）

给 AI 用的只读入口：根据确定的key读取元数据、完整渲染正文和真实细则路径。检索摘要后，用本命令理解完整知识。

## 调用

```powershell
Start-Process -FilePath "app\cli\Knowledge\Show\Show.bat" -ArgumentList 'prompt_review' -WindowStyle Hidden -Wait
```

默认产物：`%TEMP%\AIProcess-Knowledge\Show.md`。只读产物文件判断结果。

## 参数

- 第一个位置参数：知识key，必填且只能有一个。
- `--scene usage|maintenance`：读取使用正文（默认）还是维护说明。`maintenance` 场景返回维护正文路径与使用正文路径；条目无维护内容时返回明确错误。
- `--out 路径`：指定产物文件。
- `--help`／`-h`：输出简要用法。

正文中的`{{ref:id}}`已解析为真实路径。未知key、停用知识和隐藏样例会返回明确错误，不会改选其他条目。该命令不修改知识资产，也不写AI取用日志。
