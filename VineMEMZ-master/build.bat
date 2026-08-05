@echo off
chcp 65001 >nul
setlocal enabledelayedexpansion

echo ============================================================
echo   VineMEMZ Build Script (MinGW-w64 + NASM)
echo   Brak Visual Studio - automatyczna kompilacja
echo ============================================================
echo.

:: ---- 1. Sprawdź dostępne narzędzia ----
set "GPP="
set "NASM="
set "PY="

where.exe g++ >nul 2>&1
if %ERRORLEVEL%==0 (
    for /f "delims=" %%i in ('where.exe g++') do set "GPP=%%i" & goto :gppfound
)
:gppfound

where.exe nasm >nul 2>&1
if %ERRORLEVEL%==0 (
    for /f "delims=" %%i in ('where.exe nasm') do set "NASM=%%i" & goto :nasmfound
)
:nasmfound

where.exe py >nul 2>&1
if %ERRORLEVEL%==0 (
    for /f "delims=" %%i in ('where.exe py') do set "PY=%%i"
) else (
    where.exe python >nul 2>&1
    if %ERRORLEVEL%==0 (
        for /f "delims=" %%i in ('where.exe python') do set "PY=%%i"
    )
)

echo [1/5] Sprawdzanie narzedzi...
if defined GPP (echo   [OK] g++       : !GPP!)   else (echo   [BRAK] g++ - MinGW-w64 niezainstalowane)
if defined NASM (echo   [OK] nasm      : !NASM!)  else (echo   [BRAK] nasm)
if defined PY (echo   [OK] python    : !PY!)     else (echo   [BRAK] python)
echo.

if not defined GPP (
    echo [BLAD] Nie znaleziono g++ (MinGW-w64).
    echo        Zainstaluj za pomoca winget:
    echo           winget install -e --id MSYS2.MSYS2
    echo        A potem w MSYS2 uruchom:
    echo           pacman -S --noconfirm mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-tools
    echo        I dodaj do PATH: C:\msys64\ucrt64\bin
    echo.
    echo        Alternatywa (latwiejsza - pobierz recznie):
    echo           https://github.com/brechtsanders/winlibs_mingw/releases/download/16.1.0posix-14.0.0-ucrt-r3/winlibs-x86_64-posix-seh-gcc-16.1.0-mingw-w64ucrt-14.0.0-r3.zip
    echo           ^(winlibs GCC 16.1.0 UCRT/POSIX, ok. 270 MB - zawiera wbudowany NASM, CMake, Make, GDB itd.^)
    echo           Wypakuj do C:\mingw64 i dodaj C:\mingw64\bin do PATH
    echo.
    echo        Lub odpal build.ps1 - sciagnie i zainstaluje wszystko automatycznie.
    exit /b 1
)

:: Przechodzimy do kompilacji (NASM + Python opcjonalne na razie, MBR build osobny)

set "SRCDIR=%~dp0VCProject\MEMZ"
set "OUTDIR=%~dp0build"
set "MBRDIR=%~dp0PayloadMBR"
set "BINDIR=%~dp0bin"

if not exist "%OUTDIR%" mkdir "%OUTDIR%"
if not exist "%BINDIR%" mkdir "%BINDIR%"

echo.
echo [2/5] Kopiowanie zasobow Data...
set "DATASRC=%SRCDIR%\Data"
set "DATADST=%OUTDIR%\Data"
if exist "%DATASRC%" (
    if not exist "%DATADST%" mkdir "%DATADST%"
    xcopy /E /I /Y /Q "%DATASRC%" "%DATADST%" >nul
    echo   [OK] Skopiowano folder Data
) else (
    echo   [INFO] Brak folderu Data - zasoby (BMP, dzwieki) nie zostaly dolaczone.
    echo          MEMZ bedzie dzialal, ale niektore payloady nie wyswietla obrazow/dzwiekow.
)

:: Utworz pusty folder Data na wypadek braku
if not exist "%DATADST%" mkdir "%DATADST%"

echo.
echo [3/5] Kompilacja VineMEMZ.exe (C++ via MinGW g++)...

set "CFLAGS=-m32 -O2 -std=c++17 -static -static-libgcc -static-libstdc++ -w -fpermissive"
set "CFLAGS=%CFLAGS% -DMINGW_HAS_SECURE_API=1 -D_WIN32_WINNT=0x0601 -DWINVER=0x0601"
set "CFLAGS=%CFLAGS% -DUNICODE -D_UNICODE -D_CRT_SECURE_NO_WARNINGS"
set "LDFLAGS=-m32 -static -static-libgcc -static-libstdc++ -Wl,--subsystem,windows"
set "LIBS=-lshlwapi -lpsapi -lmagnification -lwinmm -luser32 -lgdi32 -lshell32 -lole32 -ladvapi32"

set "OBJS="
for %%f in (main.cpp utils.cpp payloads.cpp data.cpp) do (
    if exist "%SRCDIR%\%%f" (
        echo         Kompilowanie %%f...
        "%GPP%" %CFLAGS% -c "%SRCDIR%\%%f" -o "%OUTDIR%\%%~nf.o"
        if !ERRORLEVEL! neq 0 (
            echo [BLAD] Kompilacja %%f nie powiodla sie!
            exit /b 2
        )
        set "OBJS=!OBJS! "%OUTDIR%\%%~nf.o""
    ) else (
        echo [UWAGA] Brak pliku zrodlowego: %%f
    )
)

