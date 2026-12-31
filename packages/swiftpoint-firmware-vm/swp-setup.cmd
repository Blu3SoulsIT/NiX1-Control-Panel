@echo off
rem Runs once at first logon of the base-image install (see autounattend.xml).
rem Installs the X1 Control Panel, tunes Windows for short throwaway sessions,
rem then reports success on COM1 and shuts down.

set "SRC=%~d0\"

copy /y "%SRC%X1Setup.exe" "%TEMP%\X1Setup.exe"
start "" /wait "%TEMP%\X1Setup.exe" @installerArgs@

rem Sessions run on a discarded overlay, so updates would only waste time.
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" /v NoAutoUpdate /t REG_DWORD /d 1 /f

rem No sleep or blank screen in the middle of a flash.
powercfg /hibernate off
powercfg /change monitor-timeout-ac 0
powercfg /change standby-timeout-ac 0

rem Tell the launcher on the host that the base image is complete.
mode COM1 BAUD=115200 PARITY=n DATA=8 STOP=1
echo SWP_READY>COM1

shutdown /s /t 5