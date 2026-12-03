#Requires AutoHotkey v2.0

; ThemePeriodCost.ahk
; 需求成本的"期内"读模型：把一个顶级主题（根统计单元）的整棵子树按轮次发送日归期，
; 再按给定区间汇总。只读，不写盘（它不是统计，是读模型——统计仍由 PowerShell 侧产出）。
;
; 口径见 约定.md「时间归属」：
;   1) 轮次按 roundDetail[].sendTime 归日（不用文件时间：md 会被打标流程原地重写）；
;   2) 父只取自身轮次，不取 aggregate，否则父子重复；
;   3) 跨午夜整轮记发送日。
;
; 与 ThemeCost 的分工：ThemeCost 出"累计口径"的行与树，本文件出"区间口径"的行；
; 两者读同一份 stats.json，互不依赖（本文件单向依赖 ThemeCost 的读盘与子树遍历）。

class ThemePeriodCost {

    static Cache := 0        ; rootPath -> 索引 Map；0 表示未建
    static Visits := 0       ; path -> [day, ...]；0 表示未建

    ; 刷新时调用：stats.json 与目录都可能变过
    static ClearCache() {
        ThemePeriodCost.Cache := 0
        ThemePeriodCost.Visits := 0
    }

    ; 区间汇总。返回 Map：键与成本行同名（totalSec/cognitionSec/…/visits），
    ; 另加 activeDays（期内有活动的天数）、gapSec/gapUnits（无轮次明细的部分）、
    ; fileMismatch（文件口径对账失败）。无可用统计时返回 ""。
    static PeriodTotals(rootPath, startDay, endDay) {
        index := ThemePeriodCost.RootIndex(rootPath)
        if (!IsObject(index)) {
            return ""
        }

        totals := Map(
            "path", rootPath,
            "name", ExtractFileName(rootPath),
            "project", ExtractProjectName(rootPath),
            "totalSec", 0, "cognitionSec", 0, "humanSec", 0, "aiSec", 0,
            "roundD", 0, "roundE", 0, "roundR", 0, "roundU", 0, "rounds", 0,
            "humanChars", 0, "aiChars", 0,
            "files", 0, "children", 0, "visits", 0,
            "activeDays", 0, "spanDays", 0, "lastActive", "",
            "gapSec", index["gapSec"], "gapUnits", index["gapUnits"],
            "fileMismatch", index["scanDialog"] < index["aggDialog"])

        for day, bucket in index["days"] {
            if (StrCompare(day, startDay) < 0 || StrCompare(day, endDay) > 0) {
                continue
            }
            totals["cognitionSec"] += bucket["cog"]
            totals["humanSec"] += bucket["human"]
            totals["aiSec"] += bucket["ai"]
            totals["totalSec"] += bucket["cog"] + bucket["ai"]
            totals["roundD"] += bucket["rd"]
            totals["roundE"] += bucket["re"]
            totals["roundR"] += bucket["rr"]
            totals["roundU"] += bucket["ru"]
            totals["rounds"] += bucket["rd"] + bucket["re"] + bucket["rr"] + bucket["ru"]
            totals["humanChars"] += bucket["hc"]
            totals["aiChars"] += bucket["ac"]
            totals["activeDays"] += 1
            if (StrCompare(bucket["lastSend"], totals["lastActive"]) > 0) {
                totals["lastActive"] := bucket["lastSend"]
            }
        }
        totals["spanDays"] := totals["activeDays"]

        ; 期内新建的对话文件：按「单元路径|文件名」去重，创建日落在区间内
        seen := Map()
        for pair in index["files"] {
            if (StrCompare(pair[1], startDay) < 0 || StrCompare(pair[1], endDay) > 0) {
                continue
            }
            seen[pair[2]] := 1
        }
        totals["files"] := seen.Count

        totals["visits"] := ThemePeriodCost.CountVisits(rootPath, startDay, endDay)
        return totals
    }

    ; 一个主题在区间内"每天一桶"的原始明细（给按天合计用）。
    ; 与 PeriodTotals 的区别：那边把区间折成一个总数，这边保留每天；桶结构与 RootIndex 的 days 同构。
    ; 返回 Map(day -> {cog, human, ai, rd, re, rr, ru, hc, ac, lastSend})；无数据返回 ""。
    static PeriodDays(rootPath, startDay, endDay) {
        index := ThemePeriodCost.RootIndex(rootPath)
        if (!IsObject(index)) {
            return ""
        }

        sliced := Map()
        for day, bucket in index["days"] {
            if (StrCompare(day, startDay) < 0 || StrCompare(day, endDay) > 0) {
                continue
            }
            sliced[day] := bucket
        }
        return sliced
    }

    ; 某个路径在区间内被打开的次数据（history/index 记录的 time）
    static CountVisits(path, startDay, endDay) {
        ThemePeriodCost.EnsureVisits()
        visits := ThemePeriodCost.Visits
        if (!visits.Has(path)) {
            return 0
        }
        count := 0
        for day in visits[path] {
            if (StrCompare(day, startDay) >= 0 && StrCompare(day, endDay) <= 0) {
                count += 1
            }
        }
        return count
    }

    ; ==================== 内部：建索引 ====================

