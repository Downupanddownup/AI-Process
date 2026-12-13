# 知识库人工复制统计（Stats）

给 AI 用的只读入口：按分类和状态查看记录期内的人工复制情况，辅助回顾高频与低频知识。

## 调用

```powershell
Start-Process -FilePath "app\cli\Knowledge\Stats\Stats.bat" -WindowStyle Hidden -Wait
```

默认产物：`%TEMP%\AIProcess-Knowledge\Stats.md`。只读产物文件判断结果。

## 参数

| 参数 | 说明 |
|---|---|
| `--domain 归属` | 精确匹配主归属，缺省为全部 |
| `--kind 性质` | 精确匹配主性质，缺省为全部 |
| `--status 状态` | `enabled`（默认）／`disabled`／`all` |
| `--out 路径` | 指定产物文件 |
| `--help`／`-h` | 输出简要用法 |

输出近30个自然日、近一年、累计和最近复制。统计只包含人在F5中成功复制正文或引用；AI检索、阅读和统计查询不写取用日志。日志启用前的历史保持未知，频次是清理线索，不是价值或删除结论。

`sample`不返回。参数错误或运行异常以`错误：`开头写入产物。
