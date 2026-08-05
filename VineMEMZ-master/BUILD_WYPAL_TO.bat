@echo off
chcp 65001 >nul
setlocal

echo.
echo ============================================================
echo   VineMEMZ - SUPER PROSTY BUILD (1 klikniecie dziala)
echo   (uzywa MinGW z C:\mingw64\bin, bez Visual Studio)
echo ============================================================
echo.

:: --- Ustaw sciezke kompilatora ---
set "GPP="
set "NASM="
set "MINGW_BIN=C:\mingw64\bin"
set "MSYS_BIN=C:\msys64\ucrt64\bin"

if exist "%MINGW_BIN%\g++.exe"  set "GPP=%MINGW_BIN%\g++.exe"
if exist "%MSYS_BIN%\g++.exe"   set "GPP=%MSYS_BIN%\g++.exe"
if exist "%MINGW_BIN%\nasm.exe" set "NASM=%MINGW_BIN%\nasm.exe"
if exist "C:\Program Files\NASM\nasm.exe" set "NASM=C:\Program Files\NASM\nasm.exe"

:: Jesli uzytkownik ma juz g++ w PATH - uzyj tego
if not defined GPP (
    where.exe g++ >nul 2>&1
    if %ERRORLEVEL%==0 for /f "delims=" %%i in ('where.exe g++') do set "GPP=%%i" & goto :gpp
    :gpp
)
if not defined NASM (
    where.exe nasm >nul 2>&1
    if %ERRORLEVEL%==0 for /f "delims=" %%i in ('where.exe nasm') do set "NASM=%%i" & goto :nas
    :nas
)

if defined GPP (echo   [OK] Kompilator C++:  %GPP%) else (echo   [X]  BRAK g++.exe)
if defined NASM (echo   [OK] Assembler NASM: %NASM%) else (echo   [!]  Brak NASM (MBR nie bedzie budowany))

if not defined GPP (
    echo.
    echo ============================================================
    echo   BLAD: Nie znaleziono g++.exe
    echo ============================================================
    echo.
    echo   Zrob tak (30 sekund):
    echo.
    echo   1. Sciagnij archiwum ZIP (~270 MB):
    echo      https://github.com/brechtsanders/winlibs_mingw/releases/download/16.1.0posix-14.0.0-ucrt-r3/winlibs-x86_64-posix-seh-gcc-16.1.0-mingw-w64ucrt-14.0.0-r3.zip
    echo.
    echo   2. Wypakuj ZAZNACZAJAC C:\ jako miejsce docelowe
    echo      (po wypakowaniu musi byc C:\mingw64\bin\g++.exe)
    echo.
    echo   3. Uruchom ten plik ponownie.
    echo.
    echo   Wiecej info w pliku !JAK_ZBUDOWAC.txt
    echo.
    pause
    exit /b 1
)

:: Dodaj kompilator do sciezki (dla bibliotek DLL - jesli statycznie zlinkujemy niepotrzebne)
if exist "%~dp0bin" if not "%~dp0bin"=="" rmdir /s /q "%~dp0bin"
if not exist "%~dp0bin" mkdir "%~dp0bin"
if not exist "%~dp0build" mkdir "%~dp0build"

echo.
echo   ----------------------------------------------------------------
echo   [1/3] Kopiowanie zasobow...
echo   ----------------------------------------------------------------

set "SRCDIR=%~dp0VCProject\MEMZ"
set "DATASRC=%SRCDIR%\Data"
set "DATADST=%~dp0bin\Data"

if exist "%DATASRC%" (
    if exist "%DATADST%" rmdir /s /q "%DATADST%"
    xcopy /E /I /Y /Q "%DATASRC%" "%DATADST%" >nul
    echo         Pliki Data skopiowane.
) else (
    if not exist "%DATADST%" mkdir "%DATADST%"
    echo         [INFO] Brak folderu Data - zasoby puste.
)

echo.
echo   ----------------------------------------------------------------
echo   [2/3] Kompilacja kodu C++ (main, utils, payloads, data)...
echo   ----------------------------------------------------------------

set "CFLAGS=-m32 -O2 -std=c++17 -w -fpermissive -static -static-libgcc -static-libstdc++ -DUNICODE -D_UNICODE -D_WIN32_WINNT=0x0601 -DWINVER=0x0601 -D_CRT_SECURE_NO_WARNINGS"
set "LDFLAGS=-m32 -static -static-libgcc -static-libstdc++ -Wl,--subsystem,windows"
set "LIBS=-lshlwapi -lpsapi -lmagnification -lwinmm -luser32 -lgdi32 -lshell32 -lole32 -ladvapi32"

set "OBJS="

:kompiluj
echo         main.cpp
"%GPP%" %CFLAGS% -c "%SRCDIR%\main.cpp"    -o "%~dp0build\main.o"    || goto :blad
echo         utils.cpp
"%GPP%" %CFLAGS% -c "%SRCDIR%\utils.cpp"   -o "%~dp0build\utils.o"   || goto :blad
echo         payloads.cpp
"%GPP%" %CFLAGS% -c "%SRCDIR%\payloads.cpp" -o "%~dp0build\payloads.o" || goto :blad
echo         data.cpp
"%GPP%" %CFLAGS% -c "%SRCDIR%\data.cpp"    -o "%~dp0build\data.o"    || goto :blad

set "OBJS="%~dp0build\main.o" "%~dp0build\utils.o" "%~dp0build\payloads.o" "%~dp0build\data.o""

