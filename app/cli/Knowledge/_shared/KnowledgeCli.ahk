#Requires AutoHotkey v2.0

class KnowledgeCli {
    static OutPath(raw, fallbackName) {
        if Trim(raw) = "" {
            return A_Temp "\AIProcess-Knowledge\" fallbackName
        }
        if RegExMatch(raw, "^[A-Za-z]:[\\/]") || SubStr(raw, 1, 2) = "\\" {
            return raw
        }
        return A_Temp "\AIProcess-Knowledge\" raw
    }

    static RequireValue(args, index, option) {
        if index > args.Length {
            throw Error(option " 后面缺少值")
        }
        return args[index]
    }

    static Header(title) {
        return "# " title "`n`n时间：" FormatTime(, "yyyy-MM-dd HH:mm:ss") "`n`n"
    }

    static Escape(value) {
        text := String(value)
        text := StrReplace(text, "|", "\|")
        return StrReplace(text, "`n", "<br>")
    }

    static Join(values, separator := "、") {
        text := ""
        for value in values {
            text .= (text = "" ? "" : separator) value
        }
        return text != "" ? text : "—"
    }

    static SummaryTable(items, includeStats := true) {
        header := "| key | 名称 | 主归属 | 性质 | 状态 | 维护 | 用途 |"
        separator := "|---|---|---|---|---|---|---|"
        if includeStats {
            header := "| key | 名称 | 主归属 | 性质 | 状态 | 维护 | 近30天 | 累计 | 最近复制 | 用途 |"
            separator := "|---|---|---|---|---|---|---|---|---|---|"
        }
        text := header "`n" separator "`n"
        for item in items {
            maintenance := (item.Has("hasMaintenance") && item["hasMaintenance"]) ? "有" : "—"
            if includeStats {
                stats := item["stats"]
                last := stats["lastCopiedAt"] != "" ? stats["lastCopiedAt"] : "—"
                text .= "| " this.Escape(item["key"]) " | " this.Escape(item["name"])
                    . " | " this.Escape(item["domain"]) " | " this.Escape(item["kind"])
                    . " | " this.Escape(item["status"]) " | " maintenance " | " stats["copiesLast30Days"]
                    . " | " stats["totalCopies"] " | " this.Escape(last)
                    . " | " this.Escape(item["purpose"]) " |`n"
            } else {
                text .= "| " this.Escape(item["key"]) " | " this.Escape(item["name"])
                    . " | " this.Escape(item["domain"]) " | " this.Escape(item["kind"])
                    . " | " this.Escape(item["status"]) " | " maintenance " | " this.Escape(item["purpose"]) " |`n"
            }
        }
        return text
    }

    static Finish(path, text, code := 0) {
        this.Write(path, text)
        ExitApp(code)
    }

    static Fail(path, message) {
        this.Write(path, "错误：" message "`n")
        ExitApp(1)
    }

    static Write(path, text) {
        directory := RegExReplace(path, "\\[^\\]+$", "")
        if (directory != "" && directory != path && !DirExist(directory)) {
            DirCreate(directory)
        }
        file := FileOpen(path, "w", "UTF-8-RAW")
        if !file {
            throw Error("产物无法写入：" path)
        }
        file.Write(text)
        file.Close()
    }
}
