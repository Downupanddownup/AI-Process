#Requires AutoHotkey v2.0

class KnowledgeCopyLog {
    static OverridePath := ""

    static LogPath {
        get {
            if this.OverridePath != "" {
                return this.OverridePath
            }
            dir := RegExReplace(A_LineFile, "\\[^\\]+$", "")
            dir := RegExReplace(dir, "\\[^\\]+$", "")
            return dir "\logs\copies.jsonl"
        }
    }

    static Record(itemKey, action) {
        if Trim(itemKey) = "" {
            throw Error("复制日志缺知识 key")
        }
        if (action != "copy_body" && action != "copy_reference") {
            throw Error("未知复制动作：" action)
        }
        event := Map(
            "time", FormatTime(, "yyyy-MM-ddTHH:mm:ss"),
            "itemKey", itemKey,
            "action", action
        )
        previousMode := JSON.EscapeUnicode
        JSON.EscapeUnicode := false
        line := JSON.Dump(event)
        JSON.EscapeUnicode := previousMode

        logDir := RegExReplace(this.LogPath, "\\[^\\]+$", "")
        if !DirExist(logDir) {
            DirCreate(logDir)
        }
        file := FileOpen(this.LogPath, "a", "UTF-8-RAW")
        if !file {
            throw Error("复制日志无法写入：" this.LogPath)
        }
        file.Write(line "`n")
        file.Close()
    }

    static ReadEvents() {
        events := []
        if !FileExist(this.LogPath) {
            return events
        }
        content := FileRead(this.LogPath, "UTF-8")
        lineNumber := 0
        Loop Parse, content, "`n", "`r" {
            lineNumber++
            line := Trim(A_LoopField)
            if line = "" {
                continue
            }
            try {
                event := JSON.Load(line)
            } catch {
                throw Error("复制日志第 " lineNumber " 行不是有效 JSON")
            }
            if (!event.Has("time") || !event.Has("itemKey") || !event.Has("action")) {
                throw Error("复制日志第 " lineNumber " 行缺必要字段")
            }
            if (event["action"] != "copy_body" && event["action"] != "copy_reference") {
                throw Error("复制日志第 " lineNumber " 行动作无效")
            }
            events.Push(event)
        }
        return events
    }
}
