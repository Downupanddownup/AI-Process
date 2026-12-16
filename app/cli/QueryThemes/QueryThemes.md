# 主题属性卡（QueryThemes）

给 AI 用的只读入口：一个仓库（或全部仓库）里有哪些主题、各自多大、走到哪一步。第二层——第一层是 `QueryRepos`。

## 调用

```powershell
Start-Process -FilePath "app\cli\QueryThemes\QueryThemes.bat" `
  -ArgumentList '--repo','D:\PersonWorkSpace\AI-Process\需求' -WindowStyle Hidden -Wait
```

- 产物：`%TEMP%\AIProcess-Themes\themes.json`（数据）与 `themes.md`（视图）；`--out` 可改目录。
- **只认产物文件**，终端那行只是路径回执。没有控制台时加 `-WindowStyle Hidden`。

## 参数

| 参数 | 说明 |
|---|---|
| `--repo <路径>` | 一个仓库；与 `--all` 二选一 |
| `--all` | 全部登记仓库 |
| `--archived none\|only\|all` | 默认 `all` |
| `--keyword <词>` | 只匹配名称（主题名 + 子孙名），不读正文 |
| `--out <目录>` | 产物目录，默认 `%TEMP%\AIProcess-Themes` |
| `--help` / `-h` | 用法 |

## 两产物怎么用

| 文件 | 用途 |
|---|---|
| `themes.json` | 数据真相：字段沿用 `stats.json` 原名，数字是数字，层级是嵌套。二次统计读它。 |
| `themes.md` | 阅读视图：一行一主题、值旁带标签；缺项省略，不错位。 |

**二次统计别读 md**：AI 对文本心算会错，写解析脚本也贵。用 JSON，例如：

```powershell
$t = (Get-Content themes.json -Raw | ConvertFrom-Json).themes
$t | Sort-Object { $_.aggregate.humanSec } -Descending |
  Select-Object -First 5 -Property name, @{n='人时';e={$_.aggregate.humanSec}}
```

## 输出怎么读

- 每个顶级主题一行：`名称 [级别=顶级 归档=否 状态=有已实施] 路径 … 自 … · 合 …`。
- `状态` 只根据 `需求`、`实施文档`、`已实施` 等材料是否存在生成，是记录标记，不是完成状态；不能据此排除候选或推断业务是否实施。定位优先使用主题名称、层级、路径、归档、活动时间、执行轮次及自身／含子主题统计。
- 子孙只给名称：`步骤 01-xxx`、`微调 3（01/02/03）`；要看子孙属性，读它的 `统计.md`。
- `自` = 自身口径，`合` = 含子主题；**没有 `合` 的是叶子，`自` 即总数**。
- 每行路径后展示排序用的最近活动及 `activitySource`。aggregate 含子主题，self 仅自身，missing 缺统计，invalid 无有效时间或格式异常，unreadable 读取失败。时间并列按路径排列，未知排后。JSON 保留原有 self.time 和 aggregate.time 层级。
- 统计缺失的主题：标明时间未知，不写 `self`/`aggregate`。
- `--keyword` 命中子孙时，在该主题行下追加 `* 命中 <相对路径>`（最多 3 行）。

## 退出码

`0` 成功（含 `--help`）／`1` 参数或运行错误。错误也写进 `themes.md`。
