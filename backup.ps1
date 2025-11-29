<#
Simple backup script for Windows PowerShell (works on PowerShell 5.1+)

Features:
- Reads configuration from YAML (.yml/.yaml) or JSON (.json). If YAML support module is not present
  a small fallback parser handles the limited config structure used here.
- Compresses each configured folder into `Backup_<PREFIX>_<YYYYMMDD>.zip` in the destination folder.
- Deletes old backups older than specified days.
- Supports `-DryRun` to simulate actions and `-DebugMode` for extra traces.
- Appends logs to a logfile at `destination_folder\backup.log` by default.

Usage example:
  .\backup.ps1 -ConfigPath .\backup-config.yaml -DaysToKeep 14 -DryRun -DebugMode
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)]
    [string]$ConfigPath,

    [int]$DaysToKeep = 30,

    [switch]$DryRun,

    [switch]$DebugMode,

    [switch]$Use7Zip,

    [string]$SevenZipPath
)

function Write-Log {
    param(
        [string]$Message,
        [string]$LogFile
    )
    $ts = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    $line = "[$ts] $Message"
    if ($DebugMode) { Write-Host $line -ForegroundColor Cyan }
    if ($LogFile) {
        try {
            Add-Content -Path $LogFile -Value $line -ErrorAction SilentlyContinue
        } catch {
            Write-Host "Failed writing to log file ${LogFile}: $_" -ForegroundColor Yellow
        }
    }
}

function Load-Config {
    param(
        [string]$Path
    )
    if (-not (Test-Path $Path)) { throw "Config file not found: $Path" }

    $ext = [IO.Path]::GetExtension($Path).ToLower()

    $text = Get-Content -Raw -Path $Path

    if ($ext -eq '.json') {
        return $text | ConvertFrom-Json
    }

    # Try to use ConvertFrom-Yaml (requires PowerShell 7 or powershell-yaml module)
    try {
        if (Get-Command -Name ConvertFrom-Yaml -ErrorAction SilentlyContinue) {
            return $text | ConvertFrom-Yaml
        }
    } catch {
        # ignore
    }

    # Fallback simple YAML parser for the limited structure we expect
    $cfg = @{}
    $lines = $text -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" -and -not ($_.StartsWith('#')) }
    foreach ($line in $lines) {
        if ($line -match '^destination_folder\s*:\s*"?(.+?)"?$') {
            $cfg.destination_folder = $matches[1].Trim()
        } elseif ($line -match '^destination_folder\s*:\s*(.+)$') {
            $cfg.destination_folder = $matches[1].Trim().Trim('"')
        }
    }

    # Parse folders list
    $folders = @()
    $current = $null
    foreach ($line in $lines) {
        if ($line -match '^\-\s*prefix\s*:\s*"?(.+?)"?$') {
            if ($current) { $folders += $current }
            $current = @{ prefix = $matches[1].Trim() }
        } elseif ($line -match '^\-\s*prefix\s*:\s*(.+)$') {
            if ($current) { $folders += $current }
            $current = @{ prefix = $matches[1].Trim().Trim('"') }
        } elseif ($line -match '^folder\s*:\s*"?(.+?)"?$') {
            if (-not $current) { $current = @{} }
            $current.folder = $matches[1].Trim()
        } elseif ($line -match '^folder\s*:\s*(.+)$') {
            if (-not $current) { $current = @{} }
            $current.folder = $matches[1].Trim().Trim('"')
        }
    }
    if ($current) { $folders += $current }

    $cfg.folders = $folders
    return $cfg
}

try {
    $config = Load-Config -Path $ConfigPath
} catch {
    Write-Host "Failed to load config: $_" -ForegroundColor Red
    exit 1
}

if (-not $config.destination_folder) {
    Write-Host "Config missing 'destination_folder'" -ForegroundColor Red
    exit 1
}

$dest = $config.destination_folder
if (-not (Test-Path $dest)) {
    Write-Host "Destination folder does not exist. Creating: $dest" -ForegroundColor Yellow
    if (-not $DryRun) { New-Item -Path $dest -ItemType Directory -Force | Out-Null }
}

$logFile = Join-Path -Path $dest -ChildPath "backup.log"

Write-Log "Backup run started. Config: $ConfigPath. DaysToKeep=$DaysToKeep. DryRun=$DryRun. Debug=$DebugMode. Use7Zip=$Use7Zip" $logFile

