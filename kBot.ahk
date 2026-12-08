; Name: kBot
; Description: Records mouse and keyboard input and replays it as a timed macro. Dark UI, editable steps, pixel color picker.
; Author: k
; Version: 3.0
; Tags: macro, recorder, mouse, keyboard, automation, pixel

#Requires AutoHotkey v1.1.37.02
#NoEnv
#SingleInstance Force
#Persistent
SetBatchLines, -1
SetWorkingDir, %A_ScriptDir%
FileEncoding, UTF-8
SetKeyDelay, 0, 0
SetMouseDelay, 0
CoordMode, Mouse, Screen
CoordMode, Pixel, Screen
CoordMode, ToolTip, Screen

; ==========================================================
;  kMouseRecorder - configuration
; ==========================================================
global APP_NAME := "kBot"
global APP_VERSION := "3.0"
global MACRO_EXT := "kbot"

; Palette (RGB)
global C_BG := 0x1A1A1A
global C_PANEL := 0x262626
global C_FIELD := 0x2E2E2E
global C_TEXT := 0xD6D6D6
global C_MUTED := 0x8C8C8C
global C_RED := 0xE53935

; GDI brushes (created once, reused)
global g_BrushBg := DllCall("CreateSolidBrush", "UInt", Bgr(C_BG), "Ptr")
global g_BrushPanel := DllCall("CreateSolidBrush", "UInt", Bgr(C_PANEL), "Ptr")
global g_BrushPanelDark := DllCall("CreateSolidBrush", "UInt", Bgr(0x1D1D1D), "Ptr")
global g_BrushField := DllCall("CreateSolidBrush", "UInt", Bgr(C_FIELD), "Ptr")
global g_BrushRed := DllCall("CreateSolidBrush", "UInt", Bgr(C_RED), "Ptr")
global g_BrushRedDark := DllCall("CreateSolidBrush", "UInt", Bgr(0x8E1F1D), "Ptr")

; Per-control theme overrides for static text controls
global g_StaticBg := {}
global g_StaticFg := {}
global g_HwndRecordBtn := 0

; ==========================================================
;  State
; ==========================================================
global g_Recording := false
global g_Playing := false
global g_Abort := false
global g_Picking := false
global g_BoxPicking := false
global g_BoxStarted := false
global g_BoxSX := 0
global g_BoxSY := 0
global g_BoxLastPress := 0
global g_LoopStart := 0
global g_LoopTimerText := ""
global g_Events := []
global g_Sel := 0
global g_LoadedSel := 0
global g_RecordStart := 0
global g_LastTick := 0
global g_LastMoveX := -1
global g_LastMoveY := -1
global g_GuiHwnd := 0
global g_LogDirty := false
global g_CurrentFile := ""
global g_SideEntries := []
global g_RecentFile := A_ScriptDir . "\kBot-recent.ini"
global g_KeysDown := {}
global g_MouseDown := {}
global g_DlgHwnd := 0
global g_KeyDlgHwnd := 0
global g_DlgRndOn := false
global g_JitterPx := 0
global g_TimeJitter := 0
global g_DownJX := 0
global g_DownJY := 0

; Event type metadata
global g_ClickStyles := [{label: "Extremely fast (40-80ms)", range: "40-80"}, {label: "Fast (80-120ms)", range: "80-120"}, {label: "Normal (100-180ms)", range: "100-180"}, {label: "Slow (180-300ms)", range: "180-300"}]
global g_TypeLabels := {"find": "FIND", "key": "KEY", "click": "CLICK", "move": "MOVE", "mdown": "MOUSE DOWN", "mup": "MOUSE UP", "wheelup": "WHEEL UP", "wheeldown": "WHEEL DOWN", "keydown": "KEY DOWN", "keyup": "KEY UP", "pixel": "PIXEL WAIT", "delay": "DELAY", "text": "TEXT"}

