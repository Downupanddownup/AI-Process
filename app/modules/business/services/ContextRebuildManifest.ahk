#Requires AutoHotkey v2.0

class ContextRebuildManifest {
    static TextExtensions := Map(
        "ahk", true, "bat", true, "cmd", true, "csv", true,
        "css", true, "html", true, "ini", true, "java", true,
        "js", true, "json", true, "jsonl", true, "log", true,
        "md", true, "ps1", true, "psm1", true, "sql", true,
        "ts", true, "txt", true, "vue", true, "xml", true,
        "yaml", true, "yml", true
    )

    static Build(themeDir) {
        root := RTrim(themeDir, "\/")
        entries := []
        fileCount := 0
        textBytes := 0
        binaryFileCount := 0
        collapsedReportCount := 0
        manifestText := ""
        this._Collect(themeDir, root, &entries, &fileCount, &textBytes, &binaryFileCount,
            &collapsedReportCount, &manifestText)

        summary := "文件 " fileCount " 份；可读取文本 " FormatByteSize(textBytes)
            . "；二进制文件 " binaryFileCount " 份。"
        if (collapsedReportCount > 0) {
            summary .= "已折叠代码审查报告 " collapsedReportCount " 份。`n`n"
                . "清单中标注「代码审查报告」的目录是独立生成物，默认跳过内部文件。"
                . "需要核对某轮变更或质量建议时按需读 data/report.json；核对进度时读 state/review.json；"
                . "只有核实具体差异时才读取对应快照。"
        }
        return Map(
            "Entries", entries,
            "FileCount", fileCount,
            "TextBytes", textBytes,
            "BinaryFileCount", binaryFileCount,
            "CollapsedReportCount", collapsedReportCount,
            "Summary", summary,
            "ManifestText", manifestText
        )
    }

    static IsCodeReviewReport(dirPath) {
        if !DirExist(dirPath) {
            return false
        }
        SplitPath(dirPath, &dirName)
        if !RegExMatch(dirName, "^CodeReview_\d{8}_\d{6}(?:_\d{2})?$") {
            return false
        }
        return this._IsFile(dirPath "\data\report.json") && this._IsFile(dirPath "\启动报告.bat")
    }

    static _Collect(dirPath, root, &entries, &fileCount, &textBytes, &binaryFileCount,
            &collapsedReportCount, &manifestText) {
        files := []
        subdirs := []
        Loop Files, dirPath "\*", "FD" {
            if InStr(A_LoopFileAttrib, "D") {
                subdirs.Push(A_LoopFileFullPath)
            } else {
                files.Push(A_LoopFileFullPath)
            }
        }

        for filePath in DomainConventions.SortByConvention(files) {
            size := FileGetSize(filePath)
            SplitPath(filePath, , , &ext)
            isText := this.TextExtensions.Has(StrLower(ext))
            if (isText) {
                textBytes += size
            } else {
                binaryFileCount++
            }
            fileCount++
            entries.Push(Map(
                "Path", filePath,
                "RelativePath", SubStr(filePath, StrLen(root) + 2),
                "SizeBytes", size,
                "IsText", isText
            ))
            manifestText .= filePath " [" FormatByteSize(size) "]`n"
        }
        for dir in DomainConventions.SortSubdirsByConvention(subdirs) {
            if (ExtractFileName(dir) = DomainConventions.DataDir) {
                continue
            }
            if this.IsCodeReviewReport(dir) {
                entries.Push(Map(
                    "Path", dir,
                    "RelativePath", SubStr(dir, StrLen(root) + 2),
                    "SizeBytes", 0,
                    "IsText", false,
                    "IsCodeReviewReport", true
                ))
                collapsedReportCount++
                manifestText .= dir " [代码审查报告]`n"
                continue
            }
            this._Collect(dir, root, &entries, &fileCount, &textBytes, &binaryFileCount,
                &collapsedReportCount, &manifestText)
        }
    }

    static _IsFile(path) {
        return FileExist(path) && !DirExist(path)
    }
}