# Resolve 7-Zip path when requested
if ($Use7Zip) {
    if ($SevenZipPath) {
        if (Test-Path $SevenZipPath) { $sevenZipExe = $SevenZipPath } else { Write-Log "Provided 7z path not found: $SevenZipPath" $logFile; Write-Host "Provided 7z path not found: $SevenZipPath" -ForegroundColor Red; exit 1 }
    } else {
        # Try to find 7z in PATH or default install locations
        $cmd = Get-Command -Name '7z' -ErrorAction SilentlyContinue
        if ($cmd) { $sevenZipExe = $cmd.Source } else {
            $candidates = @(
                "C:\Program Files\7-Zip\7z.exe",
                "C:\Program Files (x86)\7-Zip\7z.exe"
            )
            $found = $candidates | Where-Object { Test-Path $_ }
            if ($found) { $sevenZipExe = $found } else { Write-Log "7z.exe not found. Install 7-Zip or provide -SevenZipPath." $logFile; Write-Host "7z.exe not found. Install 7-Zip or provide -SevenZipPath." -ForegroundColor Red; exit 1 }
        }
    }
    Write-Log "Using 7-Zip executable: $sevenZipExe" $logFile
}

if (-not $config.folders -or $config.folders.Count -eq 0) {
    Write-Host "No folders configured to backup." -ForegroundColor Yellow
    Write-Log "No folders configured to backup." $logFile
    exit 0
}

$date = (Get-Date).ToString('yyyyMMdd')

foreach ($f in $config.folders) {
    $prefix = $f.prefix
    $folderPath = $f.folder
    if (-not $prefix -or -not $folderPath) {
        Write-Log "Skipping invalid entry: prefix=$prefix folder=$folderPath" $logFile
        continue
    }

    if (-not (Test-Path $folderPath)) {
        Write-Log "Warning: Source folder not found: $folderPath" $logFile
        continue
    }

    if ($Use7Zip) { $ext = '7z' } else { $ext = 'zip' }
    $fileName = "Backup_${prefix}_${date}.$ext"
    $destPath = Join-Path -Path $dest -ChildPath $fileName

    Write-Log "Preparing backup: '$folderPath' -> '$destPath'" $logFile

    if ($DryRun) {
        Write-Host "[DryRun] Would compress '$folderPath' -> '$destPath'"
        continue
    }

    if ($Use7Zip) {
        try {
            if (Test-Path $destPath) { Remove-Item -Path $destPath -Force -ErrorAction SilentlyContinue }
            # Build 7z arguments: a = add, -t7z explicit, -mx=9 maximum, -r recurse, -ssw compress shared (ignore some locks), -y yes
            $sourceSpec = Join-Path -Path $folderPath -ChildPath '*'
            # Escaping characters is the grave accent? What the fuck is wrong with Powershell. SERIOUSLY???
            $sevenArgs = @('a', '-t7z', "`"${destPath}`"", "`"${sourceSpec}`"", '-mx=9', '-r', '-ssw', '-y')
            Write-Log "Running: $sevenZipExe $($sevenArgs -join ' ')" $logFile
            $proc = Start-Process -FilePath $sevenZipExe -ArgumentList $sevenArgs -NoNewWindow -Wait -PassThru
            if ($proc.ExitCode -ne 0) {
                Write-Log "7z exited with code $($proc.ExitCode) for $folderPath. Archive may be incomplete." $logFile
            } else {
                Write-Log "Created: $destPath" $logFile
            }
        } catch {
            Write-Log "Error creating 7z archive for $folderPath : $_" $logFile
        }
    } else {
        try {
            if (Test-Path $destPath) { Remove-Item -Path $destPath -Force -ErrorAction SilentlyContinue }
            Compress-Archive -Path (Join-Path -Path $folderPath -ChildPath '*') -DestinationPath $destPath -Force -ErrorAction Continue
            Write-Log "Created: $destPath" $logFile
        } catch {
            Write-Log "Error creating archive for $folderPath : $_" $logFile
        }
    }
}

# Cleanup old backups
Write-Log "Deleting backups older than $DaysToKeep days in $dest" $logFile
if (-not $DryRun) {
    try {
        $threshold = (Get-Date).AddDays(-$DaysToKeep)
        $oldFiles = Get-ChildItem -Path $dest -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^Backup_.+_\d{8}\.(zip|7z)$' -and $_.LastWriteTime -lt $threshold }
        foreach ($of in $oldFiles) {
            try {
                $lastWriteTime = $of.LastWriteTime.ToString('yyyy-MM-dd')
                Write-Log "Deleting old backup: $($of.FullName) (LastWrite: $($lastWriteTime))" $logFile
                Remove-Item -Path $of.FullName -Force -ErrorAction Stop
            } catch {
                Write-Log "Failed to delete $($of.FullName): $_" $logFile
            }
        }
    } catch {
        Write-Log "Error during cleanup: $_" $logFile
    }
} else {
    Write-Log "DryRun enabled - skipping deletion of old backups." $logFile
}

Write-Log "Backup run finished." $logFile

if ($DebugMode) { Write-Host "Completed. Log: $logFile" -ForegroundColor Green }
