# Empacotador do Mugetsu (Windows, PowerShell). Gera em dist\:
#   Mugetsu.exe        love.exe + Mugetsu.love fundidos (SEM assets)
#   Mugetsu-win\       pasta com o exe + DLLs do LÖVE (portátil)
#   Mugetsu-Setup.exe  instalador (se o Inno Setup estiver instalado)
#
# Pré-requisito: baixar o zip oficial "love-11.5-win64.zip" de https://love2d.org
# e extrair em tools\build\cache\love-win64\ (love.exe + DLLs).
#
# Uso:  powershell -ExecutionPolicy Bypass -File tools\build\build.ps1 [-Dev]
param([switch]$Dev)

$ErrorActionPreference = "Stop"
$Root = Resolve-Path (Join-Path $PSScriptRoot "..\..")   # mugetsu\
$Ver = (Get-Content (Join-Path $Root "VERSION") -Raw).Trim()
$Dist = Join-Path $Root "dist"
$Stage = Join-Path $Dist ".stage-client"
$LoveDir = Join-Path $Root "tools\build\cache\love-win64"

Write-Host "== Mugetsu build v$Ver (GAME=$(!$Dev)) =="
New-Item -ItemType Directory -Force -Path $Dist | Out-Null

# ---- 1. Mugetsu.love (só código, sem assets) ----
if (Test-Path $Stage) { Remove-Item -Recurse -Force $Stage }
New-Item -ItemType Directory -Force -Path $Stage | Out-Null
robocopy (Join-Path $Root "client") $Stage /E /XD assets /XF *.luac *.pdn *.db *.log | Out-Null
# build de jogo: só a flag (os editores ficam inertes; remover os arquivos
# quebraria os readDef usados p/ parsear catálogos — ver nota no build.sh)
if (-not $Dev) {
    Set-Content -Path (Join-Path $Stage "src\build.lua") -Value "-- gerado pelo build`nreturn { GAME = true }"
}
$LovePkg = Join-Path $Dist "Mugetsu-$Ver.love"
if (Test-Path $LovePkg) { Remove-Item -Force $LovePkg }
Compress-Archive -Path (Join-Path $Stage "*") -DestinationPath ($LovePkg + ".zip")
Rename-Item ($LovePkg + ".zip") $LovePkg
Remove-Item -Recurse -Force $Stage
Write-Host ">> $LovePkg"

# ---- 2. Fusão love.exe + .love ----
if (Test-Path (Join-Path $LoveDir "love.exe")) {
    $Out = Join-Path $Dist "Mugetsu-win"
    if (Test-Path $Out) { Remove-Item -Recurse -Force $Out }
    New-Item -ItemType Directory -Force -Path $Out | Out-Null
    # copia as DLLs do LÖVE
    Copy-Item (Join-Path $LoveDir "*.dll") $Out
    Copy-Item (Join-Path $LoveDir "license.txt") $Out -ErrorAction SilentlyContinue
    # funde exe + love
    $exe = Join-Path $Out "Mugetsu.exe"
    cmd /c copy /b """$(Join-Path $LoveDir 'love.exe')""+""$LovePkg"" ""$exe""" | Out-Null
    Copy-Item (Join-Path $Root "tools\build\server.cfg.example") $Out -ErrorAction SilentlyContinue
    Write-Host ">> $Out (Mugetsu.exe + DLLs; coloque game-assets\ ao lado)"

    # ---- 3. Instalador (Inno Setup) ----
    $iscc = Get-Command iscc -ErrorAction SilentlyContinue
    if ($iscc) {
        & $iscc.Path /DAppVersion=$Ver (Join-Path $PSScriptRoot "installer.iss")
        Write-Host ">> instalador gerado em dist\"
    } else {
        Write-Host ">> Inno Setup (iscc) não encontrado: instale-o p/ gerar o Setup.exe"
    }
} else {
    Write-Host ">> tools\build\cache\love-win64\ não encontrado — baixe o zip do LÖVE 11.5"
    Write-Host "   https://love2d.org (love-11.5-win64.zip) e extraia lá."
}
