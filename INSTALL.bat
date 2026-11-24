@echo off
setlocal EnableExtensions
chcp 65001 >nul
title IMWatching - Cai dat Moi truong va Thu vien
color 0B

echo ======================================================================
echo    CAI DAT TOAN BO MOI TRUONG VA THU VIEN - DU AN IMWATCHING
echo ======================================================================
echo.

set "ROOT_DIR=%~dp0"
cd /d "%ROOT_DIR%"
set "NEED_REBOOT=0"

REM Refresh PATH first so tools installed earlier are visible immediately
call :RefreshPath

REM ----------------------------------------------------------------------
REM 1. Kiem tra Visual Studio C++ Build Tools (can cho Rust MSVC tren Windows)
REM ----------------------------------------------------------------------
echo [1/6] Kiem tra Microsoft C++ Build Tools (MSVC)...
set "HAS_MSVC=0"
call :DetectMsvc

if "%HAS_MSVC%"=="0" (
    echo   [!] Chua tim thay C++ Build Tools. Dang cai dat qua winget...
    echo       ^(Co the hien hop thoai xac nhan Admin / UAC va mat vai phut^)
    call :EnsureWinget || goto :Fail
    winget install --id Microsoft.VisualStudio.2022.BuildTools -e --source winget --accept-source-agreements --accept-package-agreements --override "--quiet --wait --norestart --nocache --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"
    call :CheckVsInstall %errorlevel%
    if errorlevel 1 goto :Fail
) else (
    echo   -^> C++ Build Tools: Da co san.
)

REM ----------------------------------------------------------------------
REM 2. Kiem tra va cai dat Rust / Cargo
REM ----------------------------------------------------------------------
echo.
echo [2/6] Kiem tra Rust / Cargo...
where cargo >nul 2>nul
if %errorlevel% neq 0 (
    echo   [!] Chua tim thay Rust. Dang tai va cai dat qua winget...
    call :EnsureWinget || goto :Fail
    winget install --id Rustlang.Rustup -e --source winget --accept-source-agreements --accept-package-agreements
    if errorlevel 1 (
        echo   [LOI] Khong the cai dat Rust qua winget.
        echo         Vui long tai va cai dat thu cong tai: https://rustup.rs
        goto :Fail
    )
    call :RefreshPath
)

where rustup >nul 2>nul
if %errorlevel% equ 0 (
    rustup show active-toolchain >nul 2>nul
    if errorlevel 1 (
        echo   [*] Dang thiet lap toolchain mac dinh ^(stable^)...
        rustup default stable
        if errorlevel 1 goto :Fail
    )
)

where cargo >nul 2>nul
if %errorlevel% neq 0 (
    echo   [LOI] Van chua tim thay lenh 'cargo' trong PATH sau khi cai dat.
    echo         Hay thu dong cua so nay va chay lai INSTALL.bat.
    goto :Fail
)
for /f "delims=" %%V in ('rustc --version') do echo   -^> %%V
for /f "delims=" %%V in ('cargo --version') do echo   -^> %%V

REM ----------------------------------------------------------------------
REM 3. Kiem tra va cai dat Node.js / npm
REM ----------------------------------------------------------------------
echo.
echo [3/6] Kiem tra Node.js / npm...
where node >nul 2>nul
if %errorlevel% neq 0 goto :InstallNode
where npm >nul 2>nul
if %errorlevel% neq 0 goto :InstallNode
goto :NodeReady

:InstallNode
echo   [!] Chua tim thay Node.js/npm. Dang tai va cai dat qua winget...
call :EnsureWinget || goto :Fail
winget install --id OpenJS.NodeJS.LTS -e --source winget --accept-source-agreements --accept-package-agreements
if errorlevel 1 (
    echo   [LOI] Khong the cai dat Node.js qua winget.
    echo         Vui long tai Node.js LTS tai: https://nodejs.org
    goto :Fail
)
call :RefreshPath

