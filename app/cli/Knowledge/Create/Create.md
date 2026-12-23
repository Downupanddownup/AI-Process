# 新增知识（Create）

按完整请求新增一条知识。调用即写入，AI必须先在对话中向用户展示内容并取得执行指令。

## 调用

```powershell
Start-Process -FilePath "app\cli\Knowledge\Create\Create.bat" -ArgumentList '--request','C:\Temp\create.json' -WindowStyle Hidden -Wait
```

`--out 路径`可指定结果文件，默认`%TEMP%\AIProcess-Knowledge\create.txt`。

## 请求JSON

```json
{
  "key": "example_key",
  "name": "知识名称",
  "purpose": "用途",
  "domain": "通用",
  "kind": "概念澄清",
  "body": "正文 {{ref:guide}}",
  "references": [
    {"id": "guide", "name": "细则名称", "purpose": "细则用途", "body": "细则正文"}
  ]
}
```

仅首次创建可提交初始 references 数组，省略表示没有细则。新条目与初始细则一起校验后发布。key 和 id 仅用英文字母、数字、下划线或连字符，避免 Windows 设备名。重复 key 或 id、空正文、缺失引用都会拒绝。维护说明随后通过 Update 指定 scene 为 maintenance 单独写入。
