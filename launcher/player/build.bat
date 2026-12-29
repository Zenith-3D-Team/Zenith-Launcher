@echo off
rem Builds launcher\player\bin\Zenith-Launcher-Player.exe, the launcher's video player, with MSVC.
rem   build.bat <folder>   the folder has the NuGet package Microsoft.Web.WebView2 1.0.4402.50 unpacked
rem   build.bat box        a stand-in without WebView2, bin\box\Zenith-Launcher-Player.exe, for tests; never shipped
rem It needs no library beside it: the C runtime and WebView2's loader are linked in. MSVC is found by the belt
rem library's build.bat.
setlocal EnableExtensions
cd /d "%~dp0"
if "%~1"=="" (echo give the folder of the WebView2 package, or "box" & exit /b 1)

set "VCVARS="
set "BUILD_BAT_SHOW_MSVC=1"
for /f "usebackq tokens=1,* delims= " %%a in (`call "..\..\client\native\belt_sim\build.bat"`) do if "%%a"=="vcvars:" set "VCVARS=%%b"
set "BUILD_BAT_SHOW_MSVC="
if not defined VCVARS (echo MSVC not found: install Visual Studio with C++ build tools & exit /b 1)

set "OUT=bin"
set "VIEW=view_webview2.cpp"
set "SDK="
set "LIBS="
if /i "%~1"=="box" goto box
if not exist "%~f1\build\native\include\WebView2.h" (echo no WebView2 package in %~1 & exit /b 1)
set "SDK=/I"%~f1\build\native\include""
set "LIBS="%~f1\build\native\x64\WebView2LoaderStatic.lib""
goto build
:box
set "OUT=bin\box"
set "VIEW=view_box.cpp"
:build
call "%VCVARS%" >nul
if errorlevel 1 (echo vcvars64.bat failed & exit /b 1)
if not exist "%OUT%" mkdir "%OUT%"
if not exist "obj" mkdir "obj"
cl /nologo /std:c++17 /EHsc /O1 /MT /W4 /WX /utf-8 /guard:cf /DUNICODE /D_UNICODE /DNDEBUG /DWIN32_LEAN_AND_MEAN /DNOMINMAX /D_WIN32_WINNT=0x0A00 ^
 %SDK% /Fo"obj\\" /Fe"%OUT%\Zenith-Launcher-Player.exe" player.cpp %VIEW% ^
 /link /SUBSYSTEM:WINDOWS /DYNAMICBASE /NXCOMPAT /guard:cf /Brepro /INCREMENTAL:NO /OPT:REF /OPT:ICF /MANIFEST:EMBED ^
 %LIBS% user32.lib gdi32.lib shell32.lib shlwapi.lib ole32.lib oleaut32.lib advapi32.lib version.lib urlmon.lib
if errorlevel 1 exit /b 1
if /i not "%~1"=="box" copy /y "%~f1\LICENSE.txt" "bin\WEBVIEW2-LICENCE.txt" >nul
exit /b %errorlevel%
