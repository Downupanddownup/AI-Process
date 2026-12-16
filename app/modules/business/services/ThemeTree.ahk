#Requires AutoHotkey v2.0

; 主题树：枚举仓库下的主题节点、判定级别、算相对路径。02（枚举）与 03（定位）共用。
; 规则来源：约定.md 第一章——主题是对话域（含 需求.txt，或位于 实施步骤 之下）。

class ThemeTree {

    ; 顶级主题：仓库根（含 归档）下、含 需求.txt 的一级目录。
    ; 返回 [{name, path, level, archived}]，未挂 children。
    static ScanRepo(repoPath, &counts := unset) {
        nodes := []
        counts := [0, 0]
        for archived in [false, true] {
            base := archived ? repoPath "\" DomainConventions.ArchiveDir : repoPath
            for name in this.SortNames(this.RepositoryDirectories(base, archived)) {
                if (!archived && DomainConventions.IsReservedRepoDirectory(base, name))
                    continue
                counts[archived + 1]++
                path := base "\" name
                if this.HasRequirement(path)
                    nodes.Push(Map("name", name, "path", path, "level", "顶级", "archived", archived))
            }
        }
        return nodes
    }

    static HasRequirement(path) {
        attrs := DllCall("GetFileAttributesW", "Str", DomainConventions.RequirementPath(path), "UInt")
        if (attrs != 0xFFFFFFFF)
            return !(attrs & 16)
        code := A_LastError
        if (code = 3 && !DirExist(path))
            throw Error("主题目录在扫描中移动 " path)
        if (code != 2 && code != 3)
            throw Error("需求文件不可访问 " path)
        return false
    }

    static RepositoryOfTopLevel(path) {
        SplitPath(path, &name, &parent)
        SplitPath(parent, &container, &above)
        archived := container = DomainConventions.ArchiveDir
        root := archived ? above : parent
        if (!DomainConventions.IsRepoRootDir(root) || (!archived && DomainConventions.IsReservedRepoDirectory(root, name)))
            return ""
        return this.HasRequirement(path) ? root : ""
    }

    ; Loop Files 无法区分访问失败和空目录。只有归档容器允许缺失。
    static RepositoryDirectories(base, optional) {
        data := Buffer(592)
        h := DllCall("FindFirstFileW", "Str", base "\*", "Ptr", data, "Ptr")
        if (h = -1) {
            code := A_LastError
            if (code = 2 || (optional && code = 3 && !FileExist(base)))
                return []
            throw Error("无法枚举 " base " (" code ")")
        }
        names := []
        try {
            loop {
                name := StrGet(data.Ptr + 44, "UTF-16")
                if ((NumGet(data, "UInt") & 16) && name != "." && name != "..")
                    names.Push(name)
                if !DllCall("FindNextFileW", "Ptr", h, "Ptr", data) {
                    if (A_LastError != 18)
                        throw Error("目录扫描中断 " base)
                    break
                }
            }
        } finally DllCall("FindClose", "Ptr", h)
        return names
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
