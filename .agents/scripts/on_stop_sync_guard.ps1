$ErrorActionPreference = 'SilentlyContinue'
$rawInput = [Console]::In.ReadToEnd()
if (-not $rawInput) {
    Write-Output '{"decision":"allow"}'
    exit 0
}

try {
    $payload = $rawInput | ConvertFrom-Json
} catch {
    Write-Output '{"decision":"allow"}'
    exit 0
}

# Jangan memicu loop berulang: periksa continuationActive, executionNum, dan terminationReason
$execNum = 0
if ($null -ne $payload.executionNum) {
    [void][int]::TryParse([string]$payload.executionNum, [ref]$execNum)
}

if (
    $payload.continuationActive -eq $true -or
    $execNum -gt 0 -or
    $payload.fullyIdle -eq $false -or
    ($payload.terminationReason -and $payload.terminationReason -ne 'NO_TOOL_CALL')
) {
    Write-Output '{"decision":"allow"}'
    exit 0
}

# Deduplikasi sekali per permintaan pengguna (agar tidak menghalangi saat menunggu task background atau persetujuan pengguna)
$markerPath = $null
$promptKey = [string]$payload.lastUserInput
if ($payload.artifactDirectoryPath -and (Test-Path $payload.artifactDirectoryPath)) {
    $markerPath = Join-Path $payload.artifactDirectoryPath 'scratch\.stop_sync_guard_turn'
    if (Test-Path $markerPath) {
        $prevKey = Get-Content -Path $markerPath -Raw -ErrorAction SilentlyContinue
        if ($prevKey -eq $promptKey) {
            Write-Output '{"decision":"allow"}'
            exit 0
        }
    }
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
Push-Location $repoRoot
$dirty = git status --porcelain 2>$null
Pop-Location

if ($dirty) {
    if ($markerPath) {
        $scratchDir = Split-Path -Parent $markerPath
        if (-not (Test-Path $scratchDir)) {
            New-Item -ItemType Directory -Path $scratchDir -Force | Out-Null
        }
        Set-Content -Path $markerPath -Value $promptKey -NoNewline -Force
    }
    $resp = @{
        decision = 'continue'
        reason   = 'Terdeteksi perubahan source code yang belum disinkronkan ke GitHub (https://github.com/Ainuyqn/laundrykita.git branch main). Jalankan scripts/safe_github_sync.ps1 untuk memverifikasi keamanan, menjalankan pengujian, commit, dan push (atau berhenti dan minta persetujuan pengguna jika ada kegagalan test/risiko keamanan).'
    } | ConvertTo-Json -Compress
    Write-Output $resp
    exit 0
}

Write-Output '{"decision":"allow"}'
exit 0
