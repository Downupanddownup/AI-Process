#Requires AutoHotkey v2.0

; 主程序只发起请求。发布结果由独立进程记录。
class RepositoryIndexRefresh {
    static AfterCreation(dir) {
        try {
            if (ThemeTree.RepositoryOfTopLevel(dir) != "")
                this.Request("--top-level-theme", dir)
        } catch as e {
            LogError("新主题归属检查失败 " dir " " e.Message)
        }
    }

    static Request(mode, path) {
        global AppRoot
        script := AppRoot "\cli\RefreshRepositoryThemeIndex\RefreshRepositoryThemeIndex.ahk"
        try Run('"' A_AhkPath '" /ErrorStdOut "' script '" ' mode ' "' path '"', , "Hide")
        catch as e {
            LogError("仓库主题索引启动失败 " path " " e.Message)
        }
    }
}