echo.
echo         Linkowanie...
"%GPP%" %LDFLAGS% %OBJS% -o "%~dp0bin\VineMEMZ.exe" %LIBS% || goto :blad

echo   [OK] Utworzono:  bin\VineMEMZ.exe
for %%a in ("%~dp0bin\VineMEMZ.exe") do echo        Rozmiar: %%~za bajtow

echo.
echo   ----------------------------------------------------------------
echo   [3/3] Budowa MBR (animowany GIF w sektorze startowym)...
echo   ----------------------------------------------------------------

set "MBR_OK=0"
set "MBRDIR=%~dp0PayloadMBR"
if defined NASM (
    if exist "%MBRDIR%\kernel.asm" (
        if not exist "%MBRDIR%\Data\data.bin" (
            echo         [INFO] Brak PayloadMBR\Data\data.bin - placeholder
            if not exist "%MBRDIR%\Data" mkdir "%MBRDIR%\Data"
            powershell -NoProfile -Command "$b = New-Object byte[] 512; [IO.File]::WriteAllBytes('%MBRDIR%\Data\data.bin', $b)" 2>nul
        )
        echo         NASM kernel.asm -> disk.img
        pushd "%MBRDIR%"
        "%NASM%" -f bin -o disk.img kernel.asm 2>&1
        if %ERRORLEVEL%==0 set "MBR_OK=1"
        popd
        if %MBR_OK%==1 (
            echo   [OK] disk.img utworzony (MBR z animacja).
            where.exe py python >nul 2>&1
            if %ERRORLEVEL%==0 (
                echo         Wstrzykiwanie nowego MBR do data.cpp...
                call :inject_mbr
            ) else (
                echo         [!] Brak Pythona - MBR nie zostal wstrzykniety do data.cpp.
                echo             Uzyj poprzedniej wersji MBR lub uruchom ponownie.
            )
        ) else (
            echo   [BLAD] NASM nie mogl zbudowac MBR. Popraw bledy kernel.asm
        )
    ) else (
        echo   [INFO] Brak kernel.asm - pomijam MBR
    )
) else (
    echo   [POMIŃ] Brak NASM - MBR nie budowany (uzyto starego z data.cpp).
    echo          Zainstaluj winlibs (zawiera NASM) lub NASM osobno.
)

echo.
echo ============================================================
echo                    G O T O W E ! ! !
echo ============================================================
echo.
echo   Plik wykonywalny:  %~dp0bin\VineMEMZ.exe
echo.
echo   (Jesli MBR zbudowal sie poprawnie - uruchom TEN PLIK
echo    JESZCZE RAZ, zeby nowy MBR zostal wpleciony do EXE)
echo.
echo   Zobacz !JAK_ZBUDOWAC.txt po szczegoly.
echo ============================================================
echo.
pause
exit /b 0


:blad
echo.
echo   [BLAD KRYTYCZNY] Kompilacja nie powiodla sie.
echo   Popraw bledy powyzej i sprobuj ponownie.
echo.
pause
exit /b 2


:inject_mbr
setlocal
set "MBRIMG=%~dp0PayloadMBR\disk.img"
set "DATACPP=%~dp0VCProject\MEMZ\data.cpp"
set "PYCMD=%~dp0_tymczas_inject.py"
if not exist "%MBRIMG%" exit /b
if not exist "%DATACPP%" exit /b

> "%PYCMD%" (
echo.import sys, re, os
echo.img = open(sys.argv[1],'rb').read^(^)
echo.while len(img)^<65536: img += b'\x00'
echo.img = img[:65536]
echo.c1, c2 = img[:0x1FD], img[0x1FE:]
echo.def fmt(a):
echo.    return ',\n'.join('\t'+', '.join('0x%%02X'%%b for b in a[j:j+12]) for j in range(0,len(a),12))
echo.src = open(sys.argv[2],'r',encoding='utf-8',errors='ignore').read^(^)
echo.src = re.sub(r'const unsigned char code1\[\] = \{.*?\};', 'const unsigned char code1[] = {\n'+fmt(c1)+'\n};', src, count=1, flags=re.S)
echo.src = re.sub(r'const unsigned char code2\[\] = \{.*?\};', 'const unsigned char code2[] = {\n'+fmt(c2)+'\n};', src, count=1, flags=re.S)
echo.src = re.sub(r'const size_t code1_len = .*?;', 'const size_t code1_len = %%d;'%%len(c1), src, count=1)
echo.src = re.sub(r'const size_t code2_len = .*?;', 'const size_t code2_len = %%d;'%%len(c2), src, count=1)
echo.open(sys.argv[2],'w',encoding='utf-8').write(src)
echo.print('  [OK] Nowy MBR wstrzykniety do data.cpp: code1_len=%%d, code2_len=%%d'%%(len(c1),len(c2)^)^)
)

where.exe py >nul 2>&1
if %ERRORLEVEL%==0 (py "%PYCMD%" "%MBRIMG%" "%DATACPP%") else (python "%PYCMD%" "%MBRIMG%" "%DATACPP%")
del /q "%PYCMD%" 2>nul
echo.
echo  !!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
echo   UWAGA: data.cpp ZOSTAL ZMODYFIKOWANY nowym MBR!
echo   MUSISZ uruchomic ten plik jeszcze RAZ,
echo   zeby nowy MBR zostal zapisany w VineMEMZ.exe!
echo  !!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
echo.
exit /b
