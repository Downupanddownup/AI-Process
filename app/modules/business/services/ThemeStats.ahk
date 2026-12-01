#Requires AutoHotkey v2.0

; ThemeStats.ahk
; 主题统计只读服务：读 {主题根}\.aiprocess\stats.json，把原始值转成列表要显示的文本。
; 只读、无副作用、不依赖任何业务模块（调用方知道它，它不知道调用方）。

; ⚠ 显示口径与 PowerShell 侧必须同源，改口径时两边一起改：
;   时长 → app/powershell/time/TimeCalculator.psm1       Format-FriendlyDuration
;   字符 → app/powershell/time/TimeCalculator.psm1          Format-FriendlyCount

; 读统计文件。返回 Map：
;   HasData     是否真正读到（文件不存在 / 解析失败 / 目录缺失 时为 false）
;   其余键      按“键存在且非空”放入；值为 0 是有效值，照常放入
; 只读该主题自身的数据段，不读 aggregate（那是含子主题的汇总）。
LoadThemeStats(themePath) {
    result := Map("HasData", false)

    if (themePath = "") {
        return result
    }

    statsFile := themePath "\.aiprocess\stats.json"
    if (!FileExist(statsFile)) {
        return result
    }

    try {
        data := JSON.Load(FileRead(statsFile, "UTF-8"))
    } catch {
        return result
    }
    if (!IsObject(data)) {
        return result
    }

    result["HasData"] := true

    sections := Map(
        "time", ["roundTotalSec", "humanCognitionSec", "humanSec", "aiSec"],
        "rounds", ["discussion", "execute", "rebuild"],
        "files", ["humanChars", "aiChars"])
    for sectionName, keys in sections {
        if (!data.Has(sectionName) || !IsObject(data[sectionName])) {
            continue
        }
        node := data[sectionName]
        for key in keys {
            if (node.Has(key) && node[key] != "") {
                result[key] := node[key] + 0
            }
        }
    }

    return result
}

; 一组主题统计（每行一份）→ 合计。HasData 为假的行只计数、不参与求和。
; 键名与 LoadThemeStats 输出一致，合计行可直接复用 FormatStat* 系列。
; 只做自身口径的加法；"含子主题"的合计是 ThemeCost.SumRows 的事，两者不可互换。
SumThemeStats(statsList) {
    totals := Map("roundTotalSec", 0, "humanSec", 0, "aiSec", 0, "humanCognitionSec", 0
        , "discussion", 0, "execute", 0, "rebuild", 0
        , "humanChars", 0, "aiChars", 0, "noStats", 0)
    sumKeys := ["roundTotalSec", "humanSec", "aiSec", "humanCognitionSec"
        , "discussion", "execute", "rebuild", "humanChars", "aiChars"]

    for stats in statsList {
        if (!stats.Has("HasData") || !stats["HasData"]) {
            totals["noStats"] += 1
            continue
        }
        for key in sumKeys {
            if (stats.Has(key)) {
                totals[key] += stats[key]
            }
        }
    }

    return totals
}

; 单个时长格
FormatStatDuration(stats, key) {
    if (!stats.Has(key)) {
        return "—"
    }
    return FormatStatDurationSec(stats[key])
}

; 人 / AI 对：任一缺失即整格 —
FormatStatHumanAi(stats) {
    if (!stats.Has("humanSec") || !stats.Has("aiSec")) {
        return "—"
    }
    return FormatStatDurationSec(stats["humanSec"]) " / " FormatStatDurationSec(stats["aiSec"])
}

; 轮次格：rebuild 缺失或为 0 时省略 —— 旧世代主题缺该字段，与新世代显示一致
FormatStatRounds(stats) {
    if (!stats.Has("discussion") || !stats.Has("execute")) {
        return "—"
    }
    text := "讨" stats["discussion"] "·执" stats["execute"]
    if (stats.Has("rebuild") && stats["rebuild"] > 0) {
        text .= "·重" stats["rebuild"]
    }
    return text
}

; 字符格
FormatStatCount(stats, key) {
    if (!stats.Has(key)) {
        return "—"
    }
    return FormatStatCountValue(stats[key]) "字"
}

; ---------- 以下为内部换算（AHK 无私有函数，统一带 Stat 段防与其他模块撞名）----------

; 秒 → 文本：≥1 时 写 "X.X 时"；否则 "N 分"（向下取整，避免出现“60 分”）
; 与 PS 侧 Format-FriendlyDuration 分段阈值一致（其「分」亦为 Floor）
FormatStatDurationSec(sec) {
    sec := Integer(sec)
    if (sec < 3600) {
        return Floor(sec / 60) " 分"
    }
    return Format("{:.1f}", sec / 3600) " 时"
}

; 时长的另一种说法：够 24 小时才给 "X 天 Y 小时"，不够返回空串（调用方据此省掉整段）
; 与 FormatStatDurationSec 同族：一个给"时分"，一个给"天时"，都只做展示
FormatStatDurationDays(sec) {
    sec := Integer(sec)
    if (sec < 86400) {
        return ""
    }
    days := Floor(sec / 86400)
    hours := Floor(Mod(sec, 86400) / 3600)
    if (hours = 0) {
        return days " 天"
    }
    return days " 天 " hours " 小时"
}

; 工作日折算：时长 ÷ 8 小时/工作日，一位小数；不足 1 个工作日返回空串。
; 8 小时是口径不是实现细节——排期与报价里的"人日"通常就是这个数，改这里等于改全项目口径。
; ⚠ 与 FormatStatDurationDays（自然日 = 24 小时）是两个不同口径，调用方要分开标注。
FormatStatWorkdays(sec) {
    hoursPerDay := 8
    sec := Integer(sec)
    if (sec < hoursPerDay * 3600) {
        return ""
    }
    return Format("{:.1f}", sec / (hoursPerDay * 3600)) " 工作日（" hoursPerDay " 小时/日）"
}

; 数值 → 文本：<1万 千分位；<1亿 按万（3 位有效数字）；否则按亿
; 与 PS 侧 Format-FriendlyCount 同规则（AHK 不支持 {:N0}，千分位手写）
FormatStatCountValue(n) {
    n := Integer(n)
    if (n < 10000) {
        return AddStatThousandsSep(n)
    }
    if (n < 100000000) {
        w := n / 10000
        if (w < 10) {
            return Format("{:.2f}", w) "万"
        }
        if (w < 100) {
            return Format("{:.1f}", w) "万"
        }
        return AddStatThousandsSep(Round(w)) "万"
    }
    y := n / 100000000
    if (y < 10) {
        return Format("{:.2f}", y) "亿"
    }
    if (y < 100) {
        return Format("{:.1f}", y) "亿"
    }
    return AddStatThousandsSep(Round(y)) "亿"
}

AddStatThousandsSep(n) {
    s := String(n)
    out := ""
    Loop StrLen(s) {
        out .= SubStr(s, A_Index, 1)
        remaining := StrLen(s) - A_Index
        if (remaining > 0 && Mod(remaining, 3) = 0) {
            out .= ","
        }
    }
    return out
}
