<#
.SYNOPSIS
    PC에 설치된 Hermes Gateway 프로그램을 찾아서 실행합니다.

.DESCRIPTION
    실행 파일 경로를 직접 지정하지 않아도 아래 순서로 자동 탐색합니다.
      1. -ExePath 파라미터로 지정한 경로
      2. 레지스트리 (설치된 프로그램 목록 / App Paths)
      3. 시작 메뉴 바로가기 (.lnk)
      4. Program Files, LocalAppData 등 일반적인 설치 폴더

.PARAMETER ExePath
    Hermes Gateway 실행 파일(.exe)의 전체 경로. 지정하면 탐색을 건너뜁니다.

.PARAMETER SearchName
    탐색에 사용할 프로그램 이름 키워드. 기본값 "Hermes".

.PARAMETER RegisterStartup
    지정하면 Windows 로그온 시 자동 실행되도록 시작 프로그램에 등록합니다.

.EXAMPLE
    .\Start-HermesGateway.ps1
    .\Start-HermesGateway.ps1 -ExePath "C:\Program Files\HermesGateway\HermesGateway.exe"
    .\Start-HermesGateway.ps1 -RegisterStartup
#>
[CmdletBinding()]
param(
    [string]$ExePath = "",
    [string]$SearchName = "Hermes",
    [switch]$RegisterStartup
)

$ErrorActionPreference = "Stop"

function Write-Step([string]$Message) {
    Write-Host "[Hermes Gateway] $Message"
}

function Find-FromRegistry([string]$Name) {
    $uninstallKeys = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )
    foreach ($key in $uninstallKeys) {
        $entries = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -like "*$Name*" }
        foreach ($entry in $entries) {
            # DisplayIcon이 exe를 가리키는 경우가 가장 흔함
            if ($entry.DisplayIcon) {
                $icon = ($entry.DisplayIcon -split ",")[0].Trim('"')
                if ($icon -like "*.exe" -and (Test-Path $icon)) { return $icon }
            }
            if ($entry.InstallLocation -and (Test-Path $entry.InstallLocation)) {
                $exe = Get-ChildItem -Path $entry.InstallLocation -Filter "*.exe" -Recurse -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -like "*$Name*" } |
                    Select-Object -First 1
                if ($exe) { return $exe.FullName }
            }
        }
    }

    $appPaths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths",
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths"
    )
    foreach ($root in $appPaths) {
        $match = Get-ChildItem -Path $root -ErrorAction SilentlyContinue |
            Where-Object { $_.PSChildName -like "*$Name*" } |
            Select-Object -First 1
        if ($match) {
            $path = (Get-ItemProperty -Path $match.PSPath -ErrorAction SilentlyContinue)."(default)"
            if ($path -and (Test-Path $path)) { return $path }
        }
    }
    return $null
}

function Find-FromStartMenu([string]$Name) {
    $startMenus = @(
        [Environment]::GetFolderPath("CommonStartMenu"),
        [Environment]::GetFolderPath("StartMenu")
    )
    $shell = New-Object -ComObject WScript.Shell
    foreach ($menu in $startMenus) {
        if (-not (Test-Path $menu)) { continue }
        $links = Get-ChildItem -Path $menu -Filter "*.lnk" -Recurse -ErrorAction SilentlyContinue |
            Where-Object { $_.BaseName -like "*$Name*" }
        foreach ($link in $links) {
            $target = $shell.CreateShortcut($link.FullName).TargetPath
            if ($target -like "*.exe" -and (Test-Path $target)) { return $target }
        }
    }
    return $null
}

function Find-FromCommonFolders([string]$Name) {
    $roots = @(
        $env:ProgramFiles,
        ${env:ProgramFiles(x86)},
        "$env:LOCALAPPDATA\Programs",
        "$env:LOCALAPPDATA",
        "C:\"
    ) | Where-Object { $_ -and (Test-Path $_) }

    foreach ($root in $roots) {
        $dirs = Get-ChildItem -Path $root -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -like "*$Name*" }
        foreach ($dir in $dirs) {
            $exe = Get-ChildItem -Path $dir.FullName -Filter "*.exe" -Recurse -Depth 2 -ErrorAction SilentlyContinue |
                Sort-Object { $_.Name -notlike "*$Name*" } |
                Select-Object -First 1
            if ($exe) { return $exe.FullName }
        }
    }
    return $null
}

# ── 1. 이미 실행 중인지 확인 ─────────────────────────────────────────
$running = Get-Process -ErrorAction SilentlyContinue |
    Where-Object { $_.ProcessName -like "*$SearchName*" } |
    Select-Object -First 1
if ($running) {
    Write-Step "이미 실행 중입니다: $($running.ProcessName) (PID $($running.Id))"
    exit 0
}

# ── 2. 실행 파일 찾기 ────────────────────────────────────────────────
if ($ExePath) {
    if (-not (Test-Path $ExePath)) {
        Write-Step "오류: 지정한 경로에 파일이 없습니다 → $ExePath"
        exit 1
    }
} else {
    Write-Step "실행 파일을 찾는 중... (키워드: $SearchName)"
    $ExePath = Find-FromRegistry   $SearchName
    if (-not $ExePath) { $ExePath = Find-FromStartMenu     $SearchName }
    if (-not $ExePath) { $ExePath = Find-FromCommonFolders $SearchName }

    if (-not $ExePath) {
        Write-Step "오류: '$SearchName' 프로그램을 찾지 못했습니다."
        Write-Step "실행 파일 경로를 직접 지정해서 다시 실행해 주세요:"
        Write-Step '  .\Start-HermesGateway.ps1 -ExePath "C:\경로\HermesGateway.exe"'
        exit 1
    }
}
Write-Step "실행 파일: $ExePath"

# ── 3. 실행 ──────────────────────────────────────────────────────────
$workDir = Split-Path -Parent $ExePath
$proc = Start-Process -FilePath $ExePath -WorkingDirectory $workDir -PassThru

Start-Sleep -Seconds 3
if ($proc.HasExited) {
    Write-Step "오류: 프로그램이 시작 직후 종료되었습니다 (종료 코드 $($proc.ExitCode))."
    exit 1
}
Write-Step "실행 완료: PID $($proc.Id)"

# ── 4. (선택) 시작 프로그램 등록 ─────────────────────────────────────
if ($RegisterStartup) {
    $runKey = "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run"
    Set-ItemProperty -Path $runKey -Name "HermesGateway" -Value "`"$ExePath`""
    Write-Step "로그온 시 자동 실행되도록 시작 프로그램에 등록했습니다."
}
