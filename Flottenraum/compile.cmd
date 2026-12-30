@echo off
setlocal
cd /d "%~dp0"
set "CUDA_PATH=C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v12.4"
set "NVCC=%CUDA_PATH%\bin\nvcc.exe"
set "PATH=%CUDA_PATH%\bin;%PATH%"
call "C:\Program Files (x86)\Microsoft Visual Studio\2019\BuildTools\VC\Auxiliary\Build\vcvars64.bat" >nul
if errorlevel 1 exit /b 2
if not exist build mkdir build
call launcher10.cmd
if errorlevel 1 exit /b 6
set "FLAGS=-O3 -std=c++17 -arch=sm_86 --use_fast_math -lineinfo -Xcompiler=/EHsc -Xcompiler=/utf-8"
if "%1"=="bench" (
 "%NVCC%" %FLAGS% flowtest\bench.cu -o build\bench.exe
) else (
 cl /nologo /std:c++17 /EHsc /utf-8 /O2 /MT /c viewer10.cpp /Fobuild\viewer10.obj
 if errorlevel 1 exit /b 3
 "%NVCC%" %FLAGS% renderer10.cu build\viewer10.obj build\Hull10.obj -o build\BreakwaterGPU.exe user32.lib gdi32.lib
)
exit /b %errorlevel%
