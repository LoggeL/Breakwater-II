@echo off
setlocal
cd /d "%~dp0"
call "C:\Program Files (x86)\Microsoft Visual Studio\2019\BuildTools\VC\Auxiliary\Build\vcvars64.bat" >nul
if errorlevel 1 exit /b 2
if not exist build mkdir build
rc /nologo /fo build\Flottenraum.res Flottenraum.rc
if errorlevel 1 exit /b 3
cvtres /nologo /machine:x64 /out:build\Hull10.obj build\Flottenraum.res
if errorlevel 1 exit /b 4
cl /nologo /std:c++17 /EHsc /utf-8 /O2 /MT /Fobuild\Flottenraum.obj /Febuild\Flottenraum.exe Flottenraum.cpp build\Hull10.obj user32.lib shell32.lib /link /SUBSYSTEM:WINDOWS
exit /b %errorlevel%
