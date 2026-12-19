@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul
title IMWatching - Khoi dong He thong
color 0A

echo ======================================================================
echo    HE THONG PHAN TICH VIDEO AI & GIAM SAT HE DIEU HANH - IMWATCHING
echo ======================================================================
echo.

REM 1. Lay duong dan thu muc goc chua file .bat
set "ROOT_DIR=%~dp0"
cd /d "%ROOT_DIR%"

REM Cap nhat PATH moi nhat tu Registry (tranh loi sau khi vua chay INSTALL.bat)
call :RefreshPath

REM 2. Kiem tra Rust / Cargo
echo [*] Dang kiem tra moi truong Rust (Cargo)...
where cargo >nul 2>nul
if %errorlevel% neq 0 (
    color 0C
    echo [LOI] Khong tim thay Rust / Cargo tren may tinh cua ban.
    echo Vui long chay file INSTALL.bat truoc de cai dat moi truong.
    echo.
    pause
    exit /b 1
)
echo   -^> Rust/Cargo: SAN SANG.

REM 3. Kiem tra Node.js / npm
echo [*] Dang kiem tra moi truong Node.js (npm)...
where npm >nul 2>nul
if %errorlevel% neq 0 (
    color 0C
    echo [LOI] Khong tim thay Node.js / npm tren may tinh cua ban.
    echo Vui long chay file INSTALL.bat truoc de cai dat moi truong.
    echo.
    pause
    exit /b 1
)
echo   -^> Node.js/npm: SAN SANG.

REM 4. Kiem tra FFmpeg & ffprobe
echo [*] Dang kiem tra cong cu FFmpeg va ffprobe...
where ffmpeg >nul 2>nul
if %errorlevel% neq 0 (
    echo   -^> [CANH BAO] Khong tim thay FFmpeg trong PATH.
    echo      Tinh nang tach khung hinh video can FFmpeg de hoat dong.
    echo      Hay chay lai INSTALL.bat de tu dong cai FFmpeg.
    echo.
) else (
    where ffprobe >nul 2>nul
    if %errorlevel% neq 0 (
        echo   -^> [CANH BAO] Khong tim thay ffprobe trong PATH.
        echo      Hay chay lai INSTALL.bat de tu dong cai day du FFmpeg/ffprobe.
        echo.
    ) else (
        echo   -^> FFmpeg/ffprobe: SAN SANG.
    )
)

REM 5. Kiem tra va khoi tao file cau hinh Backend (.env)
if not exist "%ROOT_DIR%backend\.env" (
    echo [*] Chua co file backend\.env, dang tu dong khoi tao tu backend\.env.example...
    if exist "%ROOT_DIR%backend\.env.example" (
        copy "%ROOT_DIR%backend\.env.example" "%ROOT_DIR%backend\.env" >nul
        echo   -^> Da tao file backend\.env thanh cong.
    ) else (
        echo PORT=8080> "%ROOT_DIR%backend\.env"
        echo DATABASE_URL=sqlite://./data/imwatching.db?mode=rwc>> "%ROOT_DIR%backend\.env"
        echo JWT_SECRET=imwatching-default-jwt-secret-key-at-least-32-chars-long>> "%ROOT_DIR%backend\.env"
        echo MEDIA_DIR=./media>> "%ROOT_DIR%backend\.env"
        echo AI_ENABLED=false>> "%ROOT_DIR%backend\.env"
        echo FFMPEG_BIN=ffmpeg>> "%ROOT_DIR%backend\.env"
        echo FFPROBE_BIN=ffprobe>> "%ROOT_DIR%backend\.env"
        echo FRAME_FPS=1>> "%ROOT_DIR%backend\.env"
        echo   -^> Da tao file backend\.env mac dinh.
    )
)

REM Tao cac thu muc can thiet neu chua co
if not exist "%ROOT_DIR%backend\data" mkdir "%ROOT_DIR%backend\data"
if not exist "%ROOT_DIR%backend\media" mkdir "%ROOT_DIR%backend\media"
if not exist "%ROOT_DIR%backend\media\videos" mkdir "%ROOT_DIR%backend\media\videos"

