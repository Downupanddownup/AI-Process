#Requires AutoHotkey v2.0

; 纯读取。持久快照和现场查询必须使用相同的成员及排序规则。
class RepositoryThemeIndex {
    static Build(root, &counts := unset) {
        themes := []
        for node in ThemeTree.ScanRepo(root, &counts) {
            activity := TopLevelThemeActivity.Resolve(node["path"])
            themes.Push(Map("name", node["name"], "relPath", ThemeTree.RelPath(root, node["path"]),
                "archived", node["archived"], "lastActiveAt", activity.time = "" ? JSON.Null : activity.time,
                "activitySource", activity.source))
        }
        return Map("schemaVersion", 1, "themes", themes, "summary", this.Summarize(themes))
    }

    static Summarize(themes, scope := "all") {
        total := 0, archived := 0, known := 0, selfOnly := 0
        latest := "", paths := []
        for item in themes {
            if (scope = "none" && item["archived"] || scope = "only" && !item["archived"])
                continue
            total++
            archived += item["archived"]
            if (item["activitySource"] != "aggregate" && item["activitySource"] != "self")
                continue
            known++
            selfOnly += item["activitySource"] = "self"
            stamp := item["lastActiveAt"]
            if (StrCompare(stamp, latest) > 0)
                latest := stamp, paths := []
            if (stamp == latest)
                paths.Push(item["relPath"])
        }
        return Map("totalCount", total, "archivedCount", archived, "unarchivedCount", total - archived,
            "knownActivityCount", known, "selfOnlyCount", selfOnly, "latestTopLevelThemes", ThemeTree.SortNames(paths),
            "lastActiveAt", latest = "" ? JSON.Null : latest)
    }

    ; 并列主题可能采用不同的时间来源，按相对路径区分同名主题。
    static SelfOnlyPaths(themes) {
        paths := Map()
        for theme in themes
            if (theme["activitySource"] = "self")
                paths[theme["relPath"]] := true
        return paths
    }

    static ActivityLabel(summary) {
        if !summary["totalCount"]
            return "无主题"
        if !summary["knownActivityCount"]
            return "时间未知"
        return summary["lastActiveAt"]
    }
}
