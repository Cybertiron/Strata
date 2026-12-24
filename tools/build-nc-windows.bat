@echo off
rem Build the NemoChonk "nc" engine (engine\src\nemochonk -> strata-nemochonk.exe, loads GGUF directly) on Windows.
rem Usage:   tools\build-nc-windows.bat [out-dir]          (default: build-nemochonk next to this repo's root)
rem Env:     CUDA_PATH     (default: newest CUDA in Program Files)
rem          NC_CUDA_ARCH  (default 86 = RTX 30xx; 89 = 40xx, 120a = 50xx; "all" = upstream multi-SM default)
setlocal
set "ROOT=%~dp0.."
for %%R in ("%ROOT%") do set "ROOT=%%~fR"
set "OUT=%~f1"
if "%~1"=="" set "OUT=%ROOT%\build-nemochonk"
if "%NC_CUDA_ARCH%"=="" set "NC_CUDA_ARCH=86"

set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
set "VSDIR="
if exist "%VSWHERE%" for /f "usebackq delims=" %%V in (`"%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VSDIR=%%V"
if "%VSDIR%"=="" ( echo Visual Studio C++ build tools not found & exit /b 1 )
call "%VSDIR%\VC\Auxiliary\Build\vcvars64.bat" >nul || exit /b 1

if "%CUDA_PATH%"=="" for /d %%C in ("%ProgramFiles%\NVIDIA GPU Computing Toolkit\CUDA\v*") do set "CUDA_PATH=%%~fC"
if not exist "%CUDA_PATH%\bin\nvcc.exe" ( echo CUDA toolkit not found - set CUDA_PATH & exit /b 1 )
set "PATH=%CUDA_PATH%\bin;%PATH%"

set "ARCHFLAG=-DCMAKE_CUDA_ARCHITECTURES=%NC_CUDA_ARCH%"
if /i "%NC_CUDA_ARCH%"=="all" set "ARCHFLAG="
echo CUDA: %CUDA_PATH%   arch: %NC_CUDA_ARCH%   out: %OUT%

cmake -S "%ROOT%\engine\src\nemochonk" -B "%OUT%" -G Ninja -DCMAKE_BUILD_TYPE=Release %ARCHFLAG% ^
  -DCMAKE_CUDA_COMPILER="%CUDA_PATH%\bin\nvcc.exe" || exit /b 2
cmake --build "%OUT%" --target strata-nemochonk || exit /b 3
copy /y "%CUDA_PATH%\bin\x64\cudart64_*.dll" "%OUT%" >nul 2>nul
copy /y "%CUDA_PATH%\bin\cudart64_*.dll" "%OUT%" >nul 2>nul
copy /y "%CUDA_PATH%\bin\x64\cublas*.dll" "%OUT%" >nul 2>nul
copy /y "%CUDA_PATH%\bin\cublas*.dll" "%OUT%" >nul 2>nul
echo BUILD_OK  %OUT%\strata-nemochonk.exe
