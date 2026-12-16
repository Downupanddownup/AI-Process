#Requires AutoHotkey v2.0

class TopLevelThemeActivity {
    static Resolve(dir, &stats := unset) {
        stats := ThemeStatsReader.Read(dir, &reason)
        if !IsObject(stats)
            return {time: "", source: reason}
        for section in ["aggregate", "time"] {
            group := stats.Get(section, "")
            if !(group is Map)
                continue
            stamp := group.Get("lastActiveAt", "")
            if (Type(stamp) != "String" || !RegExMatch(stamp, "^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d$"))
                continue
            try {
                if (FormatTime(RegExReplace(stamp, "\D"), "yyyy-MM-dd HH:mm:ss") == stamp)
                    return {time: stamp, source: section = "aggregate" ? "aggregate" : "self"}
            }
        }
        return {time: "", source: "invalid"}
    }
}