; Punctuation keys replay with an explicit virtual key + scancode (US layout)
; so they reach games that read raw scancodes.
global g_KeySendMap := {"-": "vkBDsc00C", "=": "vkBBsc00D", "[": "vkDBsc01A", "]": "vkDDsc01B", "\": "vkDCsc02B", ";": "vkBAsc027", "'": "vkDEsc028", ",": "vkBCsc033", ".": "vkBEsc034", "/": "vkBFsc035"}

; Keys captured while recording. F9/F10/F11 are reserved for the recorder.
global KEY_LIST := ["a","b","c","d","e","f","g","h","i","j","k","l","m","n","o","p","q","r","s","t","u","v","w","x","y","z"]
KEY_LIST.Push("0","1","2","3","4","5","6","7","8","9")
KEY_LIST.Push("F1","F2","F3","F4","F5","F6","F7","F8","F12","F13","F14","F15","F16","F17","F18","F19","F20","F21","F22","F23","F24")
KEY_LIST.Push("Enter","Space","Tab","Escape","Backspace","Delete","Insert","Home","End","PgUp","PgDn","Up","Down","Left","Right")
KEY_LIST.Push("Numpad0","Numpad1","Numpad2","Numpad3","Numpad4","Numpad5","Numpad6","Numpad7","Numpad8","Numpad9")
KEY_LIST.Push("NumpadDot","NumpadEnter","NumpadAdd","NumpadSub","NumpadMult","NumpadDiv")
KEY_LIST.Push("LShift","RShift","LControl","RControl","LAlt","RAlt","LWin","RWin")
KEY_LIST.Push("CapsLock","NumLock","ScrollLock","PrintScreen","AppsKey")
KEY_LIST.Push("-","=","[","]","\",";","'",",",".","/")

; Keys offered in the keyboard-input dialog (recorder control keys included)
global SEND_KEY_LIST := []
for _, k in KEY_LIST
    SEND_KEY_LIST.Push(k)
SEND_KEY_LIST.Push("F9","F10","F11")

; ==========================================================
;  Bootstrap
; ==========================================================
OnMessage(0x0138, "OnCtlColorStatic")   ; WM_CTLCOLORSTATIC
OnMessage(0x0133, "OnCtlColorEdit")     ; WM_CTLCOLOREDIT
OnMessage(0x0135, "OnCtlColorBtn")      ; WM_CTLCOLORBTN
OnMessage(0x0134, "OnCtlColorListbox")  ; WM_CTLCOLORLISTBOX

Gosub, BuildGui
return

; ==========================================================
;  Global hotkeys
; ==========================================================
F9::Gosub, ToggleRecord
F10::Gosub, PlayMacro
F11::Gosub, StopPlayback
F2::Gosub, CaptureClickPos

#IfWinActive kBot
~*RButton Up::Gosub, LVContextMenu
#IfWinActive

; ==========================================================
;  GUI
; ==========================================================
BuildGui:
    Gui, Main:New, +Resize +MinSize920x640 +HwndMainHwnd, %APP_NAME% %APP_VERSION%
    g_GuiHwnd := MainHwnd
    Gui, Main:Margin, 0, 0
    Gui, Main:Color, % C_BG
    Gui, Main:Font, s9 cD6D6D6, Segoe UI

    ; ---- Header ----
    iconPath := A_ScriptDir . "\kBot.ico"
    hasIcon := FileExist(iconPath)
    if (hasIcon) {
        Gui, Main:Add, Picture, x10 y2 w130 h130 vLogoPic Icon1, %iconPath%
        titleX := 152
    } else {
        Gui, Main:Add, Text, x15 y16 w4 h38 vAccentBar,
        titleX := 28
    }
    Gui, Main:Font, s16 Bold cFFFFFF, Segoe UI
    Gui, Main:Add, Text, x%titleX% y36 w150 h30 vTitleText, kBot
    Gui, Main:Font, s10 c8C8C8, Cascadia Code
    Gui, Main:Add, Text, x%titleX% y66 w420 h18 vTagline, Human-like precision. Effortless macroing.
    Gui, Main:Font, s9 Bold cE53935, Segoe UI
    Gui, Main:Add, Text, x320 y42 w90 h20 vRecLabel,
    Gui, Main:Font, s9 cD6D6D6, Segoe UI
    Gui, Main:Add, Button, x800 y36 w105 h30 gShowHelp vHelpBtn, kBot Guide

    ; ---- Toolbar ----
    Gui, Main:Font, s9 cD6D6D6, Segoe UI
    Gui, Main:Add, Button, x15 y138 w108 h30 gToggleRecord vRecordBtn, Record (F9)
    Gui, Main:Add, Button, x131 y138 w88 h30 gPlayMacro vPlayBtn, Play (F10)
    Gui, Main:Add, Button, x227 y138 w88 h30 gStopPlayback, Stop (F11)
    Gui, Main:Add, Button, x323 y138 w104 h30 gPickPixel vPickBtn, Pick Pixel
    Gui, Main:Add, Button, x435 y138 w76 h30 gClearEvents, Clear
    Gui, Main:Add, Button, x519 y138 w76 h30 gLoadMacro, Load
    Gui, Main:Add, Button, x603 y138 w76 h30 gSaveMacro, Save

    Gui, Main:Font, s9 c8C8C8, Segoe UI
    Gui, Main:Add, Text, x690 y144 w38 h20, Speed:
    Gui, Main:Font, s9 cD6D6D6, Segoe UI
    Gui, Main:Add, Edit, x730 y142 w40 h22 vSpeed, 1.0
    Gui, Main:Font, s9 c8C8C8, Segoe UI
    Gui, Main:Add, Text, x778 y144 w36 h20, Loops:
    Gui, Main:Font, s9 cD6D6D6, Segoe UI
    Gui, Main:Add, Edit, x812 y142 w40 h22 vLoops, 1
    Gui, Main:Font, s12 cD6D6D6, Segoe UI
    Gui, Main:Add, Checkbox, x856 y140 w44 h24 vInfiniteLoop gOnInfiniteToggle, % Chr(8734)
    Gui, Main:Font, s9 cD6D6D6, Segoe UI

    ; ---- Steps list ----
    Gui, Main:Font, s8 c8C8C8, Segoe UI
    Gui, Main:Add, Text, x18 y186 w40 h16, #
    Gui, Main:Add, Text, x64 y186 w60 h16, DELAY
    Gui, Main:Add, Text, x152 y186 w90 h16, TYPE
    Gui, Main:Add, Text, x252 y186 w300 h16, DETAILS
    Gui, Main:Add, Text, x648 y186 w120 h16 vSideLabel, SCRIPTS / MACROS
    Gui, Main:Font, s9 cD6D6D6, Segoe UI
    Gui, Main:Add, Button, x778 y179 w60 h22 gSideClearRecent vSideClearBtn, Clear
    Gui, Main:Add, Button, x845 y179 w60 h22 gSideRefresh vSideRefreshBtn, Refresh

    Gui, Main:Font, s9 cD6D6D6, Consolas
    Gui, Main:Add, ListView, x15 y204 w615 h246 vStepList gOnStepSelect +0x4000, #|Delay|Type|Details
    LV_ModifyCol(1, 44)
    LV_ModifyCol(2, 72)
    LV_ModifyCol(3, 100)
    LV_ModifyCol(4, 365)
    Gui, Main:Font, s9 cD6D6D6, Segoe UI
    Gui, Main:Add, ListBox, x645 y204 w260 h246 vSideList gOnSideSelect
    Gui, Main:Font, s8 c8C8C8, Segoe UI
    Gui, Main:Add, Text, x645 y470 w120 h16 vLoopLogLabel, LOOP TIMES
    Gui, Main:Font, s9 cD6D6D6, Consolas
    Gui, Main:Add, ListBox, x645 y488 w260 h140 vLoopLog

    ; ---- Edit panel ----
    Gui, Main:Font, s8 Bold cE53935, Segoe UI
    Gui, Main:Add, Text, x15 y470 w120 h16 vEditPanelLabel, EDIT STEP

    Gui, Main:Font, s9 cD6D6D6, Segoe UI
    Gui, Main:Add, DropDownList, x15 y490 w78 h200 vEditType, |click|move|mdown|mup|wheelup|wheeldown|keydown|keyup|pixel|delay|text|key|find
    Gui, Main:Add, Edit, x101 y490 w58 h24 vEditDelay,
    Gui, Main:Add, Edit, x167 y490 w48 h24 vEditX,
    Gui, Main:Add, Edit, x223 y490 w48 h24 vEditY,
    Gui, Main:Add, Edit, x279 y490 w48 h24 vEditX2,
    Gui, Main:Add, Edit, x335 y490 w48 h24 vEditY2,
    Gui, Main:Add, Edit, x391 y490 w150 h24 vEditKey,
    Gui, Main:Add, Button, x549 y489 w78 h26 gSetBox vSetBoxBtn, Set Box
    Gui, Main:Add, Checkbox, x635 y491 w84 h20 vAdjustClick gOnAdjustClick, Adjust click
    Gui, Main:Add, DropDownList, x721 y490 w178 h120 vClickStyle, Extremely fast (40-80ms)|Fast (80-120ms)|Normal (100-180ms)|Slow (180-300ms)
    GuiControl, Main:Disable, ClickStyle
    Gui, Main:Add, Button, x15 y521 w56 h26 gAddClick vAddClickBtn, + Click
    Gui, Main:Add, Button, x75 y521 w56 h26 gAddWait vAddWaitBtn, + Wait
    Gui, Main:Add, Button, x135 y521 w56 h26 gAddKey vAddKeyBtn, + Key
    Gui, Main:Add, Button, x195 y521 w56 h26 gAddFind vAddFindBtn, + Find
    Gui, Main:Add, Button, x255 y521 w54 h26 gAddStep vAddStepBtn, Add
    Gui, Main:Add, Button, x313 y521 w54 h26 gApplyStep vApplyStepBtn, Save
    Gui, Main:Add, Button, x371 y521 w54 h26 gDeleteStep vDeleteStepBtn, Delete
    Gui, Main:Add, Button, x429 y521 w46 h26 gMoveStepUp vUpStepBtn, Up
    Gui, Main:Add, Button, x479 y521 w46 h26 gMoveStepDown vDownStepBtn, Down
    Gui, Main:Add, Button, x531 y521 w70 h26 gDuplicateStep vDupBtn, Duplicate
    Gui, Main:Add, Text, x605 y525 w64 h20 vJitterLabel, Random value:
    Gui, Main:Add, Edit, x673 y521 w40 h24 vJitter, 0
    Gui, Main:Add, Text, x721 y525 w56 h20 vTimeJitterLabel, Timing +/-:
    Gui, Main:Add, Edit, x781 y521 w40 h24 vTimeJitter, 0

    ; ---- Status bar ----
    Gui, Main:Font, s9 Bold cD6D6D6, Consolas
    Gui, Main:Add, Text, x360 y598 w200 h22 vLoopTimer Center, 00:00:00:000

    Gui, Main:Font, s9 cD6D6D6, Segoe UI
    Gui, Main:Add, Text, x15 y585 w890 h20 vStatusText,

    ; Dark title bar (Windows 10 2004+ / Windows 11)
    DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", MainHwnd, "UInt", 20, "Int*", 1, "UInt", 4)

    ; ListView colors
    GuiControlGet, hLV, Main:Hwnd, StepList
    SendMessage, 0x1001, 0, % Bgr(C_BG), , ahk_id %hLV%
    SendMessage, 0x1024, 0, % Bgr(C_TEXT), , ahk_id %hLV%
    SendMessage, 0x1026, 0, % Bgr(C_BG), , ahk_id %hLV%

    ; LVS_NOCOLUMNHEADER doesn't always take effect, so the header is hidden explicitly
    ; (after Show and on every resize, otherwise it comes back)

    ; Placeholders
    GuiControlGet, hEdit, Main:Hwnd, EditDelay
    SetEditCueBanner(hEdit, "delay / min-max")
    GuiControlGet, hEdit, Main:Hwnd, EditX
    SetEditCueBanner(hEdit, "x")
    GuiControlGet, hEdit, Main:Hwnd, EditY
    SetEditCueBanner(hEdit, "y")
    GuiControlGet, hEdit, Main:Hwnd, EditX2
    SetEditCueBanner(hEdit, "x2")
    GuiControlGet, hEdit, Main:Hwnd, EditY2
    SetEditCueBanner(hEdit, "y2")
    GuiControlGet, hEdit, Main:Hwnd, EditKey
    SetEditCueBanner(hEdit, "key / color / text")

    ; Theme overrides
    if (!hasIcon) {
        GuiControlGet, h, Main:Hwnd, AccentBar
        g_StaticBg[h] := C_RED
        g_StaticFg[h] := 0xFFFFFF
    }
    GuiControlGet, h, Main:Hwnd, TitleText
    g_StaticFg[h] := 0xFFFFFF
    GuiControlGet, h, Main:Hwnd, Tagline
    g_StaticFg[h] := C_MUTED
    GuiControlGet, h, Main:Hwnd, EditPanelLabel
    g_StaticFg[h] := C_RED
    GuiControlGet, h, Main:Hwnd, RecLabel
    g_StaticFg[h] := C_RED
    GuiControlGet, h, Main:Hwnd, StatusText
    g_StaticFg[h] := C_TEXT
    GuiControlGet, g_HwndRecordBtn, Main:Hwnd, RecordBtn
    Gui, Main:Show, w920 h640, %APP_NAME%
    HideLVHeader()
    Gosub, MainGuiSize
    SetTimer, WatchSelection, 150

    ; Window + tray icon from the project logo
    if (hasIcon) {
        hBig := DllCall("LoadImage", "Ptr", 0, "Str", iconPath, "UInt", 1, "Int", 32, "Int", 32, "UInt", 0x10, "Ptr")
        hSmall := DllCall("LoadImage", "Ptr", 0, "Str", iconPath, "UInt", 1, "Int", 16, "Int", 16, "UInt", 0x10, "Ptr")
        if (hSmall)
            SendMessage, 0x80, 0, %hSmall%, , ahk_id %MainHwnd%
        if (hBig)
            SendMessage, 0x80, 1, %hBig%, , ahk_id %MainHwnd%
        Menu, Tray, Icon, %iconPath%
    }

    ; Hidden step-edit dialog (right-click a step)
    Gui, Dlg:New, +HwndDlgHwnd -MinimizeBox -MaximizeBox, Edit step
    g_DlgHwnd := DlgHwnd
    Gui, Dlg:Color, % C_BG
    Gui, Dlg:Font, s9 cD6D6D6, Segoe UI
    Gui, Dlg:Add, Text, x12 y8 w300 h18 vDlgInfo,
    Gui, Dlg:Add, Text, x12 y36 w30 h20, Type:
    Gui, Dlg:Add, DropDownList, x48 y34 w150 h220 vDlgType gDlgTypeChanged, |click|move|mdown|mup|wheelup|wheeldown|keydown|keyup|key|pixel|delay|text|find
    Gui, Dlg:Add, Text, x12 y64 w20 h20 vDlgXLabel, X:
    Gui, Dlg:Add, Edit, x34 y62 w60 h22 vDlgX,
    Gui, Dlg:Add, Text, x106 y64 w20 h20 vDlgYLabel, Y:
    Gui, Dlg:Add, Edit, x128 y62 w60 h22 vDlgY,
    Gui, Dlg:Add, Text, x12 y92 w26 h20 vDlgX2Label, X2:
    Gui, Dlg:Add, Edit, x34 y90 w60 h22 vDlgX2,
    Gui, Dlg:Add, Text, x106 y92 w26 h20 vDlgY2Label, Y2:
    Gui, Dlg:Add, Edit, x128 y90 w60 h22 vDlgY2,
    Gui, Dlg:Add, Text, x12 y120 w40 h20 vDlgWaitLabel, Wait:
    Gui, Dlg:Add, Edit, x52 y118 w60 h22 vDlgWait,
    Gui, Dlg:Add, Button, x122 y119 w74 h22 gDlgRndToggle vDlgRndBtn, + random
    Gui, Dlg:Add, Edit, x200 y118 w60 h22 vDlgRndMax,
    Gui, Dlg:Add, Text, x12 y148 w160 h20 vDlgMsLabel, ms (base + 0..max random)
    Gui, Dlg:Add, Button, x170 y152 w64 h26 gDlgOK vDlgOKBtn default, OK
    Gui, Dlg:Add, Button, x242 y152 w64 h26 gDlgCancel vDlgCancelBtn, Cancel
    DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", DlgHwnd, "UInt", 20, "Int*", 1, "UInt", 4)

    ; Hidden keyboard-input dialog
    Gui, KeyDlg:New, +HwndKeyDlgHwnd -MinimizeBox -MaximizeBox, Keyboard input
    g_KeyDlgHwnd := KeyDlgHwnd
    Gui, KeyDlg:Color, % C_BG
    Gui, KeyDlg:Font, s9 cD6D6D6, Segoe UI
    Gui, KeyDlg:Add, Text, x12 y12 w220 h18, Choose the key to press:
    keyItems := ""
    for _, kk in SEND_KEY_LIST {
        if (keyItems = "")
            keyItems := kk
        else
            keyItems := keyItems . "|" . kk
    }
    Gui, KeyDlg:Add, DropDownList, x12 y36 w220 h300 vKeyChoice, %keyItems%
    Gui, KeyDlg:Add, Button, x12 y76 w80 h26 gKeyDlgOK vKeyOKBtn default, OK
    Gui, KeyDlg:Add, Button, x100 y76 w80 h26 gKeyDlgCancel vKeyCancelBtn, Cancel
    DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", KeyDlgHwnd, "UInt", 20, "Int*", 1, "UInt", 4)

    ; Hidden box-selection hint dialog
    Gui, BoxDlg:New, +HwndBoxDlgHwnd -MinimizeBox -MaximizeBox, Box select
    Gui, BoxDlg:Color, % C_BG
    Gui, BoxDlg:Font, s9 cD6D6D6, Segoe UI
    Gui, BoxDlg:Add, Text, x14 y12 w330 h34, Move the mouse to the FIRST corner and press SPACE.`nThen move to the opposite corner and press SPACE again.
    Gui, BoxDlg:Add, Text, x14 y52 w330 h18, Press Esc to cancel while selecting.
    Gui, BoxDlg:Add, Button, x200 y78 w64 h26 gBoxDlgOK vBoxOKBtn default, OK
    Gui, BoxDlg:Add, Button, x272 y78 w64 h26 gBoxDlgCancel vBoxCancelBtn, Cancel
    DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", BoxDlgHwnd, "UInt", 20, "Int*", 1, "UInt", 4)

    ; Hidden help window
    helpContent =
(
kBot - quick guide
==============================

WHAT IT DOES
Records mouse and keyboard input and replays it as a macro you can edit step by step.

HOTKEYS
F2   capture the current mouse position into X/Y (also inside the step dialog)
F9   start / stop recording
F10  play the macro
F11  stop playback

RECORDING
1. Press F9.
2. Do your thing (clicks, keys, movement).
3. Press F9 again.
Input over the kBot window itself is ignored on purpose.
If nothing is captured, run the game and kBot at the same privilege level (both normal or both as administrator).

PLAYING
F10 plays, F11 stops. Speed and Loops sit next to each other; tick the infinity box to loop forever.
During playback the step list highlights the step being executed and the editor follows it.

EDITING STEPS
Click a step to load it below. Change type, delay, X/Y, box, key/colour or text and press Save.
Add / Delete / Up / Down manage the list. + Click, + Wait, + Key and + Find are quick-add buttons.
Right-click a step (or double-click it) for the step dialog: coordinates, wait time and an optional random extra time.

STEP TYPES
click         full click at X/Y (or a random point inside the box)
move          move the cursor
mdown / mup   separate mouse press / release (for drags)
wheelup/down  scroll
keydown/up    separate key press / release
key           full key press
pixel         wait until a pixel matches a colour (inside the box if one is set)
delay         plain wait
text          type a literal text
find          search the box for a colour, then click it

COORDINATES AND THE BOX
Set X/Y by hand, with F2, or drag a box with Set Box (SPACE for the first corner, SPACE again for the opposite corner).
Click steps with a box click a random point inside it. + Find and pixel waits search inside the box.

COLOURS
Pick Pixel shows the cursor position and colour live; click to add a pixel step.
Colours are 6 hex digits, e.g. E53935.

+FIND (COLOUR CLICK) AND COLOUR WAITS
Set a box with Set Box, put the colour in the key field (or use Pick Pixel),
then press + Find: playback searches the box for that colour and clicks the first match.
+ Wait with a colour in the key field adds a colour WAIT instead of a plain sleep:
it waits until the colour appears (inside the box, if one is set) or times out.
The delay field of a step is the timeout for both.

RANDOMNESS
Any delay accepts a range: 300-800 waits a random 300-800 ms.
Random value = +/- px on clicks and +/- ms on delays.
Timing +/- adds a random offset to every delay.

FILES
Save / Load store macros as .kbot text files (one step per line).
The sidebar lists recently used macros and every script/macro under the kBot folder.
Double-click a macro to load it, or an .ahk script to launch it.

CLICK STYLES
Adjust click + the duration list control how long the mouse button is held,
from an extremely fast click (40-80 ms) to a slow deliberate one (180-300 ms).
)
    Gui, Help:New, +HwndHelpHwnd -MinimizeBox -MaximizeBox, kBot Guide
    Gui, Help:Color, % C_BG
    Gui, Help:Font, s9 cD6D6D6, Consolas
    Gui, Help:Add, Edit, x12 y12 w616 h460 vHelpText ReadOnly Multi VScroll,
    GuiControl, Help:, HelpText, %helpContent%
    Gui, Help:Font, s9 cD6D6D6, Segoe UI
    Gui, Help:Add, Button, x12 y482 w80 h26 gHelpClose vHelpCloseBtn, Close
    DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", HelpHwnd, "UInt", 20, "Int*", 1, "UInt", 4)

    RefreshSidebar()
return

MainGuiSize:
    if (A_EventInfo = 1)
        return
    ; A_GuiWidth/A_GuiHeight only exist during a real GuiSize event, so derive
    ; the logical client size from GetClientRect (physical) and the DPI scale.
    VarSetCapacity(rcSz, 16, 0)
    DllCall("GetClientRect", "Ptr", MainHwnd, "Ptr", &rcSz)
    scale := A_ScreenDPI / 96
    if (scale <= 0)
        scale := 1
    w := Round(NumGet(rcSz, 8, "Int") / scale)
    h := Round(NumGet(rcSz, 12, "Int") / scale)
    if (w < 200 || h < 200)
        return
    listW := w - 305
    listH := h - 204 - 185
    if (listH < 100)
        listH := 100
    GuiControl, Main:Move, StepList, % "w" . listW . " h" . listH
    Gui, Main:Default
    Gui, Main:ListView, StepList
    LV_ModifyCol(4, listW - 44 - 72 - 100 - 30)
    sideX := w - 275
    GuiControl, Main:Move, SideLabel, % "x" . sideX
    GuiControl, Main:Move, SideClearBtn, % "x" . (sideX + 133)
    GuiControl, Main:Move, SideRefreshBtn, % "x" . (sideX + 200)
    sideListH := listH - 170
    if (sideListH < 60)
        sideListH := 60
    GuiControl, Main:Move, SideList, % "x" . sideX . " w260 h" . sideListH
    GuiControl, Main:Move, LoopLogLabel, % "x" . sideX . " y" . (204 + sideListH + 6)
    GuiControl, Main:Move, LoopLog, % "x" . sideX . " y" . (204 + sideListH + 24) . " w260 h140"
    GuiControl, Main:Move, LoopTimer, % "x" . (w // 2 - 100) . " y" . (h - 32) . " w200"

    panelY := h - 170
    GuiControl, Main:Move, EditPanelLabel, % "y" . panelY
    fy := panelY + 20
    GuiControl, Main:Move, EditType, % "y" . fy
    GuiControl, Main:Move, EditDelay, % "y" . fy
    GuiControl, Main:Move, EditX, % "y" . fy
    GuiControl, Main:Move, EditY, % "y" . fy
    GuiControl, Main:Move, EditX2, % "y" . fy
    GuiControl, Main:Move, EditY2, % "y" . fy
    GuiControl, Main:Move, EditKey, % "y" . fy
    GuiControl, Main:Move, SetBoxBtn, % "y" . (fy - 1)
    GuiControl, Main:Move, AdjustClick, % "y" . (fy + 1)
    GuiControl, Main:Move, ClickStyle, % "y" . fy
    GuiControl, Main:Move, AddClickBtn, % "y" . (fy + 31)
    GuiControl, Main:Move, AddWaitBtn, % "y" . (fy + 31)
    GuiControl, Main:Move, AddKeyBtn, % "y" . (fy + 31)
    GuiControl, Main:Move, AddFindBtn, % "y" . (fy + 31)
    GuiControl, Main:Move, AddStepBtn, % "y" . (fy + 31)
    GuiControl, Main:Move, ApplyStepBtn, % "y" . (fy + 31)
    GuiControl, Main:Move, DeleteStepBtn, % "y" . (fy + 31)
    GuiControl, Main:Move, UpStepBtn, % "y" . (fy + 31)
    GuiControl, Main:Move, DownStepBtn, % "y" . (fy + 31)
    GuiControl, Main:Move, DupBtn, % "y" . (fy + 31)
    GuiControl, Main:Move, JitterLabel, % "y" . (fy + 35)
    GuiControl, Main:Move, Jitter, % "y" . (fy + 31)
    GuiControl, Main:Move, TimeJitterLabel, % "y" . (fy + 35)
    GuiControl, Main:Move, TimeJitter, % "y" . (fy + 31)
    GuiControl, Main:Move, StatusText, % "y" . (h - 55) . " w" . listW
    HideLVHeader()
return

MainGuiClose:
    if (g_Recording)
        Gosub, StopRecording
    if (g_Picking)
        StopPicking()
    if (g_BoxPicking)
        StopBoxPicking()
    ExitApp
return

MainGuiEscape:
    if (g_BoxPicking) {
        StopBoxPicking()
        return
    }
    if (g_Picking) {
        StopPicking()
        return
    }
    if (g_Playing) {
        g_Abort := true
        return
    }
    if (g_Recording)
        return
    ExitApp
return

; ==========================================================
;  Recording
; ==========================================================
ToggleRecord:
    if (g_Recording)
        Gosub, StopRecording
    else
        Gosub, StartRecording
return

StartRecording:
    if (g_Playing) {
        SetStatus("Cannot record while playback is running.")
        return
    }
    if (g_Picking)
        StopPicking()
    if (g_BoxPicking)
        StopBoxPicking()
    g_Events := []
    g_Sel := 0
    g_KeysDown := {}
    g_MouseDown := {}
    g_LogDirty := false
    g_LastMoveX := -1
    g_LastMoveY := -1
    g_LastTick := A_TickCount
    g_RecordStart := A_TickCount
    g_Recording := true

    RegisterKeyHooks(true)
    Hotkey, ~*LButton, RecordMouseDown, On
    Hotkey, ~*LButton Up, RecordMouseUp, On
    Hotkey, ~*RButton, RecordMouseDownR, On
    Hotkey, ~*RButton Up, RecordMouseUpR, On
    Hotkey, ~*MButton, RecordMouseDownM, On
    Hotkey, ~*MButton Up, RecordMouseUpM, On
    Hotkey, ~*WheelUp, RecordWheelUp, On
    Hotkey, ~*WheelDown, RecordWheelDown, On

    SetTimer, SampleMouse, 15
    SetTimer, RecordTick, 500

    GuiControl, Main:, RecordBtn, Stop (F9)
    GuiControl, Main:, RecLabel, REC
    RefreshList()
    SetStatus("Recording... press F9 to stop.")
return

StopRecording:
    if (!g_Recording)
        return
    g_Recording := false
    RegisterKeyHooks(false)
    Hotkey, ~*LButton, RecordMouseDown, Off
    Hotkey, ~*LButton Up, RecordMouseUp, Off
    Hotkey, ~*RButton, RecordMouseDownR, Off
    Hotkey, ~*RButton Up, RecordMouseUpR, Off
    Hotkey, ~*MButton, RecordMouseDownM, Off
    Hotkey, ~*MButton Up, RecordMouseUpM, Off
    Hotkey, ~*WheelUp, RecordWheelUp, Off
    Hotkey, ~*WheelDown, RecordWheelDown, Off
    SetTimer, SampleMouse, Off
    SetTimer, RecordTick, Off
    FlushHeldInput()

    GuiControl, Main:, RecordBtn, Record (F9)
    GuiControl, Main:, RecLabel,
    RefreshList()
    n := g_Events.MaxIndex()
    if (n = "")
        n := 0
    SetStatus("Recorded " . n . " step(s). Select a step to edit it, or press F10 to play.")
return

SampleMouse:
    if (!g_Recording)
        return
    MouseGetPos, mx, my
    if (MouseOverGui(mx, my))
        return
    if (mx = g_LastMoveX && my = g_LastMoveY)
        return
    g_LastMoveX := mx
    g_LastMoveY := my
    AddEvent("move", mx, my, "")
return

RecordTick:
    if (!g_Recording)
        return
    if (g_LogDirty) {
        g_LogDirty := false
        RefreshList()
    }
    n := g_Events.MaxIndex()
    if (n = "")
        n := 0
    if (n = 0) {
        elapsed := (A_TickCount - g_RecordStart) // 1000
        if (elapsed >= 3)
            SetStatus("Recording... no input captured yet. Move or click OUTSIDE this window. If you act in the game and nothing appears, run the game and this recorder at the same privilege level (both normal or both as administrator).")
        else
            SetStatus("Recording... press F9 to stop.")
    } else {
        SetStatus("Recording... " . n . " step(s). Press F9 to stop.")
    }
return

; Mouse button labels
RecordMouseDown:
    RecordMouse("mdown", "left")
return
RecordMouseUp:
    RecordMouse("mup", "left")
return
RecordMouseDownR:
    RecordMouse("mdown", "right")
return
RecordMouseUpR:
    RecordMouse("mup", "right")
return
RecordMouseDownM:
    RecordMouse("mdown", "middle")
return
RecordMouseUpM:
    RecordMouse("mup", "middle")
return
RecordWheelUp:
    RecordWheel("wheelup")
return
RecordWheelDown:
    RecordWheel("wheeldown")
return

OnKeyDown:
    RecordKey("down")
return

OnKeyUp:
    RecordKey("up")
return

; ==========================================================
;  Playback
; ==========================================================
PlayMacro:
    if (g_Recording) {
        SetStatus("Stop recording first (F9).")
        return
    }
    if (g_Picking)
        StopPicking()
    if (g_BoxPicking)
        StopBoxPicking()
    if (g_Playing) {
        SetStatus("Playback is already running (F11 to stop).")
        return
    }
    n := g_Events.MaxIndex()
    if (n = "" || n < 1) {
        SetStatus("Nothing to play. Record or load a macro first.")
        return
    }
    Gui, Main:Submit, NoHide
    speed := Speed + 0.0
    if (speed <= 0)
        speed := 1.0
    loops := Loops + 0
    if (loops < 1)
        loops := 1
    infinite := InfiniteLoop + 0
    g_JitterPx := Jitter + 0
    if (g_JitterPx < 0)
        g_JitterPx := 0
    g_TimeJitter := TimeJitter + 0
    if (g_TimeJitter < 0)
        g_TimeJitter := 0

    g_Playing := true
    g_Abort := false
    GuiControl, Main:, PlayBtn, Playing...
    SetStatus("Starting in 1 second... Press F11 to cancel.")
    Sleep, 1000

    GuiControl, Main:, LoopLog, |
    GuiControl, Main:, LoopTimer, 00:00:00:000
    g_LoopTimerText := "00:00:00:000"
    g_LoopStart := A_TickCount
    SetTimer, LoopTimerTick, 100

    loopIndex := 0
    while ((infinite || loopIndex < loops) && !g_Abort) {
        loopIndex++
        Loop, % n {
            if (g_Abort)
                break
            e := g_Events[A_Index]
            Gui, Main:Default
            Gui, Main:ListView, StepList
            LV_Modify(0, "-Select")
            LV_Modify(A_Index, "Select Vis")
            LoadStepToEditor(A_Index)
            SetStatus("Playing step #" . A_Index . " of " . n . " (" . e.type . ")...")
            d := RandomDelayMs(e.delay) / speed
            if (g_TimeJitter > 0) {
                lo := -g_TimeJitter
                Random, tj, %lo%, %g_TimeJitter%
                d += tj
                if (d < 0)
                    d := 0
            }
            if (e.type = "pixel")
                d := 0
            if (A_Index = 1 && loopIndex = 1)
                d := 0
            if (d > 0)
                Sleep, % Round(d)
            if (g_Abort)
                break
            PlayEvent(e)
        }
        dur := A_TickCount - g_LoopStart
        g_LoopTimerText := FormatMs(dur)
        GuiControl, Main:, LoopTimer, %g_LoopTimerText%
        GuiControl, Main:, LoopLog, % "Loop " . loopIndex . ": " . g_LoopTimerText
        g_LoopStart := A_TickCount
    }

    g_Playing := false
    SetTimer, LoopTimerTick, Off
    GuiControl, Main:, PlayBtn, Play (F10)
    if (g_Abort)
        SetStatus("Playback stopped.")
    else
        SetStatus("Playback finished.")
return

StopPlayback:
    if (g_Playing)
        g_Abort := true
return

LoopTimerTick:
    if (!g_Playing)
        return
    newText := FormatMs(A_TickCount - g_LoopStart)
    if (newText != g_LoopTimerText) {
        g_LoopTimerText := newText
        GuiControl, Main:, LoopTimer, %newText%
    }
return

; ==========================================================
;  Pixel picker
; ==========================================================
PickPixel:
    if (g_Picking) {
        StopPicking()
        return
    }
    if (g_Recording || g_Playing) {
        SetStatus("Stop recording or playback first.")
        return
    }
    if (g_BoxPicking)
        StopBoxPicking()
    StartPicking()
return

StartPicking() {
    global g_Picking
    g_Picking := true
    Hotkey, ~*LButton, CapturePixel, On
    SetTimer, PickTimer, 40
    GuiControl, Main:, PickBtn, Cancel Pick
}

StopPicking() {
    global g_Picking
    if (!g_Picking)
        return
    g_Picking := false
    SetTimer, PickTimer, Off
    Hotkey, ~*LButton, CapturePixel, Off
    GuiControl, Main:, PickBtn, Pick Pixel
    SetStatus("Pixel picking cancelled.")
}

PickTimer:
    if (!g_Picking)
        return
    MouseGetPos, mx, my
    PixelGetColor, pc, mx, my, RGB
    SetStatus("Picking pixel: (" . mx . ", " . my . ")  #" . SubStr(pc, 3) . "  - click to add a step, Esc to cancel")
    if GetKeyState("Escape", "P")
        StopPicking()
return

CapturePixel:
    if (!g_Picking)
        return
    MouseGetPos, mx, my
    if (MouseOverGui(mx, my))
        return
    PixelGetColor, pc, mx, my, RGB
    color := SubStr(pc, 3)
    GuiControl, Main:, EditKey, %color%
    g_Events.Push({type: "pixel", x: mx, y: my, key: color, delay: 5000, x2: 0, y2: 0, hold: ""})
    g_Sel := g_Events.MaxIndex()
    RefreshList()
    StopPicking()
    SetStatus("Pixel step added: #" . color . " at (" . mx . ", " . my . "). Edit the delay to change the wait timeout.")
return

; ==========================================================
;  Box selection (for click steps)
; ==========================================================
SetBox:
    if (g_BoxPicking) {
        StopBoxPicking()
        return
    }
    if (g_Recording || g_Playing) {
        SetStatus("Stop recording or playback first.")
        return
    }
    if (g_Picking)
        StopPicking()
    Gui, BoxDlg:Show, w360 h134, Box select
return

StartBoxPicking() {
    global g_BoxPicking, g_BoxStarted
    g_BoxPicking := true
    g_BoxStarted := false
    Hotkey, *Space, BoxSpace, On
    Hotkey, *LButton, BoxSpace, On
    SetTimer, BoxTick, 30
    GuiControl, Main:, SetBoxBtn, Cancel Box
    SetStatus("Box selection: click or press SPACE at the first corner, again at the opposite corner (Esc cancels).")
}

StopBoxPicking() {
    global g_BoxPicking, g_BoxStarted
    if (!g_BoxPicking)
        return
    g_BoxPicking := false
    g_BoxStarted := false
    SetTimer, BoxTick, Off
    Hotkey, *Space, BoxSpace, Off
    Hotkey, *LButton, BoxSpace, Off
    ToolTip
    GuiControl, Main:, SetBoxBtn, Set Box
}

BoxSpace:
    if (!g_BoxPicking)
        return
    if (A_TickCount - g_BoxLastPress < 150)   ; ignore key repeats
        return
    g_BoxLastPress := A_TickCount
    MouseGetPos, bx, by
    if (!g_BoxStarted) {
        g_BoxStarted := true
        g_BoxSX := bx
        g_BoxSY := by
        SetStatus("First corner (" . bx . ", " . by . "). Move to the opposite corner and press SPACE again.")
        return
    }
    g_BoxStarted := false
    x1 := g_BoxSX < bx ? g_BoxSX : bx
    y1 := g_BoxSY < by ? g_BoxSY : by
    x2 := g_BoxSX > bx ? g_BoxSX : bx
    y2 := g_BoxSY > by ? g_BoxSY : by
    if (x2 - x1 < 2 || y2 - y1 < 2) {
        SetStatus("Box too small. Press SPACE to start again, or Esc to cancel.")
        return
    }
    GuiControl, Main:, EditX, %x1%
    GuiControl, Main:, EditY, %y1%
    GuiControl, Main:, EditX2, %x2%
    GuiControl, Main:, EditY2, %y2%
    GuiControlGet, curType, Main:, EditType
    if (Trim(curType) = "")
        GuiControl, Main:ChooseString, EditType, click
    StopBoxPicking()
    SetStatus("Box captured: (" . x1 . ", " . y1 . ") - (" . x2 . ", " . y2 . "). Playback clicks a random point inside it.")
return

BoxTick:
    if (!g_BoxPicking)
        return
    if (GetKeyState("Escape", "P")) {
        StopBoxPicking()
        SetStatus("Box selection cancelled.")
        return
    }
    MouseGetPos, cx, cy
    if (!g_BoxStarted) {
        ToolTip, Click or press SPACE: first corner (Esc cancels), cx + 18, cy + 18
        return
    }
    x1 := g_BoxSX < cx ? g_BoxSX : cx
    y1 := g_BoxSY < cy ? g_BoxSY : cy
    x2 := g_BoxSX > cx ? g_BoxSX : cx
    y2 := g_BoxSY > cy ? g_BoxSY : cy
    ToolTip, % "Box: (" . x1 . ", " . y1 . ") - (" . x2 . ", " . y2 . ")  -  click/SPACE again to finish", cx + 18, cy + 18
return

; (box corners are set with SPACE - see BoxSpace above)
BoxDlgOK:
    Gui, BoxDlg:Hide
    StartBoxPicking()
return

BoxDlgCancel:
BoxDlgClose:
BoxDlgEscape:
    Gui, BoxDlg:Hide
return

ShowHelp:
    Gui, Help:Show, w640 h520, kBot Guide
return

HelpClose:
HelpGuiClose:
HelpGuiEscape:
    Gui, Help:Hide
return

; ==========================================================
;  Capture current mouse position into the editor (F2)
; ==========================================================
CaptureClickPos:
    if (g_Recording || g_Playing || g_BoxPicking || g_Picking) {
        SetStatus("Cannot capture a position right now.")
        return
    }
    MouseGetPos, mx, my
    if (g_DlgHwnd && DllCall("IsWindowVisible", "Ptr", g_DlgHwnd)) {
        GuiControl, Dlg:, DlgX, %mx%
        GuiControl, Dlg:, DlgY, %my%
        SetStatus("Captured mouse position: (" . mx . ", " . my . ") into the step editor.")
        return
    }
    GuiControl, Main:, EditX, %mx%
    GuiControl, Main:, EditY, %my%
    SetStatus("Captured mouse position: (" . mx . ", " . my . "). Click Add or Apply to store it.")
return

; ==========================================================
;  Right-click step editor
; ==========================================================
LVContextMenu:
    MouseGetPos, mx, my
    GuiControlGet, hLV, Main:Hwnd, StepList
    VarSetCapacity(pt, 8, 0)
    NumPut(mx, pt, 0, "Int")
    NumPut(my, pt, 4, "Int")
    DllCall("ScreenToClient", "Ptr", hLV, "Ptr", &pt)
    cx := NumGet(pt, 0, "Int")
    cy := NumGet(pt, 4, "Int")
    VarSetCapacity(hfi, 24, 0)
    NumPut(cx, hfi, 0, "Int")
    NumPut(cy, hfi, 4, "Int")
    SendMessage, 0x1012, 0, % &hfi, , ahk_id %hLV%
    item := NumGet(hfi, 12, "Int")
    if (item < 1)
        return
    g_Sel := item
    RefreshList()
    Menu, StepCtx, DeleteAll
    Menu, StepCtx, Add, Edit step..., CtxEdit
    Menu, StepCtx, Add, Duplicate step, CtxDuplicate
    Menu, StepCtx, Add, Delete step, CtxDelete
    Menu, StepCtx, Show
return

CtxEdit:
    OpenStepDialog()
return

CtxDuplicate:
    n := g_Events.MaxIndex()
    if (n = "")
        n := 0
    if (g_Sel >= 1 && g_Sel <= n) {
        e := g_Events[g_Sel]
        dup := {type: e.type, x: e.x, y: e.y, key: e.key, delay: e.delay, x2: e.x2, y2: e.y2, hold: e.hold}
        g_Events.InsertAt(g_Sel + 1, dup)
        g_Sel += 1
        RefreshList()
        SetStatus("Step duplicated.")
    }
return

CtxDelete:
    Gosub, DeleteStep
return

DuplicateStep:
    Gosub, CtxDuplicate
return

DlgOK:
    Gui, Dlg:Submit
    n := g_Events.MaxIndex()
    if (n = "")
        n := 0
    if (g_Sel < 1 || g_Sel > n) {
        Gui, Dlg:Hide
        return
    }
    e := g_Events[g_Sel]
    if (g_TypeLabels.HasKey(DlgType))
        e.type := DlgType
    e.x := Round(DlgX + 0)
    e.y := Round(DlgY + 0)
    e.x2 := Round(DlgX2 + 0)
    e.y2 := Round(DlgY2 + 0)
    base := DlgWait + 0
    if (g_DlgRndOn) {
        extra := DlgRndMax + 0
        if (extra < 0)
            extra := 0
        e.delay := base . "-" . (base + extra)
    } else {
        e.delay := base
    }
    g_Events[g_Sel] := e
    Gui, Dlg:Hide
    RefreshList()
    SetStatus("Step #" . g_Sel . " updated.")
return

DlgCancel:
DlgGuiClose:
DlgGuiEscape:
    Gui, Dlg:Hide
return

DlgRndToggle:
    g_DlgRndOn := !g_DlgRndOn
    UpdateRndBtn()
return

DlgTypeChanged:
    GuiControlGet, dt, Dlg:, DlgType
    UpdateDlgFields(dt)
return

UpdateRndBtn() {
    global g_DlgRndOn
    if (g_DlgRndOn) {
        GuiControl, Dlg:, DlgRndBtn, + random ON
        GuiControl, Dlg:Enable, DlgRndMax
    } else {
        GuiControl, Dlg:, DlgRndBtn, + random
        GuiControl, Dlg:Disable, DlgRndMax
    }
}

; ==========================================================
;  Step editing
; ==========================================================
OnStepSelect:
    row := LV_GetNext(0)
    if (row >= 1 && A_GuiEvent = "DoubleClick")
        OpenStepDialog()
return

WatchSelection:
    GuiControlGet, hLV, Main:Hwnd, StepList
    if (!hLV)
        return
    SendMessage, 0x100C, -1, 2, , ahk_id %hLV%   ; LVM_GETNEXTITEM -1, LVNI_SELECTED
    row := ErrorLevel
    if (row < 0)
        row := 0
    else
        row += 1
    if (row != g_LoadedSel) {
        g_LoadedSel := row
        if (row >= 1)
            LoadStepToEditor(row)
    }
return

ApplyStep:
    if (g_Recording || g_Playing || g_BoxPicking) {
        SetStatus("Stop recording, playback or box selection before editing steps.")
        return
    }
    if (g_Sel < 1 || g_Sel > g_Events.MaxIndex()) {
        SetStatus("Select a step first.")
        return
    }
    Gui, Main:Submit, NoHide
    if (!ParseStep(EditType, EditDelay, EditX, EditY, EditX2, EditY2, EditKey, step))
        return
    g_Events[g_Sel] := step
    RefreshList()
    SetStatus("Step #" . g_Sel . " updated.")
return

AddStep:
    if (g_Recording || g_Playing || g_BoxPicking) {
        SetStatus("Stop recording, playback or box selection before editing steps.")
        return
    }
    Gui, Main:Submit, NoHide
    if (!ParseStep(EditType, EditDelay, EditX, EditY, EditX2, EditY2, EditKey, step))
        return
    InsertStep(step)
return

AddClick:
    if (g_Recording || g_Playing || g_BoxPicking) {
        SetStatus("Stop recording, playback or box selection before editing steps.")
        return
    }
    Gui, Main:Submit, NoHide
    x := Round(EditX + 0)
    y := Round(EditY + 0)
    if (Trim(EditX) = "" && Trim(EditY) = "") {
        MouseGetPos, x, y
        GuiControl, Main:, EditX, %x%
        GuiControl, Main:, EditY, %y%
    }
    x2 := Round(EditX2 + 0)
    y2 := Round(EditY2 + 0)
    key := Trim(EditKey)
    if (key = "")
        key := "left"
    StringLower, key, key
    if (key != "left" && key != "right" && key != "middle") {
        SetStatus("Click button must be left, right or middle.")
        return
    }
    d := Trim(EditDelay)
    if (d = "")
        d := "0"
    if (!RegExMatch(d, "^\d+(-\d+)?$")) {
        SetStatus("Delay must be a number or a range like 300-800 (ms).")
        return
    }
    step := {type: "click", x: x, y: y, key: key, delay: d, x2: x2, y2: y2, hold: ClickHoldFromUi()}
    InsertStep(step)
return

AddWait:
    if (g_Recording || g_Playing || g_BoxPicking) {
        SetStatus("Stop recording, playback or box selection before editing steps.")
        return
    }
    Gui, Main:Submit, NoHide
    color := Trim(EditKey)
    color := RegExReplace(color, "i)^(#|0x)")
    StringUpper, color, color
    d := Trim(EditDelay)
    if (RegExMatch(color, "^[0-9A-F]{6}$")) {
        ; a color is set: add a color wait instead of a plain sleep
        if (d = "")
            d := "5000"
        if (!RegExMatch(d, "^\d+(-\d+)?$")) {
            SetStatus("Delay must be a number or a range like 300-800 (ms).")
            return
        }
        step := {type: "pixel", x: Round(EditX + 0), y: Round(EditY + 0), key: color, delay: d, x2: Round(EditX2 + 0), y2: Round(EditY2 + 0), hold: ""}
    } else {
        if (d = "")
            d := "500"
        if (!RegExMatch(d, "^\d+(-\d+)?$")) {
            SetStatus("Delay must be a number or a range like 300-800 (ms).")
            return
        }
        step := {type: "delay", x: 0, y: 0, key: "", delay: d, x2: 0, y2: 0, hold: ""}
    }
    InsertStep(step)
return

AddFind:
    if (g_Recording || g_Playing || g_BoxPicking) {
        SetStatus("Stop recording, playback or box selection before editing steps.")
        return
    }
    Gui, Main:Submit, NoHide
    x := Round(EditX + 0)
    y := Round(EditY + 0)
    x2 := Round(EditX2 + 0)
    y2 := Round(EditY2 + 0)
    if (x2 <= x || y2 <= y) {
        SetStatus("Set a box first (Set Box) so kBot knows where to look for the color.")
        return
    }
    color := Trim(EditKey)
    color := RegExReplace(color, "i)^(#|0x)")
    StringUpper, color, color
    if (!RegExMatch(color, "^[0-9A-F]{6}$")) {
        SetStatus("Type the 6-digit hex color in the key field (or use Pick Pixel).")
        return
    }
    d := Trim(EditDelay)
    if (d = "")
        d := "3000"
    if (!RegExMatch(d, "^\d+(-\d+)?$")) {
        SetStatus("Delay must be a number or a range like 300-800 (ms).")
        return
    }
    step := {type: "find", x: x, y: y, key: color, delay: d, x2: x2, y2: y2, hold: ClickHoldFromUi()}
    InsertStep(step)
return

AddKey:
    if (g_Recording || g_Playing || g_BoxPicking) {
        SetStatus("Stop recording, playback or box selection before editing steps.")
        return
    }
    Gui, KeyDlg:Show, w250 h118, Keyboard input
return

KeyDlgOK:
    Gui, KeyDlg:Submit
    key := KeyChoice
    if (key = "") {
        SetStatus("Choose a key first.")
        return
    }
    GuiControlGet, dText, Main:, EditDelay
    d := Trim(dText)
    if (d = "")
        d := "0"
    if (!RegExMatch(d, "^\d+(-\d+)?$")) {
        SetStatus("Delay must be a number or a range like 300-800 (ms).")
        Gui, KeyDlg:Hide
        return
    }
    step := {type: "key", x: 0, y: 0, key: key, delay: d, x2: 0, y2: 0, hold: ""}
    InsertStep(step)
    Gui, KeyDlg:Hide
return

KeyDlgCancel:
KeyDlgClose:
KeyDlgEscape:
    Gui, KeyDlg:Hide
return

OnAdjustClick:
    Gui, Main:Submit, NoHide
    if (AdjustClick)
        GuiControl, Main:Enable, ClickStyle
    else
        GuiControl, Main:Disable, ClickStyle
return

OnInfiniteToggle:
    Gui, Main:Submit, NoHide
    if (InfiniteLoop)
        GuiControl, Main:Disable, Loops
    else
        GuiControl, Main:Enable, Loops
return

DeleteStep:
    if (g_Recording || g_Playing) {
        SetStatus("Stop recording or playback before editing steps.")
        return
    }
    n := g_Events.MaxIndex()
    if (n = "")
        n := 0
    if (g_Sel < 1 || g_Sel > n) {
        SetStatus("Select a step first.")
        return
    }
    g_Events.RemoveAt(g_Sel)
    n := g_Events.MaxIndex()
    if (n = "")
        n := 0
    if (g_Sel > n)
        g_Sel := n
    RefreshList()
    SetStatus("Step deleted.")
return

MoveStepUp:
    if (g_Recording || g_Playing) {
        SetStatus("Stop recording or playback before editing steps.")
        return
    }
    if (g_Sel < 2 || g_Sel > g_Events.MaxIndex()) {
        SetStatus("Select a step (not the first one) to move it up.")
        return
    }
    i := g_Sel
    tmp := g_Events[i - 1]
    g_Events[i - 1] := g_Events[i]
    g_Events[i] := tmp
    g_Sel := i - 1
    RefreshList()
    SetStatus("Step moved up.")
return

MoveStepDown:
    if (g_Recording || g_Playing) {
        SetStatus("Stop recording or playback before editing steps.")
        return
    }
    n := g_Events.MaxIndex()
    if (n = "")
        n := 0
    if (g_Sel < 1 || g_Sel >= n) {
        SetStatus("Select a step (not the last one) to move it down.")
        return
    }
    i := g_Sel
    tmp := g_Events[i + 1]
    g_Events[i + 1] := g_Events[i]
    g_Events[i] := tmp
    g_Sel := i + 1
    RefreshList()
    SetStatus("Step moved down.")
return

; ==========================================================
;  Save / Load / Clear
; ==========================================================
SaveMacro:
    n := g_Events.MaxIndex()
    if (n = "")
        n := 0
    if (n < 1) {
        SetStatus("Nothing to save. Record a macro first.")
        return
    }
    FormatTime, stamp,, yyyyMMdd-HHmmss
    defaultName := "macro-" . stamp . "." . MACRO_EXT
    if (g_CurrentFile != "") {
        SplitPath, g_CurrentFile, curName
        defaultName := curName
    }
    FileSelectFile, path, S, %defaultName%, Save Macro As, Macro files (*.%MACRO_EXT%)
    if (path = "")
        return
    StringRight, ext, path, % StrLen(MACRO_EXT) + 1
    if (ext != "." . MACRO_EXT)
        path .= "." . MACRO_EXT

    content := "; kBot macro`r`n; format: type|x|y|key|delay|x2|y2 (delay may be min-max)`r`n; saved " . stamp . "`r`n"
    Loop, % n {
        e := g_Events[A_Index]
        content .= e.type . "|" . e.x . "|" . e.y . "|" . e.key . "|" . e.delay . "|" . e.x2 . "|" . e.y2 . "|" . e.hold . "`r`n"
    }
    FileDelete, %path%
    FileAppend, %content%, %path%, UTF-8
    g_CurrentFile := path
    SetStatus("Saved " . n . " step(s) to " . path)
    AddRecent(path)
    RefreshSidebar()
return

; ==========================================================
;  Sidebar (recent + scripts/macros)
; ==========================================================
SideRefresh:
    RefreshSidebar()
return

SideClearRecent:
    FileDelete, %g_RecentFile%
    g_SideEntries := []
    GuiControl, Main:, SideList, |
    SetStatus("Sidebar cleared. Press Refresh to rescan.")
return

OnSideSelect:
    if (A_GuiEvent != "DoubleClick")
        return
    GuiControlGet, hSide, Main:Hwnd, SideList
    SendMessage, 0x188, 0, 0, , ahk_id %hSide%   ; LB_GETCURSEL
    idx := ErrorLevel
    if (idx < 0)
        return
    en := g_SideEntries[idx + 1]
    if (!IsObject(en))
        return
    p := en.path
    if (en.kind = "script") {
        Run, "%A_AhkPath%" "%p%", % A_ScriptDir
        SetStatus("Launched: " . p)
    } else {
        LoadMacroFile(p)
    }
return

LoadMacro:
    if (g_Recording) {
        SetStatus("Stop recording first (F9).")
        return
    }
    if (g_Playing) {
        SetStatus("Stop playback first (F11).")
        return
    }
    FileSelectFile, path, 3, , Open Macro, Macro files (*.%MACRO_EXT%;*.kmr)
    if (path = "")
        return
    LoadMacroFile(path)
return

ClearEvents:
    if (g_Recording || g_Playing) {
        SetStatus("Stop recording or playback first.")
        return
    }
    g_Events := []
    g_Sel := 0
    g_CurrentFile := ""
    RefreshList()
    SetStatus("Cleared.")
return

; ==========================================================
;  Functions
; ==========================================================
RefreshList() {
    global g_Events, g_Sel, g_TypeLabels
    Gui, Main:Default
    Gui, Main:ListView, StepList
    LV_Delete()
    n := g_Events.MaxIndex()
    if (n = "")
        n := 0
    Loop, % n {
        e := g_Events[A_Index]
        delayText := e.delay
        if (!InStr(delayText, "-"))
            delayText := "+" . delayText
        LV_Add("", A_Index, delayText . " ms", g_TypeLabels[e.type], DetailsText(e))
    }
    if (g_Sel > n)
        g_Sel := n
    if (g_Sel >= 1) {
        LV_Modify(g_Sel, "Select Vis")
        LoadStepToEditor(g_Sel)
    }
}

DetailsText(e) {
    if (e.type = "move")
        return "(" . e.x . ", " . e.y . ")"
    if (e.type = "mdown" || e.type = "mup")
        return e.key . " (" . e.x . ", " . e.y . ")"
    if (e.type = "click") {
        if (e.x2 > e.x && e.y2 > e.y)
            t := e.key . " in box (" . e.x . ", " . e.y . ")-(" . e.x2 . ", " . e.y2 . ")"
        else
            t := e.key . " (" . e.x . ", " . e.y . ")"
        if (e.hold != "")
            t .= "  hold " . e.hold . " ms"
        return t
    }
    if (e.type = "wheelup" || e.type = "wheeldown")
        return "(" . e.x . ", " . e.y . ")"
    if (e.type = "keydown" || e.type = "keyup" || e.type = "key")
        return e.key
    if (e.type = "pixel")
        return "#" . e.key . " @ (" . e.x . ", " . e.y . ")  wait up to " . e.delay . " ms"
    if (e.type = "find")
        return "#" . e.key . " in (" . e.x . ", " . e.y . ")-(" . e.x2 . ", " . e.y2 . ")"
    if (e.type = "delay")
        return "pause"
    if (e.type = "text") {
        t := e.key
        if (StrLen(t) > 60)
            t := SubStr(t, 1, 60) . "..."
        return """" . t . """"
    }
    return ""
}

LoadStepToEditor(idx) {
    global g_Events, g_Sel, g_LoadedSel, g_ClickStyles, g_Playing
    if (idx < 1 || idx > g_Events.MaxIndex())
        return
    g_Sel := idx
    g_LoadedSel := idx
    e := g_Events[idx]
    v := e.type
    GuiControl, Main:ChooseString, EditType, %v%
    v := e.delay
    GuiControl, Main:, EditDelay, %v%
    v := e.x
    GuiControl, Main:, EditX, %v%
    v := e.y
    GuiControl, Main:, EditY, %v%
    v := e.x2
    GuiControl, Main:, EditX2, %v%
    v := e.y2
    GuiControl, Main:, EditY2, %v%
    v := e.key
    GuiControl, Main:, EditKey, %v%
    v := e.hold
    GuiControlGet, hChk, Main:Hwnd, AdjustClick
    if (v != "") {
        SendMessage, 0xF1, 1, 0, , ahk_id %hChk%
        GuiControl, Main:Enable, ClickStyle
        styleLabel := ""
        for _, cs in g_ClickStyles {
            if (cs.range = v) {
                styleLabel := cs.label
                break
            }
        }
        if (styleLabel != "")
            GuiControl, Main:ChooseString, ClickStyle, %styleLabel%
    } else {
        SendMessage, 0xF1, 0, 0, , ahk_id %hChk%
        GuiControl, Main:Disable, ClickStyle
    }
    if (!g_Playing)
        SetStatus("Editing step #" . idx . " (" . e.type . ").")
}

RegisterKeyHooks(enable) {
    global KEY_LIST
    for _, k in KEY_LIST {
        if (enable) {
            Hotkey, % "~*" . k, OnKeyDown, On
            Hotkey, % "~*" . k . " Up", OnKeyUp, On
        } else {
            Hotkey, % "~*" . k, OnKeyDown, Off
            Hotkey, % "~*" . k . " Up", OnKeyUp, Off
        }
    }
}

RecordKey(state) {
    global g_Recording, g_KeysDown
    if (!g_Recording)
        return
    hk := A_ThisHotkey
    key := RegExReplace(hk, "i)^[~*$#!^+<>]+", "")
    key := RegExReplace(key, "i)\s+Up$", "")
    if (key = "")
        return
    if (state = "down") {
        if (g_KeysDown.HasKey(key))
            return
        g_KeysDown[key] := true
    } else {
        g_KeysDown.Delete(key)
    }
    AddEvent("key" . state, 0, 0, key)
}

RecordMouse(type, btn) {
    global g_Recording, g_MouseDown
    if (!g_Recording)
        return
    MouseGetPos, mx, my
    if (MouseOverGui(mx, my))
        return
    if (type = "mdown") {
        if (g_MouseDown.HasKey(btn))
            return
        g_MouseDown[btn] := true
    } else {
        if (!g_MouseDown.HasKey(btn))
            return
        g_MouseDown.Delete(btn)
    }
    AddEvent(type, mx, my, btn)
}

RecordWheel(type) {
    global g_Recording
    if (!g_Recording)
        return
    MouseGetPos, mx, my
    if (MouseOverGui(mx, my))
        return
    AddEvent(type, mx, my, "")
}

FlushHeldInput() {
    global g_KeysDown, g_MouseDown
    for key, _ in g_KeysDown
        AddEvent("keyup", 0, 0, key)
    g_KeysDown := {}
    if (g_MouseDown.MaxIndex() != "") {
        MouseGetPos, mx, my
        for btn, _ in g_MouseDown
            AddEvent("mup", mx, my, btn)
    }
    g_MouseDown := {}
}

AddEvent(type, x, y, key) {
    global g_Events, g_LastTick, g_LogDirty
    now := A_TickCount
    delay := now - g_LastTick
    g_LastTick := now
    g_Events.Push({type: type, x: x, y: y, key: key, delay: delay, x2: 0, y2: 0, hold: ""})
    g_LogDirty := true
}

PlayEvent(e) {
    global g_JitterPx, g_DownJX, g_DownJY
    if (e.type = "move") {
        mx := e.x
        my := e.y
        MouseMove, %mx%, %my%, 0
    } else if (e.type = "mdown") {
        btn := e.key
        g_DownJX := 0
        g_DownJY := 0
        if (g_JitterPx > 0) {
            lo := -g_JitterPx
            Random, g_DownJX, %lo%, %g_JitterPx%
            Random, g_DownJY, %lo%, %g_JitterPx%
        }
        mx := e.x + g_DownJX
        my := e.y + g_DownJY
        HumanMove(mx, my)
        MouseClick, %btn%, %mx%, %my%, 1, 0, D
    } else if (e.type = "mup") {
        btn := e.key
        mx := e.x + g_DownJX
        my := e.y + g_DownJY
        MouseGetPos, curx, cury
        ddx := mx - curx
        ddy := my - cury
        if (Sqrt(ddx * ddx + ddy * ddy) > 3)
            HumanMove(mx, my, 1.6)   ; drag: slower, humanlike path while held
        MouseClick, %btn%, %mx%, %my%, 1, 0, U
        g_DownJX := 0
        g_DownJY := 0
    } else if (e.type = "wheelup") {
        mx := e.x
        my := e.y
        MouseMove, %mx%, %my%, 0
        Send, {WheelUp}
    } else if (e.type = "wheeldown") {
        mx := e.x
        my := e.y
        MouseMove, %mx%, %my%, 0
        Send, {WheelDown}
    } else if (e.type = "keydown") {
        SendKey(e.key, "down")
    } else if (e.type = "keyup") {
        SendKey(e.key, "up")
    } else if (e.type = "click") {
        tx := e.x
        ty := e.y
        if (e.x2 > e.x && e.y2 > e.y) {
            Random, tx, % e.x, % e.x2
            Random, ty, % e.y, % e.y2
        } else if (g_JitterPx > 0) {
            lo := -g_JitterPx
            Random, ox, %lo%, %g_JitterPx%
            Random, oy, %lo%, %g_JitterPx%
            tx += ox
            ty += oy
        }
        btn := e.key
        if (btn = "")
            btn := "left"
        HumanMove(tx, ty)
        MouseClick, %btn%, %tx%, %ty%, 1, 0, D
        holdSpec := e.hold
        if (holdSpec != "") {
            holdMs := RandomDelayMs(holdSpec)
            if (holdMs > 0)
                Sleep, %holdMs%
        }
        MouseClick, %btn%, %tx%, %ty%, 1, 0, U
    } else if (e.type = "pixel") {
        WaitForPixel(e)
    } else if (e.type = "find") {
        FindAndClick(e)
    } else if (e.type = "key") {
        k := e.key
        Send, %k%
    } else if (e.type = "text") {
        txt := e.key
        Send, {Text}%txt%
    }
}

WaitForPixel(e) {
    global g_Abort
    target := e.key
    timeout := RandomDelayMs(e.delay)
    if (timeout <= 0)
        timeout := 5000
    start := A_TickCount
    if (e.x2 > e.x && e.y2 > e.y) {
        ; search the whole box for the color
        colNum := HexToInt(target)
        while (!g_Abort) {
            PixelSearch, fx, fy, % e.x, % e.y, % e.x2, % e.y2, %colNum%, 16, Fast RGB
            if (!ErrorLevel)
                return true
            if (A_TickCount - start >= timeout)
                return false
            Sleep, 50
        }
        return false
    }
    while (!g_Abort) {
        PixelGetColor, pc, % e.x, % e.y, RGB
        if (SubStr(pc, 3) = target)
            return true
        if (A_TickCount - start >= timeout)
            return false
        Sleep, 50
    }
    return false
}

FindAndClick(e) {
    global g_Abort
    target := e.key
    if (!RegExMatch(target, "^[0-9A-Fa-f]{6}$"))
        return
    StringUpper, target, target
    timeout := RandomDelayMs(e.delay)
    if (timeout <= 0)
        timeout := 3000
    x1 := e.x
    y1 := e.y
    x2v := e.x2
    y2v := e.y2
    if (x2v <= x1 || y2v <= y1)
        return
    start := A_TickCount
    colNum := HexToInt(target)
    while (!g_Abort && A_TickCount - start <= timeout) {
        PixelSearch, fx, fy, %x1%, %y1%, %x2v%, %y2v%, %colNum%, 16, Fast RGB
        if (!ErrorLevel) {
            HumanMove(fx, fy)
            MouseClick, left, %fx%, %fy%, 1, 0, D
            holdSpec := e.hold
            if (holdSpec != "") {
                holdMs := RandomDelayMs(holdSpec)
                if (holdMs > 0)
                    Sleep, %holdMs%
            }
            MouseClick, left, %fx%, %fy%, 1, 0, U
            return
        }
        Sleep, 100
    }
}

SendKey(key, state) {
    global g_KeySendMap
    name := key
    if (g_KeySendMap.HasKey(key))
        name := g_KeySendMap[key]
    txt := "{" . name . " " . state . "}"
    Send, %txt%
}

MouseOverGui(x, y) {
    global g_GuiHwnd
    if (!g_GuiHwnd)
        return false
    WinGetPos, gx, gy, gw, gh, ahk_id %g_GuiHwnd%
    if (ErrorLevel || gw = "" || gw <= 0)
        return false
    return (x >= gx && x < gx + gw && y >= gy && y < gy + gh)
}

SetStatus(msg) {
    GuiControl, Main:, StatusText, %msg%
}

LoadMacroFile(path) {
    global g_Events, g_Sel, g_CurrentFile, g_TypeLabels
    g_Events := []
    skipped := 0
    Loop, Read, %path%
    {
        line := Trim(A_LoopReadLine)
        if (line = "" || SubStr(line, 1, 1) = ";")
            continue
        if (!RegExMatch(line, "i)^([a-z]+)\|(-?\d+)\|(-?\d+)\|([^|]*)\|(\d+(?:-\d+)?)(?:\|(-?\d+)\|(-?\d+))?(?:\|([^|]*))?$", m)) {
            skipped++
            continue
        }
        typ := m1
        StringLower, typ, typ
        if (!g_TypeLabels.HasKey(typ)) {
            skipped++
            continue
        }
        g_Events.Push({type: typ, x: m2 + 0, y: m3 + 0, key: m4, delay: m5, x2: m6 + 0, y2: m7 + 0, hold: m8})
    }
    g_CurrentFile := path
    g_Sel := 0
    RefreshList()
    n := g_Events.MaxIndex()
    if (n = "")
        n := 0
    msg := "Loaded " . n . " step(s) from " . path
    if (skipped > 0)
        msg .= " (" . skipped . " bad line(s) skipped)"
    SetStatus(msg)
    AddRecent(path)
    RefreshSidebar()
}

LoadRecent() {
    global g_RecentFile
    recent := []
    if FileExist(g_RecentFile) {
        Loop, Read, %g_RecentFile%
        {
            line := Trim(A_LoopReadLine)
            if (line != "")
                recent.Push(line)
        }
    }
    return recent
}

SaveRecent(list) {
    global g_RecentFile
    txt := ""
    n := list.MaxIndex()
    if (n = "")
        n := 0
    Loop, %n% {
        txt .= list[A_Index] . "`r`n"
    }
    FileDelete, %g_RecentFile%
    FileAppend, %txt%, %g_RecentFile%, UTF-8
}

AddRecent(path) {
    recent := LoadRecent()
    newList := [path]
    n := recent.MaxIndex()
    if (n = "")
        n := 0
    Loop, %n% {
        r := recent[A_Index]
        if (r = path)
            continue
        newList.Push(r)
        if (newList.MaxIndex() >= 10)
            break
    }
    SaveRecent(newList)
}

RefreshSidebar() {
    global g_SideEntries
    g_SideEntries := []
    seen := {}
    txt := ""

    ; recently used first
    recent := LoadRecent()
    kept := []
    n := recent.MaxIndex()
    if (n = "")
        n := 0
    Loop, %n% {
        p := recent[A_Index]
        if (!FileExist(p))
            continue
        kept.Push(p)
        pl := p
        StringLower, pl, pl
        if (seen.HasKey(pl))
            continue
        seen[pl] := true
        SplitPath, p, fn
        g_SideEntries.Push({label: "[R] " . fn, path: p, kind: "macro"})
    }
    SaveRecent(kept)

    ; everything under the kBot folder
    extList := ["kbot", "kmr", "ahk"]
    for _, ext in extList {
        Loop, Files, %A_ScriptDir%\*.%ext%, R
        {
            fp := A_LoopFileFullPath
            if (fp = A_ScriptFullPath)
                continue
            fl := fp
            StringLower, fl, fl
            if (seen.HasKey(fl))
                continue
            seen[fl] := true
            rel := SubStr(fp, StrLen(A_ScriptDir) + 2)
            kind := "macro"
            if (ext = "ahk")
                kind := "script"
            g_SideEntries.Push({label: rel, path: fp, kind: kind})
        }
    }

    ; Populate one item at a time: a single huge pipe-delimited string
    ; silently fails in AHK v1's GuiControl.
    GuiControl, Main:, SideList, |
    for _, en in g_SideEntries
        GuiControl, Main:, SideList, % en.label
}

SetEditCueBanner(hWnd, text) {
    DllCall("user32\SendMessageW", "Ptr", hWnd, "UInt", 0x1501, "Ptr", 1, "WStr", text)
}

HideLVHeader() {
    GuiControlGet, hLV, Main:Hwnd, StepList
    if (!hLV)
        return
    hHdr := DllCall("SendMessage", "Ptr", hLV, "UInt", 0x101F, "Ptr", 0, "Ptr", 0, "Ptr")
    if (hHdr)
        DllCall("ShowWindow", "Ptr", hHdr, "Int", 0)
}

Bgr(rgb) {
    return ((rgb & 0xFF) << 16) | (rgb & 0xFF00) | ((rgb >> 16) & 0xFF)
}

ParseStep(typRaw, dRaw, xRaw, yRaw, x2Raw, y2Raw, keyRaw, ByRef step) {
    global g_TypeLabels
    typ := Trim(typRaw)
    StringLower, typ, typ
    if (!g_TypeLabels.HasKey(typ)) {
        SetStatus("Unknown type. Use: click, move, mdown, mup, wheelup, wheeldown, keydown, keyup, pixel, delay or text.")
        return false
    }
    d := Trim(dRaw)
    if (d = "")
        d := "0"
    if (!RegExMatch(d, "^\d+(-\d+)?$")) {
        SetStatus("Delay must be a number or a range like 300-800 (ms).")
        return false
    }
    x := Round(xRaw + 0)
    y := Round(yRaw + 0)
    x2 := Round(x2Raw + 0)
    y2 := Round(y2Raw + 0)
    if (x2 > 0 || y2 > 0) {
        if (x2 < x) {
            t := x
            x := x2
            x2 := t
        }
        if (y2 < y) {
            t := y
            y := y2
            y2 := t
        }
    }
    key := Trim(keyRaw)
    if (typ = "pixel" || typ = "find") {
        key := RegExReplace(key, "i)^(#|0x)")
        StringUpper, key, key
        if (!RegExMatch(key, "^[0-9A-F]{6}$")) {
            SetStatus("Pixel color must be 6 hex digits, e.g. E53935.")
            return false
        }
    }
    if (typ = "click") {
        if (key = "")
            key := "left"
        StringLower, key, key
        if (key != "left" && key != "right" && key != "middle") {
            SetStatus("Click button must be left, right or middle.")
            return false
        }
    }
    hold := ""
    if (typ = "click")
        hold := ClickHoldFromUi()
    step := {type: typ, x: x, y: y, key: key, delay: d, x2: x2, y2: y2, hold: hold}
    return true
}

HumanMove(tx, ty, slowFactor := 1) {
    MouseGetPos, sx, sy
    dx := tx - sx
    dy := ty - sy
    dist := Sqrt(dx * dx + dy * dy)
    if (dist < 3) {
        MouseMove, %tx%, %ty%, 0
        return
    }
    Random, dur, 120, 320
    dur += Round(dist * 0.4)
    dur := Round(dur * slowFactor)
    Random, bend, -30, 30
    nx := -dy / dist
    ny := dx / dist
    c1x := sx + dx * 0.33 + nx * bend
    c1y := sy + dy * 0.33 + ny * bend
    c2x := sx + dx * 0.66 + nx * bend * 0.5
    c2y := sy + dy * 0.66 + ny * bend * 0.5
    steps := Round(dur / 12)
    if (steps < 8)
        steps := 8
    Loop, %steps% {
        t := A_Index / steps
        if (t < 0.5)
            e := 2 * t * t
        else
            e := 1 - (-2 * t + 2) * (-2 * t + 2) / 2
        m := 1 - e
        px := m*m*m*sx + 3*m*m*e*c1x + 3*m*e*e*c2x + e*e*e*tx
        py := m*m*m*sy + 3*m*m*e*c1y + 3*m*e*e*c2y + e*e*e*ty
        MouseMove, % Round(px), % Round(py), 0
        Sleep, 10
    }
    MouseMove, %tx%, %ty%, 0
}

OpenStepDialog() {
    global g_Events, g_Sel, g_DlgRndOn
    n := g_Events.MaxIndex()
    if (n = "")
        n := 0
    if (g_Sel < 1 || g_Sel > n)
        return
    e := g_Events[g_Sel]
    info := "Step #" . g_Sel . "  (" . e.type . ")"
    GuiControl, Dlg:, DlgInfo, %info%
    GuiControl, Dlg:, DlgX, % (e.x + 0)
    GuiControl, Dlg:, DlgY, % (e.y + 0)
    GuiControl, Dlg:, DlgX2, % (e.x2 + 0)
    GuiControl, Dlg:, DlgY2, % (e.y2 + 0)
    base := e.delay
    extra := 0
    pos := InStr(base, "-")
    if (pos) {
        extra := (SubStr(base, pos + 1) + 0) - (SubStr(base, 1, pos - 1) + 0)
        base := SubStr(base, 1, pos - 1)
    }
    GuiControl, Dlg:, DlgWait, % (base + 0)
    GuiControl, Dlg:, DlgRndMax, % extra
    g_DlgRndOn := (extra > 0)
    UpdateRndBtn()
    GuiControl, Dlg:ChooseString, DlgType, % e.type
    UpdateDlgFields(e.type)
    Gui, Dlg:Show, w320 h190, Edit step
}

UpdateDlgFields(typ) {
    if (typ = "delay") {
        GuiControl, Dlg:Hide, DlgXLabel
        GuiControl, Dlg:Hide, DlgX
        GuiControl, Dlg:Hide, DlgYLabel
        GuiControl, Dlg:Hide, DlgY
        GuiControl, Dlg:Hide, DlgX2Label
        GuiControl, Dlg:Hide, DlgX2
        GuiControl, Dlg:Hide, DlgY2Label
        GuiControl, Dlg:Hide, DlgY2
    } else {
        GuiControl, Dlg:Show, DlgXLabel
        GuiControl, Dlg:Show, DlgX
        GuiControl, Dlg:Show, DlgYLabel
        GuiControl, Dlg:Show, DlgY
        GuiControl, Dlg:Show, DlgX2Label
        GuiControl, Dlg:Show, DlgX2
        GuiControl, Dlg:Show, DlgY2Label
        GuiControl, Dlg:Show, DlgY2
    }
    if (typ = "click") {
        GuiControl, Dlg:Hide, DlgWaitLabel
        GuiControl, Dlg:Hide, DlgWait
        GuiControl, Dlg:Hide, DlgRndBtn
        GuiControl, Dlg:Hide, DlgRndMax
        GuiControl, Dlg:Hide, DlgMsLabel
    } else {
        GuiControl, Dlg:Show, DlgWaitLabel
        GuiControl, Dlg:Show, DlgWait
        GuiControl, Dlg:Show, DlgRndBtn
        GuiControl, Dlg:Show, DlgRndMax
        GuiControl, Dlg:Show, DlgMsLabel
    }
}

InsertStep(step) {
    global g_Events, g_Sel
    n := g_Events.MaxIndex()
    if (n = "")
        n := 0
    if (g_Sel >= 1 && g_Sel <= n) {
        g_Events.InsertAt(g_Sel + 1, step)
        g_Sel += 1
    } else {
        g_Events.Push(step)
        g_Sel := g_Events.MaxIndex()
    }
    RefreshList()
    SetStatus("Step added at #" . g_Sel . ".")
}



ClickHoldFromUi() {
    global g_ClickStyles
    GuiControlGet, adjOn, Main:, AdjustClick
    if (!adjOn)
        return ""
    GuiControlGet, styleText, Main:, ClickStyle
    hold := ""
    for _, cs in g_ClickStyles {
        if (cs.label = styleText) {
            hold := cs.range
            break
        }
    }
    return hold
}

FormatMs(ms) {
    ms := Round(ms)
    if (ms < 0)
        ms := 0
    h := ms // 3600000
    ms -= h * 3600000
    m := ms // 60000
    ms -= m * 60000
    s := ms // 1000
    ms -= s * 1000
    return PadNum(h, 2) . ":" . PadNum(m, 2) . ":" . PadNum(s, 2) . ":" . PadNum(ms, 3)
}

PadNum(n, width) {
    s := n . ""
    while (StrLen(s) < width)
        s := "0" . s
    return s
}

HexToInt(s) {
    n := 0
    Loop, Parse, s
    {
        d := InStr("0123456789ABCDEF", A_LoopField) - 1
        if (d < 0)
            d := 0
        n := n * 16 + d
    }
    return n
}

RandomDelayMs(spec) {
    s := Trim(spec . "")
    if (s = "")
        return 0
    pos := InStr(s, "-")
    if (pos) {
        lo := SubStr(s, 1, pos - 1) + 0
        hi := SubStr(s, pos + 1) + 0
        if (hi < lo) {
            t := lo
            lo := hi
            hi := t
        }
        Random, r, %lo%, %hi%
        return r
    }
    return s + 0
}

; ==========================================================
;  Dark theme message handlers
; ==========================================================
OnCtlColorStatic(wParam, lParam, msg, hwnd) {
    global C_BG, C_TEXT, C_RED, g_BrushBg, g_BrushRed, g_StaticBg, g_StaticFg
    bg := C_BG
    fg := C_TEXT
    if (g_StaticBg.HasKey(lParam))
        bg := g_StaticBg[lParam]
    if (g_StaticFg.HasKey(lParam))
        fg := g_StaticFg[lParam]
    DllCall("SetTextColor", "Ptr", wParam, "UInt", Bgr(fg))
    DllCall("SetBkColor", "Ptr", wParam, "UInt", Bgr(bg))
    if (bg = C_RED)
        return g_BrushRed
    return g_BrushBg
}

OnCtlColorEdit(wParam, lParam, msg, hwnd) {
    global C_FIELD, C_TEXT, g_BrushField
    DllCall("SetTextColor", "Ptr", wParam, "UInt", Bgr(C_TEXT))
    DllCall("SetBkColor", "Ptr", wParam, "UInt", Bgr(C_FIELD))
    return g_BrushField
}

OnCtlColorBtn(wParam, lParam, msg, hwnd) {
    global C_PANEL, C_TEXT, C_RED, C_BG, g_BrushPanel, g_BrushRed, g_BrushBg, g_HwndRecordBtn
    style := DllCall("GetWindowLong", "Ptr", lParam, "Int", -16, "UInt")
    typ := style & 0xF
    if (typ != 0 && typ != 1) {   ; checkbox / radio: draw on window background
        DllCall("SetTextColor", "Ptr", wParam, "UInt", Bgr(C_TEXT))
        DllCall("SetBkColor", "Ptr", wParam, "UInt", Bgr(C_BG))
        return g_BrushBg
    }
    if (lParam = g_HwndRecordBtn) {
        DllCall("SetTextColor", "Ptr", wParam, "UInt", Bgr(0xFFFFFF))
        DllCall("SetBkColor", "Ptr", wParam, "UInt", Bgr(C_RED))
        return g_BrushRed
    }
    DllCall("SetTextColor", "Ptr", wParam, "UInt", Bgr(C_TEXT))
    DllCall("SetBkColor", "Ptr", wParam, "UInt", Bgr(C_PANEL))
    return g_BrushPanel
}

OnCtlColorListbox(wParam, lParam, msg, hwnd) {
    global C_FIELD, C_TEXT, g_BrushField
    DllCall("SetTextColor", "Ptr", wParam, "UInt", Bgr(C_TEXT))
    DllCall("SetBkColor", "Ptr", wParam, "UInt", Bgr(C_FIELD))
    return g_BrushField
}

; ==========================================================
;  Owner-drawn buttons (flat, rounded, dark theme)
; ==========================================================
