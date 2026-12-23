#Requires AutoHotkey v2.0

class KnowledgeBodyPreview {
    static RetentionHours := 24
    static FilePrefix := "preview-"

    static Create(appRoot, key, scene := "usage") {
        body := scene = "maintenance"
            ? KnowledgeBodyCopy.BuildMaintenance(key)
            : KnowledgeBodyCopy.Build(key)
        dir := appRoot "\_tmp\KnowledgePreview"
        DirCreate(dir)
        this._RemoveExpired(dir)

        ; 每次生成独立快照，避免编辑器复用已打开的旧内容。
        path := dir "\" this.FilePrefix key "-" NewGuid() ".md"
        try {
            FileAppend(body, path, "UTF-8-RAW")
            if FileGetSize(path) != StrPut(body, "UTF-8") - 1 {
                throw Error("预览文件写入不完整")
            }
        } catch as e {
            try FileDelete(path)
            throw e
        }
        return path
    }

    static _RemoveExpired(dir) {
        cutoff := DateAdd(A_Now, -this.RetentionHours, "Hours")
        ; 只处理本功能的条目标识 + GUID 文件，不递归。被占用的文件留待下次尝试。
        pattern := "^" this.FilePrefix "[A-Za-z0-9_-]+-[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\.md$"
        Loop Files dir "\" this.FilePrefix "*.md", "F" {
            if RegExMatch(A_LoopFileName, pattern) && A_LoopFileTimeModified < cutoff {
                try FileDelete(A_LoopFileFullPath)
            }
        }
    }
}
