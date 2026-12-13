#Requires AutoHotkey v2.0
#SingleInstance Off
#Warn All, Off
#Include %A_ScriptDir%\..\..\..\lib\JSON.ahk
#Include %A_ScriptDir%\..\..\..\modules\promptflow\definition\JsonConfigWriter.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\definition\KnowledgeItem.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\definition\KnowledgeReference.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\repository\KnowledgeRepository.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\maintenance\KnowledgeMaintenanceLog.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\maintenance\KnowledgeMaintenance.ahk
#Include %A_ScriptDir%\..\_shared\KnowledgeCli.ahk
#Include %A_ScriptDir%\..\_shared\KnowledgeWriteCli.ahk
global OutPath := KnowledgeCli.OutPath("", "set_status.txt")
OnError((error, mode) => KnowledgeCli.Fail(OutPath, "脚本异常（第 " error.Line " 行）：" error.Message))
SetTimer((*) => KnowledgeCli.Fail(OutPath, "维护超时"), -60000)
KnowledgeWriteCli.Run("set_status")
