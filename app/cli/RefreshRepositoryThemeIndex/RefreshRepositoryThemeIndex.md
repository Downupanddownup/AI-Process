# 单仓主题索引重建

此入口会写入指定仓库。日常检索使用 QueryRepos 或 QueryThemes。

在项目根运行，按实际安装路径指定 AutoHotkey v2 和仓库根。

```powershell
$job = Start-Process -FilePath "$env:ProgramFiles\AutoHotkey\v2\AutoHotkey.exe" -ArgumentList '/ErrorStdOut','"app\cli\RefreshRepositoryThemeIndex\RefreshRepositoryThemeIndex.ahk"','--repo','"D:\项目\需求"' -WindowStyle Hidden -Wait -PassThru
$job.ExitCode
```

`--top-level-theme` 可替代 `--repo`，只接受实际顶级主题路径。成功或无变化返回 0，失败返回 1。检查 app/logs 当日日志，PowerShell 启动失败见 RepositoryIndexRefresh.log。

只写 `.aiprocess-repo` 中的标识文件、主题索引.json 和仓库概览.md。相对路径基于仓库根。JSON 中 archived 为 0/1，时间缺失为 null。核对同步情况时，查看《仓库概览.md》源文件末尾注释中的 `contentId`，与《主题索引.json》同名字段比较。两者是索引数据的 SHA-256 校验值。不同表示两份快照未同步，解除占用后重新运行。相同只表示版本标记一致，不能证明数据仍是最新的。同名目录无归属标识时拒绝发布，请保留并核实用户数据。手动移动后可重建，查询始终现场计算。
