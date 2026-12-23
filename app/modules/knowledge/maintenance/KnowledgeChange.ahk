#Requires AutoHotkey v2.0

; 在 data 外构造候选条目。提交只移动本次指定的文件或目录，绝不整条覆盖已有知识。
class KnowledgeChange {
    static Apply(key, operation, request, prepare) {
        root := KnowledgeRepository.DataRoot
        live := root "\" key
        creating := operation = "create"
        if creating && FileExist(live)
            throw Error("知识 key 已存在：" key)
        if !creating && !DirExist(live)
            throw Error("知识不存在：" key)
        if InStr(FileExist(live), "L") || InStr(FileExist(root), "L")
            throw Error("拒绝通过链接目录写入：" live)

        parent := RegExReplace(root, "\\[^\\]+$")
        work := parent "\.knowledge-" DllCall("GetCurrentProcessId") "-" A_TickCount
        if FileExist(work)
            throw Error("临时目录已存在：" work)
        DirCreate(work)
        candidate := work "\" key
        backup := work "\previous.item"
        try {
            before := this.Snapshot(live)
            if creating
                DirCreate(candidate)
            else
                DirCopy(live, candidate)
            part := prepare.Call(candidate, operation, request)
            this.Check(key, candidate)
            this.CheckUnchanged(before, live)
            target := live part
            source := candidate part
            if !FileExist(source) && !FileExist(target)
                return []
            this.Publish(key, live, target, source, backup, work)
            return [target]
        } finally {
            ; 恢复不完整时必须留存原件，不能在清理过程中丢失。
            if !FileExist(backup)
                try DirDelete(work, true)
        }
    }

    static Snapshot(dir) {
        state := Map()
        if !DirExist(dir)
            return state
        state[dir] := ""
        Loop Files, dir "\*", "FDR" {
            path := A_LoopFileFullPath
            if InStr(A_LoopFileAttrib, "L")
                throw Error("条目含链接，无法安全写入：" path)
            state[path] := InStr(A_LoopFileAttrib, "D") ? "" : FileRead(path, "RAW")
        }
        return state
    }

    static CheckUnchanged(before, live) {
        now := this.Snapshot(live)
        if before.Count != now.Count
            throw Error("条目文件数量变化，请重新读取：" live)
        for path, old in before {
            if !now.Has(path) || Type(old) != Type(now[path])
                throw Error("条目结构变化，请重新读取：" path)
            if IsObject(old) && (old.Size != now[path].Size
                || DllCall("ntdll\RtlCompareMemory", "ptr", old, "ptr", now[path], "uptr", old.Size, "uptr") != old.Size)
                throw Error("内容已变化，请重新读取：" path)
        }
    }

    static Check(key, dir) {
        problems := KnowledgeValidator.Check(key, dir)
        if problems.Length
            throw Error(problems[1])
    }

    static Move(source, target) {
        ; 同卷重命名，已有目标或文件被占用时失败，禁止覆盖。
        if !DllCall("MoveFileW", "str", source, "str", target)
            throw OSError(A_LastError, , source " -> " target)
    }

    static Publish(key, live, target, source, backup, work) {
        SplitPath(target, , &parent)
        newParent := !DirExist(parent)
        installed := false
        ; 移动原件至备份到最终复核期间，禁止定时器中断。
        Critical("On")
        try {
            if newParent
                DirCreate(parent)
            if FileExist(target) && FileExist(source) && !DirExist(source) {
                ; 正文和元数据以单文件替换，读取者看不到暂缺的正文。
                if !DllCall("ReplaceFileW", "str", target, "str", source, "str", backup,
                    "uint", 0, "ptr", 0, "ptr", 0)
                    throw OSError(A_LastError, , target)
                installed := true
            } else {
                if FileExist(target)
                    this.Move(target, backup)
                if FileExist(source) {
                    this.Move(source, target)
                    installed := true
                }
            }
            this.Check(key, live)
        } catch as reason {
            try {
                if installed
                    this.Move(target, work "\rejected.item")
                if FileExist(backup)
                    this.Move(backup, target)
                if newParent && DirExist(parent)
                    DirDelete(parent)
            } catch as recovery {
                throw Error("恢复不完整：" target "；检查 " work " / " recovery.Message " / " reason.Message)
            }
            throw Error("未生效，原状态已保留：" target " / " reason.Message)
        } finally {
            Critical("Off")
        }
        if FileExist(backup) {
            try {
                if DirExist(backup)
                    DirDelete(backup, true)
                else
                    FileDelete(backup)
            } catch {
                ; 已提交，清理失败不能触发回滚或覆盖原件。
                try FileAppend("已生效，待清理：" backup "`n", "**", "UTF-8")
            }
        }
    }
}
