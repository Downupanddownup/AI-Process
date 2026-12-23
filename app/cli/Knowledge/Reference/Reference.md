# 生成知识引用（Reference）

给 AI 用的只读入口：生成与F5“复制引用”完全一致的调用文案，适用于能够读取本地文件的AI。

## 调用

```powershell
Start-Process -FilePath "app\cli\Knowledge\Reference\Reference.bat" -ArgumentList 'prompt_review' -WindowStyle Hidden -Wait
```

默认产物：`%TEMP%\AIProcess-Knowledge\Reference.txt`。产物正文就是可转交的引用文本，没有额外标题。

## 参数

- 第一个位置参数：知识key，必填且只能有一个。
- `--scene usage|maintenance`：生成指向使用正文（默认）还是维护说明的引用。维护场景的引用名称标注「（维护）」，正文路径指向 `maintenance.txt`，文末附使用正文路径；条目无维护内容时返回明确错误。
- `--out 路径`：指定产物文件。
- `--help`／`-h`：输出简要用法。

引用包含知识名称、用途、正文绝对路径和细则定位规则。未知key、停用知识和隐藏样例会返回明确错误。本命令只生成文本，不写剪贴板，不修改知识资产，也不写AI取用日志。