:NodeReady
where npm >nul 2>nul
if %errorlevel% neq 0 (
    echo   [LOI] Khong tim thay lenh 'npm' trong PATH sau khi cai dat.
    goto :Fail
)
for /f "delims=" %%V in ('node -v') do echo   -^> Node.js %%V
for /f "delims=" %%V in ('call npm -v') do echo   -^> npm v%%V

REM ----------------------------------------------------------------------
REM 4. Kiem tra va cai dat FFmpeg & ffprobe
REM ----------------------------------------------------------------------
echo.
echo [4/6] Kiem tra FFmpeg va ffprobe...
where ffmpeg >nul 2>nul
if %errorlevel% neq 0 goto :InstallFfmpeg
where ffprobe >nul 2>nul
if %errorlevel% neq 0 goto :InstallFfmpeg
goto :FfmpegReady

:InstallFfmpeg
echo   [!] Chua tim thay FFmpeg/ffprobe. Dang tai va cai dat qua winget...
call :EnsureWinget || goto :Fail
winget install --id Gyan.FFmpeg -e --source winget --accept-source-agreements --accept-package-agreements
if errorlevel 1 (
    echo   [LOI] Khong the cai dat FFmpeg qua winget.
    echo         Vui long tai FFmpeg tai: https://www.gyan.dev/ffmpeg/builds/
    goto :Fail
)
call :RefreshPath

:FfmpegReady
where ffmpeg >nul 2>nul
if %errorlevel% neq 0 (
    echo   [LOI] Khong tim thay 'ffmpeg' trong PATH sau khi cai dat.
    echo         Hay thu mo lai cua so CMD hoac khoi dong lai may roi chay lai INSTALL.bat.
    goto :Fail
)
where ffprobe >nul 2>nul
if %errorlevel% neq 0 (
    echo   [LOI] Khong tim thay 'ffprobe' trong PATH sau khi cai dat.
    goto :Fail
)
echo   -^> FFmpeg va ffprobe: SAN SANG.

REM ----------------------------------------------------------------------
REM 5. Cai dat thu vien va build Frontend (Svelte + Vite)
REM ----------------------------------------------------------------------
echo.
echo [5/6] Cai dat thu vien Frontend (npm install)...
cd /d "%ROOT_DIR%frontend"
call npm install --no-audit --no-fund
if %errorlevel% neq 0 (
    echo   [LOI] 'npm install' that bai. Vui long kiem tra ket noi mang.
    cd /d "%ROOT_DIR%"
    goto :Fail
)
echo   [*] Kiem tra build Frontend (npm run build)...
call npm run build
if %errorlevel% neq 0 (
    echo   [LOI] 'npm run build' that bai.
    cd /d "%ROOT_DIR%"
    goto :Fail
)
cd /d "%ROOT_DIR%"
echo   -^> Frontend: SAN SANG.

REM ----------------------------------------------------------------------
REM 6. Tai crates va bien dich Backend (Rust) + khoi tao du lieu
REM ----------------------------------------------------------------------
echo.
echo [6/6] Tai thu vien va bien dich Backend (cargo build)...
echo       (Lan dau co the mat 2-5 phut de tai va bien dich cac goi Rust)
cd /d "%ROOT_DIR%backend"
call cargo build
if %errorlevel% neq 0 (
    echo.
    echo   [LOI] 'cargo build' that bai.
    if "%NEED_REBOOT%"=="1" (
        echo   [GOI Y] Ban vua cai dat Visual C++ Build Tools va Windows yeu cau khoi dong lai may.
        echo           Hay khoi dong lai may tinh, sau do chay lai INSTALL.bat.
    )
    cd /d "%ROOT_DIR%"
    goto :Fail
)
cd /d "%ROOT_DIR%"
echo   -^> Backend: SAN SANG.

