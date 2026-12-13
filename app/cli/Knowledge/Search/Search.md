# 知识库组合检索（Search）

给 AI 用的只读入口：按主归属、主性质、状态和关键词查找知识摘要及人工复制统计。不知道具体key时先用它定位。

## 调用

```powershell
Start-Process -FilePath "app\cli\Knowledge\Search\Search.bat" -ArgumentList '--domain','\"AI Process\"','--kind','技能','--keyword','成本' -WindowStyle Hidden -Wait
```

默认产物：`%TEMP%\AIProcess-Knowledge\Search.md`。只读产物文件判断结果。

## 参数

| 参数 | 说明 |
|---|---|
| `--domain 归属` | 精确匹配主归属，缺省为全部 |
| `--kind 性质` | 精确匹配主性质，缺省为全部 |
| `--status 状态` | `enabled`（默认）／`disabled`／`all` |
| `--keyword 文本` | 忽略大小写匹配名称和用途，不匹配全文 |
| `--out 路径` | 指定产物文件 |
| `--help`／`-h` | 输出简要用法 |

`sample`始终不进入普通查询。空结果也是成功产物，匹配数为0。该命令不修改知识资产，也不写AI取用日志。参数错误、无效状态或运行异常以`错误：`开头写入产物。
