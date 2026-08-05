#requires -Version 5
# VineMEMZ Automatyczny build + instalacja narzedzi (PowerShell)
# Uzycie: Uruchom PowerShell (nie jako administrator, chyba ze chcesz instalowac MSYS2)
#          cd C:\Users\xofoc\Desktop\VineMEMZ-master
#          powershell -ExecutionPolicy Bypass -File .\build.ps1

param([switch]$ForceInstallTools)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

function Write-Step($msg) { Write-Host "`n==> $msg" -ForegroundColor Cyan }
function Write-Ok($msg)   { Write-Host "    [OK] $msg" -ForegroundColor Green }
function Write-Warn($msg) { Write-Host "    [!]  $msg" -ForegroundColor Yellow }
function Write-Fail($msg) { Write-Host "    [X]  $msg" -ForegroundColor Red }

Write-Host "================================================"  -ForegroundColor Magenta
Write-Host " VineMEMZ - Automatyczny Build System (PowerShell)" -ForegroundColor Magenta
Write-Host "================================================"  -ForegroundColor Magenta

$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$Src  = Join-Path $Root "VCProject\MEMZ"
$Bin  = Join-Path $Root "bin"
$Out  = Join-Path $Root "build"

# ------------------------------------------------------------------
# Krok 1: Znajdz lub zainstaluj narzedzia
# ------------------------------------------------------------------
Write-Step "Szukanie kompilatorow..."

function Find-Cmd($name) {
    $cmd = Get-Command $name -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    # standardowe sciezki
    $paths = @(
        "C:\msys64\ucrt64\bin\$name.exe",
        "C:\msys64\mingw64\bin\$name.exe",
        "C:\mingw64\bin\$name.exe",
        "C:\Program Files\NASM\$name.exe"
    )
    foreach ($p in $paths) { if (Test-Path $p) { return $p } }
    return $null
}

$GPP  = Find-Cmd "g++"
$NASM = Find-Cmd "nasm"
$PY   = Find-Cmd "py"
if (-not $PY) { $PY = Find-Cmd "python" }

if ($GPP)  { Write-Ok "g++  : $GPP"  } else { Write-Warn "g++  nie znaleziony" }
if ($NASM) { Write-Ok "nasm : $NASM" } else { Write-Warn "nasm nie znaleziony" }
if ($PY)   { Write-Ok "py   : $PY"   } else { Write-Warn "python nie znaleziony" }

# --- Jesli brak g++ a jest winget -> zaproponuj automatyczna instalacje
if (-not $GPP -and ($ForceInstallTools -or (Read-Host "Brak g++. Zainstalowac MinGW automatycznie (winlibs)? [T/n]") -notmatch '^[Nn]')) {
    Write-Step "Instalacja kompilatora MinGW (winlibs standalone build)..."

    $wg = Get-Command winget -ErrorAction SilentlyContinue
    $wingetOk = $false
    if ($wg) {
        Write-Host "      Proba via winget (MSYS2)..."
        winget install -e --id MSYS2.MSYS2 --silent --accept-package-agreements --accept-source-agreements 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 0 -and (Test-Path "C:\msys64\ucrt64\bin\g++.exe")) { $wingetOk = $true }
    }

    if (-not $wingetOk -and -not (Test-Path "C:\mingw64\bin\g++.exe")) {
        # Najnowszy stabilny winlibs (brechtsanders/winlibs_mingw) - GCC 16.1.0 + POSIX + UCRT (Jun 2026)
        # Format .zip - Windows rozpakuje wbudowanym mechanizmem (nie potrzeba 7z)
        $version = "16.1.0posix-14.0.0-ucrt-r3"
        $zipFile = "winlibs-x86_64-posix-seh-gcc-16.1.0-mingw-w64ucrt-14.0.0-r3.zip"
        $url     = "https://github.com/brechtsanders/winlibs_mingw/releases/download/$version/$zipFile"
        $dl      = Join-Path $env:TEMP $zipFile
        $extract = Join-Path $env:TEMP "mingw_extract_$(Get-Random)"

        Write-Warn "Sciagam MinGW (winlibs GCC 16.1.0) ~270 MB - moze chwile potrwac..."
        Write-Host "      URL: $url"

        # Sciaganie z ponownymi probami
        $ok = $false
        for ($try = 1; $try -le 3 -and -not $ok; $try++) {
            try {
                if (Test-Path $dl) { Remove-Item $dl -Force -ErrorAction SilentlyContinue }
                Invoke-WebRequest -Uri $url -OutFile $dl -UseBasicParsing
                if ((Get-Item $dl).Length -gt 100MB) { $ok = $true }
            } catch {
                Write-Host "      Proba $try nie powiodla sie, czekam 5s..." -ForegroundColor Yellow
                Start-Sleep -Seconds 5
            }
        }
        if (-not $ok) { Write-Fail "Nie udalo sie pobrac MinGW. Sprobuj recznie z winlibs.com"; exit 4 }

        # Rozpakuj (uzyj wbudowanego System.IO.Compression - nie trzeba 7z)
        Write-Host "      Rozpakowywanie..."
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        if (Test-Path $extract) { Remove-Item -Recurse -Force $extract -ErrorAction SilentlyContinue }
        New-Item -ItemType Directory -Force -Path $extract | Out-Null
        [IO.Compression.ZipFile]::ExtractToDirectory($dl, $extract)

        # Winlibs .zip tworzy podfolder o nazwie np. "mingw64"
        $mingwInner = Get-ChildItem -Path $extract -Directory -ErrorAction SilentlyContinue |
                        Where-Object { $_.Name -match 'mingw|winlibs' } | Select-Object -First 1
        if (-not $mingwInner) { $mingwInner = Get-Item $extract }

        $dest = "C:\mingw64"
        if (Test-Path $dest) {
            $bak = "${dest}_old_$(Get-Random)"
            Move-Item $dest $bak
            Write-Warn "Stary C:\mingw64 przeniesiony do $bak"
        }
        Move-Item -Force $mingwInner.FullName $dest

        # Sprzatanie
        Remove-Item -Recurse -Force $extract -ErrorAction SilentlyContinue
        Remove-Item -Force $dl -ErrorAction SilentlyContinue

        Write-Ok "MinGW zainstalowany w $dest"
    }

    $GPP = Find-Cmd "g++"
    if (-not $GPP) {
        # Jesli PATH nieodswiezony - dodaj recznie C:\mingw64\bin
        if (Test-Path "C:\mingw64\bin\g++.exe") {
            $env:Path = "C:\mingw64\bin;$env:Path"
            $GPP = "C:\mingw64\bin\g++.exe"
        }
    }
    if (-not $GPP) { Write-Fail "Nadal nie znaleziono g++ - dodaj C:\mingw64\bin do PATH"; exit 2 }
    Write-Ok "g++ znaleziony: $GPP"
}

