#Requires AutoHotkey v2.0

class RepositoryThemeIndexPublisher {
    static Refresh(root) {
        mutex := DllCall("CreateMutexW", "Ptr", 0, "Int", 0, "Str", "Local\AIProcessRepo-" Sha256Utf8(StrLower(root)), "Ptr")
        if !mutex
            throw OSError()
        try {
            wait := DllCall("WaitForSingleObject", "Ptr", mutex, "UInt", 15000)
            if (wait != 0 && wait != 128)
                throw Error("等待仓库锁超时，稍后重试")
            try return this.PublishLocked(root)
            finally DllCall("ReleaseMutex", "Ptr", mutex)
        } finally DllCall("CloseHandle", "Ptr", mutex)
    }

    static PublishLocked(root) {
        dir := root "\" DomainConventions.RepositoryDataDir
        marker := dir "\" DomainConventions.RepositoryIndexMarker
        ; 不递归创建根路径，避免在仓库已移动时重建空的旧仓库。
        if !FileExist(dir) {
            if !DllCall("CreateDirectoryW", "Str", dir, "Ptr", 0)
                throw OSError()
            try FileAppend("AI Process", marker, "UTF-8-RAW")
            catch as e {
                try DirDelete(dir)
                throw e
            }
        }
        if (InStr(FileExist(dir), "L") || !FileExist(marker) || FileRead(marker, "UTF-8") != "AI Process" || ThemeTree.HasRequirement(dir))
            throw Error("仓库元数据目录冲突 " dir)
        JSON.EscapeUnicode := false
        ; 两次独立读取一致才发布，避免移动中或半写入的统计进入快照。
        prior := ""
        loop 4 {
            try data := RepositoryThemeIndex.Build(root)
            catch as e {
                if (A_Index = 4)
                    throw e
                prior := ""
                Sleep(30)
                continue
            }
            raw := JSON.Dump(data, 0)
            if (raw == prior && (A_Index >= 3 || !this.NeedsRetry(data)))
                break
            if (A_Index = 4)
                throw Error("扫描期间仓库持续变化，请重试")
            prior := raw
            Sleep(30)
        }
        data["contentId"] := Sha256Utf8(raw)
        jsonText := JSON.Dump(data, 0)
        view := this.Overview(data)
        changed := this.Replace(dir "\主题索引.json", jsonText)
        try updated := this.Replace(dir "\仓库概览.md", view)
        catch as e {
            throw Error("部分发布，JSON 已就绪，概览需重试 " e.Message)
        }
        return changed || updated ? "已发布" : "无变化"
    }

    static NeedsRetry(data) {
        for item in data["themes"]
            if (item["activitySource"] = "invalid" || item["activitySource"] = "unreadable")
                return true
        return false
    }

    static Replace(path, text) {
        if (FileExist(path) && FileRead(path, "UTF-8") == text)
            return false
        temp := path "." DllCall("GetCurrentProcessId") ".tmp"
        try {
            file := FileOpen(temp, "w", "UTF-8-RAW")
            try file.Write(text)
            finally file.Close()
            if !(FileRead(temp, "UTF-8") == text)
                throw Error("临时文件校验失败 " temp)
            if !DllCall("MoveFileExW", "Str", temp, "Str", path, "UInt", 9)
                throw OSError()
        } finally {
            if FileExist(temp)
                FileDelete(temp)
        }
        return true
    }

    static LinkPath(path) {
        buf := Buffer(StrPut(path, "UTF-8"))
        StrPut(path, buf, "UTF-8")
        result := "../"
        loop buf.Size - 1 {
            byte := NumGet(buf, A_Index-1, "UChar")
            c := Chr(byte)
            result .= c = "\" ? "/" : RegExMatch(c, "^[a-zA-Z0-9_.~-]$") ? c : Format("%{:02X}", byte)
        }
        return result "/"
    }

    static Overview(data) {
        s := data["summary"]
        total := s["totalCount"], known := s["knownActivityCount"], selfOnly := s["selfOnlyCount"]
        text := "# 仓库概览`n`n"
        text .= "共 **" total " 个顶级主题**，其中 " s["unarchivedCount"] " 个未归档，" s["archivedCount"] " 个已归档。`n`n"
        if !total {
            text .= "仓库根目录和归档目录下都没有找到含《需求.txt》的一级目录，暂无可比较的主题。`n"
        } else {
            selfOnlyPaths := RepositoryThemeIndex.SelfOnlyPaths(data["themes"])
            text .= "## 最近一次有记录的主题活动`n`n"
            if !known
                text .= "所有主题都缺少可用的活动时间，暂时无法判断哪个主题最近有活动。`n"
            else {
                text .= "**" s["lastActiveAt"] "**"
                if (s["latestTopLevelThemes"].Length > 1)
                    text .= " · 以下主题的活动时间并列最晚"
                text .= "`n"
            }
            if known {
                text .= "`n该时间来自主题活动日志。核对含子主题的汇总时间，请看对应主题《统计.md》总览中“总跨度”的结束时间。文末的“计算时间”表示统计生成时间。`n"
            }
            for rel in s["latestTopLevelThemes"] {
                SplitPath(rel, &name, &parent)
                label := RegExReplace(name, "([\[\]*_``])", "\$1")
                text .= "`n- [" label "](" this.LinkPath(rel) ")（" (parent = "" ? "未归档" : "已归档") "）"
                if selfOnlyPaths.Has(rel)
                    text .= "`n  - 只查到该主题自身的时间，子主题活动未知。请核对《统计.md》自身统计中的“最后活动”。"
                else
                    text .= "（含已汇总的子主题活动）"
            }
            if known {
                text .= "`n`n" known " 个主题有可用的活动时间"
                if (known < total)
                    text .= "，其余 " (total - known) " 个缺少时间，未参与比较"
                text .= "。"
                if selfOnly
                    text .= "其中 " selfOnly " 个只能查到顶级主题自身的时间，可能遗漏子主题中更晚的活动。"
                text .= "`n"
            }
        }
        text .= "`n## 如何读这份概览`n`n"
        text .= "- 仓库根目录和归档目录下含《需求.txt》的一级目录各算一个顶级主题。实施步骤等子主题不单独计数。`n"
        text .= "- 比较范围包括已归档主题。有汇总记录时，子主题的活动归到所属顶级主题。归档和刷新概览不会产生新的工作记录。`n"
        text .= "- 本文由 AI Process 自动生成，反映上次刷新时的数据。手动移动目录后，实际位置可能已变化。请勿手改，重新生成会覆盖修改。`n"
        return text "`n<!-- 同步校验：将下方 SHA-256 值与同目录《主题索引.json》的 contentId 比较。不同表示两份文件未同步；相同不保证数据是最新的。`n"
            . "contentId: " data["contentId"] "`n-->`n"
    }
}