REM 6. Kiem tra node_modules cua Frontend (tu dong cai neu chua co)
if not exist "%ROOT_DIR%frontend\node_modules" (
    echo.
    echo [*] Phat hien Frontend chua co thu vien node_modules.
    echo [*] Dang tu dong chay 'npm install' cho Frontend, vui long cho trong giay lat...
    cd /d "%ROOT_DIR%frontend"
    call npm install --no-audit --no-fund
    if %errorlevel% neq 0 (
        color 0C
        echo [LOI] Khong the cai dat thu vien Frontend qua npm install.
        pause
        exit /b 1
    )
    cd /d "%ROOT_DIR%"
    echo   -^> Cai dat thu vien Frontend thanh cong.
)

echo.
echo ======================================================================
echo   DANG KHOI CHAY DONG THOI BACKEND VA FRONTEND...
echo ======================================================================
echo.

REM 7. Khoi dong Backend trong cua so rieng (dung /D de ho tro duong dan co dau cach)
powershell -NoProfile -Command "try { $r = Invoke-WebRequest -UseBasicParsing -Uri 'http://127.0.0.1:8080/api/health' -TimeoutSec 2; if ($r.StatusCode -eq 200) { exit 0 } else { exit 1 } } catch { exit 1 }" >nul 2>nul
if %errorlevel% equ 0 (
    echo [*] Backend Server da dang chay san tai port 8080.
) else (
    echo [*] Dang khoi dong Backend Server tai port 8080...
    start "IMWatching - Backend (Port 8080)" /D "%ROOT_DIR%backend" cmd /k cargo run
)

REM 8. Khoi dong Frontend trong cua so rieng (tranh mo trung neu port 5173 da chay)
powershell -NoProfile -Command "try { $r = Invoke-WebRequest -UseBasicParsing -Uri 'http://localhost:5173' -TimeoutSec 2; if ($r.StatusCode -eq 200) { exit 0 } else { exit 1 } } catch { exit 1 }" >nul 2>nul
if %errorlevel% equ 0 (
    echo [*] Frontend Web Server da dang chay san tai port 5173.
) else (
    echo [*] Dang khoi dong Frontend Web Server tai port 5173...
    start "IMWatching - Frontend (Port 5173)" /D "%ROOT_DIR%frontend" cmd /k npm run dev
)

REM 9. Cho Backend (8080) va Frontend (5173) san sang truoc khi mo trinh duyet
echo [*] Dang cho Backend san sang tai http://127.0.0.1:8080 ...
powershell -NoProfile -Command "$deadline = (Get-Date).AddSeconds(180); while ((Get-Date) -lt $deadline) { try { $r = Invoke-WebRequest -UseBasicParsing -Uri 'http://127.0.0.1:8080/api/health' -TimeoutSec 2; if ($r.StatusCode -eq 200) { exit 0 } } catch {}; Start-Sleep -Seconds 2 }; exit 1"
if %errorlevel% neq 0 (
    echo   -^> [CANH BAO] Backend chua phan hoi sau 180 giay. Hay kiem tra cua so Backend.
) else (
    echo   -^> Backend da san sang!
)

echo [*] Dang cho Frontend san sang tai http://localhost:5173 ...
powershell -NoProfile -Command "$deadline = (Get-Date).AddSeconds(20); while ((Get-Date) -lt $deadline) { try { $r = Invoke-WebRequest -UseBasicParsing -Uri 'http://localhost:5173' -TimeoutSec 2; if ($r.StatusCode -eq 200) { exit 0 } } catch {}; Start-Sleep -Seconds 1 }; exit 1"
if %errorlevel% neq 0 (
    echo   -^> [CANH BAO] Frontend chua phan hoi sau 20 giay. Hay kiem tra cua so Frontend.
) else (
    echo   -^> Frontend da san sang!
)

REM 10. Tu dong mo trinh duyet Web
echo [*] Dang tu dong mo trinh duyet web...
start "" "http://localhost:5173"

echo.
echo ======================================================================
echo   HE THONG DA KHOI DONG THANH CONG!
echo ======================================================================
echo   - Giao dien Web:        http://localhost:5173
echo   - Backend REST API:     http://localhost:8080
echo   - API Telemetry HDH:    http://localhost:8080/api/os/metrics
echo.
echo   Luu y: Vui long giu 2 cua so Backend va Frontend mo trong khi su dung.
echo          Neu day la lan dau chay va chua chay INSTALL.bat, Backend se
echo          mat them vai phut de bien dich truoc khi mo trang web.
echo          De tat he thong, hay dong 2 cua so Backend va Frontend.
echo ======================================================================
echo.
pause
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