if (-not $GPP) { Write-Fail "Kompilacja nieudana - brak g++"; exit 2 }

# ------------------------------------------------------------------
# Krok 2: Ustawienia kompilatora
# ------------------------------------------------------------------
Write-Step "Ustawienia kompilacji..."

# Dodaj katalogi mingw do biezacego PATH, jesli wykryte
if ($GPP -match '(.+\\bin)\\g\+\+.exe$') {
    $binDir = $Matches[1]
    $env:Path = "$binDir;$env:Path"
    Write-Ok "Dodano do PATH: $binDir"
}

New-Item -ItemType Directory -Force -Path $Bin | Out-Null
New-Item -ItemType Directory -Force -Path $Out | Out-Null

# Kopiuj Data jesli istnieje
$DataSrc = Join-Path $Src "Data"
$DataBin = Join-Path $Bin "Data"
if (Test-Path $DataSrc) {
    if (Test-Path $DataBin) { Remove-Item -Recurse -Force $DataBin }
    Copy-Item -Recurse -Force $DataSrc $DataBin
    Write-Ok "Zasoby Data skopiowane"
} else {
    New-Item -ItemType Directory -Force -Path $DataBin | Out-Null
    Write-Warn "Brak folderu VCProject\MEMZ\Data - payloady bedzie mialy puste zasoby"
}

# ------------------------------------------------------------------
# Krok 3: Kompilacja C++ -> EXE (32-bitowy, z static)
# ------------------------------------------------------------------
Write-Step "Kompilacja kodu C++..."

$Common = @(
    "-m32", "-O2", "-std=c++17", "-w", "-fpermissive",
    "-DUNICODE", "-D_UNICODE",
    "-D_WIN32_WINNT=0x0601", "-DWINVER=0x0601",
    "-D_CRT_SECURE_NO_WARNINGS",
    "-static", "-static-libgcc", "-static-libstdc++"
)

$Files = @("main.cpp","utils.cpp","payloads.cpp","data.cpp")
$ObjList = @()
foreach ($f in $Files) {
    $srcPath = Join-Path $Src $f
    $objPath = Join-Path $Out "$([IO.Path]::GetFileNameWithoutExtension($f)).o"
    Write-Host "      -c $f"
    & $GPP @Common -c $srcPath -o $objPath
    if ($LASTEXITCODE -ne 0) { Write-Fail "Blad kompilacji: $f"; exit 3 }
    $ObjList += $objPath
}

Write-Host "      Linkowanie..."
$ExeOut = Join-Path $Bin "VineMEMZ.exe"
$Libs = @("-lshlwapi","-lpsapi","-lmagnification","-lwinmm","-luser32","-lgdi32","-lshell32","-lole32","-ladvapi32")
& $GPP @Common "-Wl,--subsystem,windows" $ObjList "-o" $ExeOut @Libs
if ($LASTEXITCODE -ne 0) { Write-Fail "Blad linkowania"; exit 3 }