echo         Linkowanie...
"%GPP%" %LDFLAGS% %OBJS% -o "%BINDIR%\VineMEMZ.exe" %LIBS%
if %ERRORLEVEL% neq 0 (
    echo [BLAD] Linkowanie nie powiodlo sie!
    exit /b 3
)

echo   [OK] %BINDIR%\VineMEMZ.exe utworzony
for %%a in ("%BINDIR%\VineMEMZ.exe") do echo        Rozmiar: %%~za bajtow

:: Kopiuj Data do bin\
if exist "%DATADST%" (
    xcopy /E /I /Y /Q "%DATADST%" "%BINDIR%\Data" >nul
)

:: ---- Opcjonalnie: Budowa MBR, jesli NASM jest dostepne ----
echo.
echo [4/5] Budowa MBR (PayloadMBR) - NASM...
if defined NASM (
    set "MBRBUILD=1"

    :: Sprawdz czy image.bin istnieje, jesli nie -> stworz placeholder
    if not exist "%MBRDIR%\Data\data.bin" (
        echo   [INFO] Brak PayloadMBR\Data\data.bin - uzywam placeholdera (512 B zerowych)
        if not exist "%MBRDIR%\Data" mkdir "%MBRDIR%\Data"
        powershell -NoProfile -Command "$b = New-Object byte[] 512; [IO.File]::WriteAllBytes('%MBRDIR%\Data\data.bin', $b)" 2>nul
    )

    call :assembleMBR
    if !MBRBUILD! equ 1 (
        echo   [OK] PayloadMBR\disk.img utworzony
    ) else (
        echo   [INFO] Budowa MBR nie powiodla sie - MBR nie zostanie zaaktualizowany.
        echo          VineMEMZ.exe wciaz dziala (uzyje starych tablic code1/code2 z data.cpp).
    )
) else (
    echo   [POMIÑ] NASM niezainstalowane - MBR nie bedzie budowany.
    echo          VineMEMZ.exe dziala poprawnie (z wbudowanym code1/code2 z data.cpp).
)

:: ---- Opcjonalnie: Automatyczna aktualizacja code1/code2 w data.cpp ----
echo.
echo [5/5] Aktualizacja data.cpp (code1/code2 z disk.img)...
if exist "%MBRDIR%\disk.img" (
    call :injectMBR
) else (
    echo   [POMIÑ] Brak disk.img - code1/code2 pozostaja bez zmian.
)

echo.
echo ============================================================
echo   KONIEC! Plik wykonywalny tutaj:
echo     %BINDIR%\VineMEMZ.exe
echo ============================================================
echo.
echo   UWAGA: Program jest destruktywny! Uruchamiaj TYLKO
echo          na maszynie wirtualnej / izolowanym srodowisku!
echo.
exit /b 0


:assembleMBR
pushd "%MBRDIR%"
"%NASM%" -f bin -o disk.img kernel.asm 2>nul
if %ERRORLEVEL% neq 0 (
    "%NASM%" -f bin -o disk.img kernel.asm
    if !ERRORLEVEL! neq 0 set "MBRBUILD=0"
)
popd
exit /b


:injectMBR
if not defined PY (
    echo   [POMIÑ] Brak pythona - uzyj recznie skryptu update_data_c.py
    exit /b
)

if not exist "%~dp0update_data_c.py" (
    > "%~dp0update_data_c.py" (
        echo import sys, struct, os
        echo img_path = sys.argv[1] if len(sys.argv)^>1 else r"%MBRDIR:\=/%/disk.img"
        echo data_cpp = sys.argv[2] if len(sys.argv)^>2 else r"%SRCDIR:\=/%/data.cpp"
        echo with open(img_path, 'rb') as f: img = f.read^(^)
        echo if len(img)^>65536: img = img[:65536]
        echo while len(img)^<65536: img += b'\x00'
        echo c1 = img[:0x1FD]
        echo c2 = img[0x1FE:]
        echo def fmt(arr):
        echo     lines = []
        echo     for i in range(0, len(arr), 12):
        echo         chunk = arr[i:i+12]
        echo         lines.append('\t' + ', '.join('0x%02X' % b for b in chunk))
        echo     return ',\n'.join(lines)
        echo with open(data_cpp, 'r', encoding='utf-8', errors='ignore') as f:
        echo     src = f.read^(^)
        echo import re
        echo src = re.sub(r'const unsigned char code1\[\] = \{.*?\};', 'const unsigned char code1[] = {\n' + fmt(c1) + '\n};', src, count=1, flags=re.S)
        echo src = re.sub(r'const unsigned char code2\[\] = \{.*?\};', 'const unsigned char code2[] = {\n' + fmt(c2) + '\n};', src, count=1, flags=re.S)
        echo src = re.sub(r'const size_t code1_len = .*?;', 'const size_t code1_len = %d;' % len(c1), src, count=1)
        echo src = re.sub(r'const size_t code2_len = .*?;', 'const size_t code2_len = %d;' % len(c2), src, count=1)
        echo with open(data_cpp, 'w', encoding='utf-8') as f:
        echo     f.write(src)
        echo print('[OK] data.cpp zaktualizowany - code1_len=%d, code2_len=%d' % (len(c1), len(c2)))
    )
)
"%PY%" "%~dp0update_data_c.py" "%MBRDIR%\disk.img" "%SRCDIR%\data.cpp" 2>nul
exit /b
