#Requires AutoHotkey v2.0

class KnowledgeMaintenanceLog {
    static LogPath {
        get {
            dir := RegExReplace(A_LineFile, "\\[^\\]+$", "")
            dir := RegExReplace(dir, "\\[^\\]+$", "")
            return dir "\logs\maintenance.jsonl"
        }
    }

    static Record(operation, keys, result, errorMessage := "", detail := "") {
        event := Map(
            "time", FormatTime(, "yyyy-MM-ddTHH:mm:ss"),
            "operation", operation,
            "keys", keys,
            "result", result,
            "error", errorMessage
        )
        if detail != ""
            event["detail"] := detail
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
            throw Error("维护日志无法写入：" this.LogPath)
        }
        file.Write(line "`n")
        file.Close()
    }

    static ReadEvents(key := "", operation := "") {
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
                throw Error("维护日志第 " lineNumber " 行不是有效 JSON")
            }
            if (!event.Has("time") || !event.Has("operation") || !event.Has("keys") || !event.Has("result")) {
                throw Error("维护日志第 " lineNumber " 行缺必要字段")
            }
            if (operation != "" && event["operation"] != operation) {
                continue
            }
            if key != "" {
                matched := false
                for eventKey in event["keys"] {
                    if eventKey = key {
                        matched := true
                        break
                    }
                }
                if !matched {
                    continue
                }
            }
            events.Push(event)
        }
        return events
    }
}
