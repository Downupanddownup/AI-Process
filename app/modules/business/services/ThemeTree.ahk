#Requires AutoHotkey v2.0

; 主题树：枚举仓库下的主题节点、判定级别、算相对路径。02（枚举）与 03（定位）共用。
; 规则来源：约定.md 第一章——主题是对话域（含 需求.txt，或位于 实施步骤 之下）。

class ThemeTree {

    ; 顶级主题：仓库根（含 归档）下、含 需求.txt 的一级目录。
    ; 返回 [{name, path, level, archived}]，未挂 children。
    static ScanRepo(repoPath) {
        nodes := []

        for archived in [false, true] {
            base := archived ? repoPath "\" DomainConventions.ArchiveDir : repoPath
            if (!DirExist(base)) {
                continue
            }

            for name in ThemeTree.SortNames(ThemeTree.ListDirs(base)) {
                if (!archived && (name = DomainConventions.ArchiveDir || name = DomainConventions.DataDir)) {
                    continue
                }

                path := NormalizePath(base "\" name)
                if (!FileExist(path "\" DomainConventions.RequirementFile)) {
                    continue
                }

                nodes.Push(Map(
                    "name", name,
                    "path", path,
                    "level", "顶级",
                    "archived", archived
                ))
            }
        }

        return nodes
    }

    ; 顶级 + 全部子孙，children 递归填好。
    static ScanAll(repoPath) {
        nodes := ThemeTree.ScanRepo(repoPath)
        for node in nodes {
            node["children"] := ThemeTree.ScanChildren(node["path"])
        }
        return nodes
    }

    ; 单个主题（任意层）为根的节点树；03 从主题路径直接进入时用。
    static ScanNode(themePath) {
        path := NormalizePath(themePath)
        SplitPath(path, &name)
        node := Map(
            "name", name,
            "path", path,
            "level", ThemeTree.LevelOf(path)
        )
        node["children"] := ThemeTree.ScanChildren(path)
        return node
    }

    ; 一个节点的直接子主题：实施步骤\NN-xxx、结果微调\NN，各自递归。
    static ScanChildren(nodePath) {
        children := []

        stepsDir := nodePath "\" DomainConventions.StepsDir
        if (DirExist(stepsDir)) {
            for name in ThemeTree.SortNames(ThemeTree.ListDirs(stepsDir)) {
                if (!RegExMatch(name, "^\d{2}-")) {
                    continue
                }
                child := Map(
                    "name", name,
                    "path", NormalizePath(stepsDir "\" name),
                    "level", "步骤"
                )
                child["children"] := ThemeTree.ScanChildren(child["path"])
                children.Push(child)
            }
        }

        issueDir := nodePath "\" DomainConventions.ResultIssueRoot
        if (DirExist(issueDir)) {
            for name in ThemeTree.SortNames(ThemeTree.ListDirs(issueDir)) {
                if (!RegExMatch(name, DomainConventions.IssueDirPattern)) {
                    continue
                }
                child := Map(
                    "name", name,
                    "path", NormalizePath(issueDir "\" name),
                    "level", "微调"
                )
                child["children"] := ThemeTree.ScanChildren(child["path"])
                children.Push(child)
            }
        }

        return children
    }

    ; 级别：路径里最后一个 实施步骤 / 结果微调 决定；都没有即顶级。
    static LevelOf(path) {
        last := ""
        for part in StrSplit(NormalizePath(path), "\") {
            if (part = DomainConventions.StepsDir || part = DomainConventions.ResultIssueRoot) {
                last := part
            }
        }
        if (last = DomainConventions.ResultIssueRoot) {
            return "微调"
        }
        if (last = DomainConventions.StepsDir) {
            return "步骤"
        }
        return "顶级"
    }

    ; 相对仓库根的路径；不在仓库下时原样返回。
    static RelPath(repoPath, path) {
        prefix := NormalizePath(repoPath) "\"
        normalized := NormalizePath(path)
        if (StrLower(SubStr(normalized, 1, StrLen(prefix))) = StrLower(prefix)) {
            return SubStr(normalized, StrLen(prefix) + 1)
        }
        return normalized
    }

    static ListDirs(dirPath) {
        names := []
        Loop Files, dirPath "\*", "D" {
            names.Push(A_LoopFileName)
        }
        return names
    }

    static SortNames(names) {
        sorted := []
        for name in names {
            index := 1
            while (index <= sorted.Length && StrCompare(sorted[index], name, true) <= 0) {
                index++
            }
            sorted.InsertAt(index, name)
        }
        return sorted
    }
}
