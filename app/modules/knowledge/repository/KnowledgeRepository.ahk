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
        return this.DataRoot "\" key "\" this.SceneFile("usage")
    }

    static MaintenancePath(key) {
        return this.DataRoot "\" key "\" this.SceneFile("maintenance")
    }

    static HasMaintenance(key) {
        return FileExist(this.MaintenancePath(key)) ? true : false
    }

    static ReferencesPath(key) {
        return this.DataRoot "\" key "\references"
    }

    static ReadBody(key) {
        return this._ReadText(this.BodyPath(key), "知识正文", key)
    }

    static ReadMaintenance(key) {
        return this._ReadText(this.MaintenancePath(key), "维护内容", key)
    }

    static _ReadText(path, label, key) {
        try {
            return FileExist(path) ? FileRead(path, "UTF-8") : ""
        } catch as e {
            throw Error("读取" label "失败：" key " / " e.Message)
        }
    }

    static ListReferences(key) {
        return this.ReferencesIn(this.ReferencesPath(key))
    }

    static ReferencesIn(refRoot) {
        references := []
        if !DirExist(refRoot) {
            return references
        }
        Loop Files, refRoot "\*", "D" {
            references.Push(KnowledgeReference.FromDir(A_LoopFileFullPath))
        }
        return references
    }

    static SceneFile(scene) {
        switch scene, false {
            case "usage": return "body.txt"
            case "maintenance": return "maintenance.txt"
            default: throw Error("scene 只接受 usage/maintenance：" scene)
        }
    }

    ; 只扫描本条目两份原文，不从渲染后的路径推测引用。
    static ReferenceUsage(dir) {
        rows := Map()
        rows.CaseSense := "Off"
        for ref in this.ReferencesIn(dir "\references")
            rows[ref.Id] := {present: ref.HasBody, usage: [], maintenance: []}
        for scene in ["usage", "maintenance"] {
            path := dir "\" this.SceneFile(scene)
            if scene = "maintenance" && !FileExist(path)
                continue
            text := FileRead(path, "UTF-8")
            if Trim(text, " `t`r`n") = ""
                throw Error("正文为空：" path)
            Loop Parse, text, "`n", "`r" {
                lineNumber := A_Index
                pos := 1
                while RegExMatch(A_LoopField, this.RefPattern, &match, pos) {
                    id := match[1]
                    if !rows.Has(id)
                        rows[id] := {present: false, usage: [], maintenance: []}
                    rows[id].%scene%.Push(lineNumber)
                    pos := match.Pos + match.Len
                }
            }
        }
        return rows
    }

    static UsageLocations(row) {
        result := ""
        for scene in ["usage", "maintenance"] {
            for line in row.%scene%
                result .= (result = "" ? "" : "、") this.SceneFile(scene) ":" line
        }
        return result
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
        return this.RenderText(key, this.ReadBody(key))
    }

    static RenderMaintenance(key) {
        return this.RenderText(key, this.ReadMaintenance(key))
    }

    ; 可选返回当前正文实际用到的细则，顺序与首次出现的位置一致。
    static RenderText(key, text, usedReferences := unset) {
        if IsSet(usedReferences) {
            seen := Map()
        }
        if (text = "") {
            return ""
        }
        references := this.ListReferences(key)
        out := ""
        pos := 1
        while RegExMatch(text, this.RefPattern, &match, pos) {
            out .= SubStr(text, pos, match.Pos - pos)
            ref := this.ResolveReference(references, key, match[1])
            out .= ref.Path
            if IsSet(usedReferences) && !seen.Has(ref.Id) {
                seen[ref.Id] := true
                usedReferences.Push(ref)
            }
            pos := match.Pos + match.Len
        }
        out .= SubStr(text, pos)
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
