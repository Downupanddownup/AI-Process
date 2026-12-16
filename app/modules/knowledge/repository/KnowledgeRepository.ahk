#Requires AutoHotkey v2.0

class KnowledgeRepository {
    static RefPattern := "\{\{ref:([A-Za-z0-9_\-]+)\}\}"

    static DataRoot {
        get {
            dir := RegExReplace(A_LineFile, "\\[^\\]+$", "")
            dir := RegExReplace(dir, "\\[^\\]+$", "")
            return dir "\data"
        }
    }

    static ListItems() {
        items := []
        for dir in this._ListDirs() {
            if FileExist(dir "\meta.json") {
                items.Push(KnowledgeItem.FromDir(dir))
            }
        }
        return items
    }

    static ListAllDirs() {
        return this._ListDirs()
    }

    static BodyPath(key) {
        return this.DataRoot "\" key "\body.txt"
    }

    static ReferencesPath(key) {
        return this.DataRoot "\" key "\references"
    }

    static ReadBody(key) {
        path := this.BodyPath(key)
        try {
            return FileExist(path) ? FileRead(path, "UTF-8") : ""
        } catch as e {
            throw Error("读取知识正文失败：" key " / " e.Message)
        }
    }

    static ListReferences(key) {
        references := []
        refRoot := this.ReferencesPath(key)
        if !DirExist(refRoot) {
            return references
        }
        Loop Files, refRoot "\*", "D" {
            references.Push(KnowledgeReference.FromDir(A_LoopFileFullPath))
        }
        return references
    }

    static FindReference(key, id) {
        for reference in this.ListReferences(key) {
            if (reference.Id = id) {
                return reference
            }
        }
        return ""
    }

    static RenderBody(key) {
        body := this.ReadBody(key)
        if (body = "") {
            return ""
        }
        references := this.ListReferences(key)
        out := ""
        pos := 1
        while RegExMatch(body, this.RefPattern, &match, pos) {
            out .= SubStr(body, pos, match.Pos - pos)
            out .= this.ResolveReference(references, key, match[1]).Path
            pos := match.Pos + match.Len
        }
        out .= SubStr(body, pos)
        return out
    }

    static ResolveReference(references, key, id) {
        for reference in references {
            if (reference.Id = id) {
                if !reference.HasBody {
                    throw Error("细则缺 body.md：" key "/" id)
                }
                return reference
            }
        }
        throw Error("引用不存在：" key "/" id)
    }

    static _ListDirs() {
        dirs := []
        root := this.DataRoot
        if !DirExist(root) {
            return dirs
        }
        Loop Files, root "\*", "D" {
            dirs.Push(A_LoopFileFullPath)
        }
        return dirs
    }
}
