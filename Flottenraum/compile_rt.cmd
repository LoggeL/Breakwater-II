@echo off
setlocal
cd /d "%~dp0"
set "CUDA_PATH=C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v12.4"
set "NVCC=%CUDA_PATH%\bin\nvcc.exe"
set "PATH=%CUDA_PATH%\bin;%PATH%"
if not defined BW_OPTIX set "BW_OPTIX=C:\ProgramData\NVIDIA Corporation\OptiX SDK 7.4.0\include"
if not exist "%BW_OPTIX%\optix.h" exit /b 4
call "C:\Program Files (x86)\Microsoft Visual Studio\2019\BuildTools\VC\Auxiliary\Build\vcvars64.bat" >nul
if errorlevel 1 exit /b 2
if not exist build mkdir build
call launcher10.cmd
if errorlevel 1 exit /b 6
set "FLAGS=-O3 -std=c++17 --use_fast_math -lineinfo -Xcompiler=/EHsc -Xcompiler=/utf-8"
"%NVCC%" %FLAGS% -I"%BW_OPTIX%" -arch=compute_86 -ptx trace10\Walk.cu -o build\Walk.ptx
if errorlevel 1 exit /b 5
cl /nologo /std:c++17 /EHsc /utf-8 /O2 /MT /c viewer10.cpp /Fobuild\viewer10rt.obj
if errorlevel 1 exit /b 3
"%NVCC%" %FLAGS% -arch=sm_86 -DBW_RT10 -I"%BW_OPTIX%" renderer10.cu build\viewer10rt.obj build\Hull10.obj -o build\BreakwaterRTX.exe user32.lib gdi32.lib cfgmgr32.lib advapi32.lib
exit /b %errorlevel%

