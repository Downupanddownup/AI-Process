# 仓库清单（QueryRepos）

给 AI 用的只读入口：列出登记过的仓库，让 AI 知道有哪些仓库、各自多大、什么时候建的。这是"了解 AI Process 主题"这条链的第一层。

## 调用

```powershell
Start-Process -FilePath "app\cli\QueryRepos\QueryRepos.bat" -WindowStyle Hidden -Wait
```

- 产物：`%TEMP%\AIProcess-Repos\latest.md`（可用 `--out` 改）。**只认产物文件**，终端那行只是路径回执。
- 没有控制台时务必加 `-WindowStyle Hidden`，否则每查一次闪一个 cmd 窗。

## 参数

| 参数 | 说明 |
|---|---|
| 无 | 列出全部仓库 |
| `--with-activity` | 增加"最近活动"列，并按它降序（空值排尾） |
| `--out 路径` | 产物路径；缺省 `%TEMP%\AIProcess-Repos\latest.md` |
| `--help` / `-h` | 打印用法 |

## 输出怎么读

| 列 | 含义 |
|---|---|
| 名称 | 目录名（与界面一致）；不是 `need` |
| 路径 | 仓库根，末级是 `need` 或 `需求`；不存在时名称后标"（路径不存在）" |
| 创建时间 | 目录的创建时间，精确到分钟；目录被复制过会重置，只当量级 |
| 未归档目录 | 仓库根下的一级目录数，排除 `归档`、`.aiprocess` |
| 已归档目录 | `归档\` 下的一级目录数 |
| 最近活动 | 各一级主题 `stats.json` 的 `aggregate.lastActiveAt` 最大值；需 `--with-activity` |

三条会读错的：

1. **目录数不是主题数**：一级目录不一定能作为主题加载（可能是资料目录、空目录、缺 `需求.txt`）。要判主题，看主题属性卡的状态列。
2. **创建时间会被目录复制重置**，不是"项目开始时间"。
3. **最近活动依赖统计**：没有 `stats.json` 的仓库显示 `—`，不代表没活动。

## 退出码

`0` 成功（含 `--help`）／`1` 参数或运行错误。错误内容同样写进产物文件，所以读文件就够。