    static RootIndex(rootPath) {
        if (!IsObject(ThemePeriodCost.Cache)) {
            ThemePeriodCost.Cache := Map()
        }
        if (ThemePeriodCost.Cache.Has(rootPath)) {
            return ThemePeriodCost.Cache[rootPath]
        }

        rootData := ThemeCost.ReadStats(rootPath)
        if (!IsObject(rootData)) {
            ThemePeriodCost.Cache[rootPath] := ""
            return ""
        }

        state := Map(
            "days", Map(),
            "files", [],
            "gapSec", 0,
            "gapUnits", 0,
            "aggDialog", ThemeCost.GetNum(rootData, "aggregate", "humanFiles")
                + ThemeCost.GetNum(rootData, "aggregate", "aiFiles"),
            "scanDialog", 0)

        ThemePeriodCost.CollectUnit(rootPath, 0, state)
        ThemePeriodCost.Cache[rootPath] := state
        return state
    }

    ; 递归一个统计单元：累加它自己的轮次、扫描它自己的顶层对话文件
    static CollectUnit(unitPath, depth, state) {
        data := ThemeCost.ReadStats(unitPath)
        if (!IsObject(data)) {
            return
        }

        ThemePeriodCost.ScanDialogFiles(unitPath, state)

        hasDetail := data.Has("roundDetail") && IsObject(data["roundDetail"])
        if (hasDetail) {
            ThemePeriodCost.AddRounds(data["roundDetail"], state["days"])
        } else {
            ; 没有轮次明细的旧单元：它自身的时间无法归期，记成缺口（只取 time 段，避免与子单元重复）
            gap := ThemeCost.SectionTotal(data, "time")
            if (gap > 0) {
                state["gapSec"] += gap
                state["gapUnits"] += 1
            }
        }

        if (depth >= 10) {
            return
        }
        for childPath in ThemeCost.ListChildStatUnits(unitPath, 0) {
            ThemePeriodCost.CollectUnit(childPath, depth + 1, state)
        }
    }

    static AddRounds(roundDetail, days) {
        for entry in roundDetail {
            if (!IsObject(entry) || !entry.Has("sendTime")) {
                continue
            }
            stamp := entry["sendTime"]
            if (stamp = "" || StrLen(stamp) < 10) {
                continue
            }
            day := SubStr(stamp, 1, 10)
            bucket := days.Has(day) ? days[day] : Map("cog", 0, "ai", 0, "human", 0
                , "rd", 0, "re", 0, "rr", 0, "ru", 0, "hc", 0, "ac", 0, "lastSend", "")

            bucket["cog"] += ThemePeriodCost.EntryCognition(entry)
            bucket["human"] += ThemePeriodCost.EntryHuman(entry)
            bucket["ai"] += ThemePeriodCost.EntryNumber(entry, "aiSec")
            bucket["hc"] += ThemePeriodCost.EntryNumber(entry, "humanChars")
            bucket["ac"] += ThemePeriodCost.EntryNumber(entry, "aiChars")

            roundType := entry.Has("type") ? entry["type"] : ""
            if (roundType = "discussion") {
                bucket["rd"] += 1
            } else if (roundType = "execute") {
                bucket["re"] += 1
            } else if (roundType = "rebuild") {
                bucket["rr"] += 1
            } else {
                bucket["ru"] += 1
            }

            if (StrCompare(stamp, bucket["lastSend"]) > 0) {
                bucket["lastSend"] := stamp
            }
            days[day] := bucket
        }
    }

    ; 扫描一个单元顶层的对话文件：创建日入 files（供"期内新建"），计数供对账
    static ScanDialogFiles(unitPath, state) {
        Loop Files, unitPath "\*", "F" {
            if (InStr(A_LoopFileAttrib, "H")) {
                continue
            }
            name := A_LoopFileName
            if (!DomainConventions.IsDialogFileName(name)) {
                continue
            }
            state["scanDialog"] += 1
            created := FileGetTime(A_LoopFileFullPath, "C")
            if (created = "") {
                continue
            }
            day := SubStr(created, 1, 8)
            day := SubStr(day, 1, 4) "-" SubStr(day, 5, 2) "-" SubStr(day, 7, 2)
            state["files"].Push([day, unitPath "|" name])
        }
    }

    static EnsureVisits() {
        if (IsObject(ThemePeriodCost.Visits)) {
            return
        }
        visits := Map()
        for record in ReadAllIndexRecords() {
            path := record.Has("path") ? record["path"] : ""
            time := record.Has("time") ? record["time"] : ""
            if (path = "" || StrLen(time) < 10) {
                continue
            }
            day := SubStr(time, 1, 10)
            if (visits.Has(path)) {
                visits[path].Push(day)
            } else {
                visits[path] := [day]
            }
        }
        ThemePeriodCost.Visits := visits
    }

    ; ---------- 数值读取：旧世代缺字段时的退路与 ThemeCost 一致 ----------

    static EntryNumber(entry, key) {
        if (entry.Has(key) && IsNumber(entry[key])) {
            return entry[key] + 0
        }
        return 0
    }

    static EntryCognition(entry) {
        if (entry.Has("humanCognitionSec") && IsNumber(entry["humanCognitionSec"])) {
            return entry["humanCognitionSec"] + 0
        }
        return ThemePeriodCost.EntryHuman(entry)
    }

    static EntryHuman(entry) {
        if (entry.Has("humanSec") && IsNumber(entry["humanSec"])) {
            return entry["humanSec"] + 0
        }
        return 0
    }
}
