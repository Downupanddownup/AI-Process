# 查询细则引用范围（ReferenceUsage）

```powershell
app\cli\Knowledge\ReferenceUsage\ReferenceUsage.bat code_review_report --id maintenance_checks
```

只读。默认输出 `%TEMP%\AIProcess-Knowledge\ReferenceUsage.md`，可指定 --out 路径。省略 --id 列出全部细则。结果按使用、维护两份原始正文分别列出行号，重复出现会重复列出。缺失表示正文或目录涉及该 ID 但缺细则正文，未引用表示在本条目两份原文中没有对应占位符。名称、外部路径、其他条目同名 ID 不在统计范围。无对应细则和引用时指定 ID 会报错。