$sz = (Get-Item $ExeOut).Length
Write-Ok "Utworzono $ExeOut  ($sz bajtow)"

# ------------------------------------------------------------------
# Krok 4: (Opcjonalne) MBR przez NASM
# ------------------------------------------------------------------
Write-Step "Kompilacja MBR (PayloadMBR/kernel.asm)..."
$MbrDir   = Join-Path $Root "PayloadMBR"
$DiskImg  = Join-Path $MbrDir "disk.img"
$KrnAsm   = Join-Path $MbrDir "kernel.asm"
$MbrBuilt = $false

if ($NASM -and (Test-Path $KrnAsm)) {
    # sprawdz data.bin (payload obrazka) - jesli brak, placeholder
    $DataBinPath = Join-Path $MbrDir "Data\data.bin"
    if (-not (Test-Path $DataBinPath)) {
        New-Item -ItemType Directory -Force -Path (Split-Path $DataBinPath) | Out-Null
        [IO.File]::WriteAllBytes($DataBinPath, (New-Object byte[] 512))
        Write-Warn "Brak PayloadMBR\Data\data.bin - wstawiono placeholder 512B"
    }

    Write-Host "      nasm -f bin -o disk.img kernel.asm"
    Push-Location $MbrDir
    & $NASM -f bin -o disk.img kernel.asm 2>&1 | Out-Host
    $MbrBuilt = ($LASTEXITCODE -eq 0)
    Pop-Location

    if ($MbrBuilt) { Write-Ok "disk.img utworzony" } else { Write-Warn "Blad NASM - disk.img nie utworzony" }
} else {
    Write-Warn "NASM lub kernel.asm niedostepny - pomijam budowe MBR"
}

# ------------------------------------------------------------------
# Krok 5: (Opcjonalne) Wstrzykniecie nowego MBR do data.cpp
# ------------------------------------------------------------------
if ($MbrBuilt -and $PY -and (Test-Path $DiskImg)) {
    Write-Step "Aktualizacja code1/code2 w data.cpp..."

    $injectPy = Join-Path $Root "_inject_mbr.py"
    @"
import sys, re
img_path = sys.argv[1]
data_cpp = sys.argv[2]
with open(img_path, 'rb') as f: img = f.read()
while len(img) < 65536: img += b'\x00'
img = img[:65536]
c1 = img[:0x1FD]
c2 = img[0x1FE:]
def fmt(arr):
    lines = []
    for i in range(0, len(arr), 12):
        ch = arr[i:i+12]
        lines.append('\t' + ', '.join('0x%02X' % b for b in ch))
    return ',\n'.join(lines)
with open(data_cpp, 'r', encoding='utf-8', errors='ignore') as f: src = f.read()
src = re.sub(r'const unsigned char code1\[\] = \{.*?\};',
             'const unsigned char code1[] = {\n' + fmt(c1) + '\n};',
             src, count=1, flags=re.S)
src = re.sub(r'const unsigned char code2\[\] = \{.*?\};',
             'const unsigned char code2[] = {\n' + fmt(c2) + '\n};',
             src, count=1, flags=re.S)
src = re.sub(r'const size_t code1_len = .*?;', 'const size_t code1_len = %d;' % len(c1), src, count=1)
src = re.sub(r'const size_t code2_len = .*?;', 'const size_t code2_len = %d;' % len(c2), src, count=1)
with open(data_cpp, 'w', encoding='utf-8') as f: f.write(src)
print('[OK] code1_len=%d, code2_len=%d' % (len(c1), len(c2)))
"@ | Out-File -FilePath $injectPy -Encoding ASCII

    & $PY $injectPy $DiskImg (Join-Path $Src "data.cpp")
    if ($LASTEXITCODE -eq 0) {
        Write-Ok "data.cpp zaktualizowany nowym MBR -> wymagany ponowny build EXE"
        Write-Warn "Uruchom .\build.ps1 JESZCZE RAZ, zeby wplec nowy MBR do EXE!"
    }
    Remove-Item $injectPy -Force
}

# ------------------------------------------------------------------
# Podsumowanie
# ------------------------------------------------------------------
Write-Host ""
Write-Host "================================================"  -ForegroundColor Magenta
Write-Host " Gotowe! Plik wykonywalny:"                        -ForegroundColor Green
Write-Host "   ->  $ExeOut"
Write-Host "================================================"  -ForegroundColor Magenta
Write-Host ""
Write-Warn "NIGDY nie uruchamiaj tego pliku na prawdziwym systemie!"
Write-Warn "Uzywaj TYLKO na maszynie wirtualnej / izolowanym srodowisku."

exit 0
