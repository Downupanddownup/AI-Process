# 知识库分类清单（Classifications）

给 AI 用的只读入口：查看现有主归属、主性质、各分类下的知识摘要。新增知识前用它判断沿用现有分类还是确有理由新增分类。

## 调用

```powershell
Start-Process -FilePath "app\cli\Knowledge\Classifications\Classifications.bat" -WindowStyle Hidden -Wait
```

产物：`%TEMP%\AIProcess-Knowledge\Classifications.md`。使用`--out 路径`可改产物位置。只读产物文件判断结果。

## 参数

- 无必填参数。
- `--out 路径`：指定产物文件；相对路径放在`%TEMP%\AIProcess-Knowledge\`下。
- `--help`／`-h`：输出简要用法。

## 输出与边界

输出主归属、主性质、分类数、知识数，以及每个“归属／性质”组合下的key、名称、状态、用途。

默认只包含启用且非隐藏的真实知识，`sample`不返回。该命令不修改知识资产，也不写AI取用日志。参数错误或运行异常以`错误：`开头写入产物。
