#Requires AutoHotkey v2.0

; TimeRange.ahk
; 统计时段的单源：把「档位 + 偏移页数」解析成起止日期与显示名。
; 规则见 约定.md 第五章之外的口径说明与实施文档：档位 = 单位 + 基准偏移；
; 周期含今天 → 截到今天，不含今天 → 给完整周期。

class TimeRange {

    static Presets := 0

    static PresetTable() {
        if (!IsObject(TimeRange.Presets)) {
            TimeRange.Presets := Map(
                "今天", Map("unit", "day", "offset", 0)
                , "本周", Map("unit", "week", "offset", 0)
                , "本月", Map("unit", "month", "offset", 0)
                , "本季", Map("unit", "quarter", "offset", 0)
                , "本年", Map("unit", "year", "offset", 0))
        }
        return TimeRange.Presets
    }

    ; 档位的翻页单位；「全部」「自定义」没有单位（返回 ""）
    static UnitOf(name) {
        table := TimeRange.PresetTable()
        return table.Has(name) ? table[name]["unit"] : ""
    }

    ; 解析出 {startDate, endDate, label}；无区间时起止为空串
    static Resolve(name, shift, customStart, customEnd, endIsNow) {
        today := FormatTime(A_Now, "yyyy-MM-dd")
        table := TimeRange.PresetTable()

        if (name = "自定义") {
            startDate := ""
            endDate := ""
            if (customStart != "") {
                startDate := FormatTime(customStart, "yyyy-MM-dd")
            }
            if (endIsNow) {
                endDate := today
            } else if (customEnd != "") {
                endDate := FormatTime(customEnd, "yyyy-MM-dd")
            }
            return Map("startDate", startDate, "endDate", endDate, "label", "自定义")
        }
        if (!table.Has(name)) {
            return Map("startDate", "", "endDate", "", "label", name)
        }

        unit := table[name]["unit"]
        offset := table[name]["offset"] + shift
        startDate := TimeRange.PeriodStart(unit, offset, today)
        endDate := TimeRange.PeriodEnd(unit, offset, startDate)
        if (offset = 0) {
            endDate := today
        }

        label := name
        if (shift != 0) {
            direction := (shift > 0) ? "往后 " : "往前 "
            label .= " · " direction Abs(shift) " " TimeRange.UnitName(unit)
        }
        return Map("startDate", startDate, "endDate", endDate, "label", label)
    }

    ; 最早有数据的日期（index 文件名）：供"翻过头"判断
    static MinDay() {
        global AppRoot
        projectRoot := RegExReplace(AppRoot, "\\[^\\]+$")
        indexDir := projectRoot "\history\index"
        if (!DirExist(indexDir)) {
            return ""
        }
        earliest := ""
        Loop Files, indexDir "\*.jsonl", "F"
        {
            day := SubStr(A_LoopFileName, 1, 10)
            if (earliest = "" || StrCompare(day, earliest) < 0) {
                earliest := day
            }
        }
        return earliest
    }

    static UnitName(unit) {
        switch unit {
            case "day":
                return "天"
            case "week":
                return "周"
            case "month":
                return "月"
            case "quarter":
                return "季"
            case "year":
                return "年"
        }
        return ""
    }

    ; 第 offset 个周期的首日
    static PeriodStart(unit, offset, today) {
        switch unit {
            case "day":
                return TimeRange.AddDays(today, offset)
            case "week":
                return TimeRange.AddDays(TimeRange.WeekStart(today), offset * 7)
            case "month":
                return TimeRange.AddMonths(SubStr(today, 1, 7) "-01", offset)
            case "quarter":
                month := Integer(SubStr(today, 6, 2))
                quarterStartMonth := (Ceil(month / 3) - 1) * 3 + 1
                return TimeRange.AddMonths(SubStr(today, 1, 4) "-" Format("{:02d}", quarterStartMonth) "-01", offset * 3)
            case "year":
                return TimeRange.AddMonths(SubStr(today, 1, 4) "-01-01", offset * 12)
        }
        return today
    }

    ; 第 offset 个周期的末日（完整周期）
    static PeriodEnd(unit, offset, startDate) {
        switch unit {
            case "day":
                return startDate
            case "week":
                return TimeRange.AddDays(startDate, 6)
            case "month":
                return TimeRange.AddDays(TimeRange.AddMonths(startDate, 1), -1)
            case "quarter":
                return TimeRange.AddDays(TimeRange.AddMonths(startDate, 3), -1)
            case "year":
                return TimeRange.AddDays(TimeRange.AddMonths(startDate, 12), -1)
        }
        return startDate
    }

    ; "yyyy-MM-dd" 加减天数
    static AddDays(day, delta) {
        stamp := StrReplace(day, "-") "000000"
        return FormatTime(DateAdd(stamp, delta, "Days"), "yyyy-MM-dd")
    }

    ; "yyyy-MM-dd" 加减月份（月末由 DateAdd 处理，不手写天数）
    ; 只用于月初：按年月直接算。实测 DateAdd(...,-1,"Months") 会返回 20261130235900（上月最后一天 23:59），不能用。
    static AddMonths(day, delta) {
        total := Integer(SubStr(day, 1, 4)) * 12 + Integer(SubStr(day, 6, 2)) - 1 + delta
        year := Floor(total / 12)
        month := total - year * 12 + 1
        return Format("{:04d}-{:02d}-01", year, month)
    }

    ; 本周一（沿用经验总结窗口原实现：2000-01-03 是周一）
    static WeekStart(today) {
        formatted := StrReplace(today, "-")   ; yyyyMMdd（today 是 yyyy-MM-dd，不能直接拼 000000）
        diff := DateDiff(formatted, "20000103", "Days")
        weekDayOffset := Mod(diff, 7)
        if (weekDayOffset < 0) {
            weekDayOffset += 7
        }
        monday := DateAdd(formatted, -weekDayOffset, "Days")
        return FormatTime(monday, "yyyy-MM-dd")
    }
}