if not exist "%ROOT_DIR%backend\.env" (
    if exist "%ROOT_DIR%backend\.env.example" (
        copy "%ROOT_DIR%backend\.env.example" "%ROOT_DIR%backend\.env" >nul
        echo   -^> Da khoi tao backend\.env tu backend\.env.example
    )
)
if not exist "%ROOT_DIR%backend\data" mkdir "%ROOT_DIR%backend\data"
if not exist "%ROOT_DIR%backend\media" mkdir "%ROOT_DIR%backend\media"
if not exist "%ROOT_DIR%backend\media\videos" mkdir "%ROOT_DIR%backend\media\videos"

echo.
color 0A
echo ======================================================================
echo   CAI DAT HOAN TAT THANH CONG 100%%!
echo   Bay gio ban co the nhap dup chuot vao START.bat de chay he thong.
echo ======================================================================
if "%NEED_REBOOT%"=="1" (
    echo   Luu y: Visual C++ Build Tools co yeu cau khoi dong lai may neu gap loi.
)
echo.
pause
exit /b 0

REM ----------------------------------------------------------------------
REM Subroutines
REM ----------------------------------------------------------------------
:DetectMsvc
where cl >nul 2>nul
if %errorlevel% equ 0 (
    set "HAS_MSVC=1"
    exit /b 0
)
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if not exist "%VSWHERE%" exit /b 0
for /f "usebackq delims=" %%I in (`powershell -NoProfile -Command "& $env:VSWHERE -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath" 2^>nul`) do (
    if not "%%I"=="" set "HAS_MSVC=1"
)
exit /b 0

:CheckVsInstall
if "%~1"=="0" (
    echo   -^> C++ Build Tools: Da cai dat thanh cong.
    exit /b 0
)
if "%~1"=="3010" (
    set "NEED_REBOOT=1"
    echo   -^> Da cai dat C++ Build Tools ^(can khoi dong lai may neu buoc build loi^).
    exit /b 0
)
echo   [LOI] Khong the cai dat Microsoft C++ Build Tools ^(ma loi %~1^).
echo         Vui long cai thu cong "Desktop development with C++" tai:
echo         https://visualstudio.microsoft.com/visual-cpp-build-tools/
exit /b 1

:EnsureWinget
where winget >nul 2>nul
if %errorlevel% neq 0 (
    echo   [LOI] May tinh chua co 'winget' ^(App Installer^).
    echo         Vui long cap nhat "App Installer" tu Microsoft Store hoac cai thu cong:
    echo         Rust ^(rustup.rs^), Node.js LTS ^(nodejs.org^), FFmpeg ^(gyan.dev^), VS C++ Build Tools.
    exit /b 1
)
exit /b 0

:RefreshPath
for /f "usebackq delims=" %%P in (`powershell -NoProfile -Command "$m=[Environment]::GetEnvironmentVariable('Path','Machine'); $u=[Environment]::GetEnvironmentVariable('Path','User'); [string]::Join(';', [System.Linq.Enumerable]::Distinct([string[]](($m+';'+$u+';'+$env:PATH).Split(';', [System.StringSplitOptions]::RemoveEmptyEntries))))" 2^>nul`) do (
    set "PATH=%%P"
)
if exist "%USERPROFILE%\.cargo\bin" set "PATH=%USERPROFILE%\.cargo\bin;%PATH%"
if exist "%ProgramFiles%\nodejs" set "PATH=%ProgramFiles%\nodejs;%PATH%"
if exist "%LOCALAPPDATA%\Microsoft\WinGet\Links" set "PATH=%LOCALAPPDATA%\Microsoft\WinGet\Links;%PATH%"
for /d %%D in ("%LOCALAPPDATA%\Microsoft\WinGet\Packages\Gyan.FFmpeg*") do (
    for /d %%B in ("%%D\ffmpeg-*") do (
        if exist "%%B\bin\ffmpeg.exe" set "PATH=%%B\bin;%PATH%"
    )
)
exit /b 0

:Fail
color 0C
echo.
echo ======================================================================
echo   CAI DAT CHUA HOAN TAT! Vui long xem thong bao loi o tren.
echo ======================================================================
echo.
pause
exit /b 1
