#Requires AutoHotkey v2.0

class KnowledgeCopyLog {
    static OverridePath := ""
    static MaintenanceOverridePath := ""

    static LogPath {
        get {
            if this.OverridePath != "" {
                return this.OverridePath
            }
            return this._DefaultLogPath("copies.jsonl")
        }
    }

    static MaintenanceLogPath {
        get {
            if this.MaintenanceOverridePath != "" {
                return this.MaintenanceOverridePath
            }
            return this._DefaultLogPath("maintenance_copies.jsonl")
        }
    }

    static _DefaultLogPath(fileName) {
        dir := RegExReplace(A_LineFile, "\\[^\\]+$", "")
        dir := RegExReplace(dir, "\\[^\\]+$", "")
        return dir "\logs\" fileName
    }

    static Record(itemKey, action) {
        this._RecordTo(this.LogPath, itemKey, action)
    }

    static RecordMaintenance(itemKey, action) {
        this._RecordTo(this.MaintenanceLogPath, itemKey, action)
    }

    static _RecordTo(logPath, itemKey, action) {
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

        logDir := RegExReplace(logPath, "\\[^\\]+$", "")
        if !DirExist(logDir) {
            DirCreate(logDir)
        }
        file := FileOpen(logPath, "a", "UTF-8-RAW")
        if !file {
            throw Error("复制日志无法写入：" logPath)
        }
        file.Write(line "`n")
        file.Close()
    }

    static ReadEvents() {
        return this._ReadFrom(this.LogPath)
    }

    static ReadMaintenanceEvents() {
        return this._ReadFrom(this.MaintenanceLogPath)
    }

    static _ReadFrom(logPath) {
        events := []
        if !FileExist(logPath) {
            return events
        }
        content := FileRead(logPath, "UTF-8")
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
                throw Error("复制日志第 " lineNumber " 行不是有效 JSON：" logPath)
            }
            if (!event.Has("time") || !event.Has("itemKey") || !event.Has("action")) {
                throw Error("复制日志第 " lineNumber " 行缺必要字段：" logPath)
            }
            if (event["action"] != "copy_body" && event["action"] != "copy_reference") {
                throw Error("复制日志第 " lineNumber " 行动作无效：" logPath)
            }
            events.Push(event)
        }
        return events
    }
}
