param(
    [string]$CommitMessage = "chore: sync verified application updates",
    [switch]$SkipTests = $false
)

$ErrorActionPreference = 'Stop'
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Set-Location $RepoRoot

$ExpectedRemote = 'https://github.com/Ainuyqn/laundrykita.git'
$AllowedBranchPattern = '^(main|(feat|fix|test|chore|docs)/[A-Za-z0-9._/-]+)$'

function Invoke-GitChecked {
    param(
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [Parameter(Mandatory = $true)][string]$FailureMessage
    )
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & git @Arguments
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevPref
    }
    if ($code -ne 0) {
        throw "$FailureMessage (exit code: $code)"
    }
}

Write-Host "=================================================================" -ForegroundColor Cyan
Write-Host "   SAFE GITHUB AUTO-SYNC PIPELINE (Ainuyqn/laundrykita)          " -ForegroundColor Cyan
Write-Host "=================================================================" -ForegroundColor Cyan

# 1. Verifikasi Remote Origin & Struktur Branch Kolaborasi
$ErrorActionPreference = 'Continue'
$actualRemote = (& git remote get-url origin 2>$null | Out-String).Trim()
$actualBranch = (& git rev-parse --abbrev-ref HEAD 2>$null | Out-String).Trim()
$unmerged = (& git ls-files -u 2>$null | Out-String).Trim()
$ErrorActionPreference = 'Stop'

if ($actualRemote -ne $ExpectedRemote) {
    throw "ABORTED: Remote origin ($actualRemote) tidak sesuai dengan $ExpectedRemote!"
}

if ($actualBranch -notmatch $AllowedBranchPattern) {
    throw "ABORTED: Nama branch '$actualBranch' tidak sesuai standar kolaborasi LaundryKita (gunakan feat/*, fix/*, test/*, atau main)."
}

# 2. Periksa konflik Git / rebase yang menggantung
if ($unmerged) {
    throw "ABORTED: Terdeteksi konflik Git (unmerged files). Selesaikan konflik terlebih dahulu."
}

# 3. Verifikasi autentikasi GitHub CLI
$ghExe = 'C:\Program Files\GitHub CLI\gh.exe'
if (Test-Path $ghExe) {
    $ErrorActionPreference = 'Continue'
    & $ghExe auth status >$null 2>&1
    $ghOk = ($LASTEXITCODE -eq 0)
    $ErrorActionPreference = 'Stop'
    if (-not $ghOk) {
        throw "ABORTED: GitHub CLI belum terautentikasi. Jalankan 'gh auth login' terlebih dahulu."
    }
}

# 4. Periksa perubahan source code
$ErrorActionPreference = 'Continue'
$statusLines = @(& git status --porcelain)
$ErrorActionPreference = 'Stop'

if (-not $statusLines -or $statusLines.Count -eq 0) {
    Write-Host "[OK] Tidak ada perubahan baru. Working tree bersih pada branch '$actualBranch'." -ForegroundColor Green
    exit 0
}

Write-Host "[1/6] Memeriksa daftar file yang berubah pada branch '$actualBranch'..." -ForegroundColor Yellow
$changedFiles = @()
foreach ($line in $statusLines) {
    if (-not $line -or $line.Length -lt 4) { continue }
    $pathPart = $line.Substring(3).Trim().Trim('"')
    if ($pathPart -match ' -> ') {
        $pathPart = ($pathPart -split ' -> ')[-1].Trim('"')
    }
    if (Test-Path $pathPart -PathType Leaf) {
        $changedFiles += $pathPart
    } elseif (Test-Path $pathPart -PathType Container) {
        $ErrorActionPreference = 'Continue'
        $subFiles = @(& git ls-files --others --exclude-standard $pathPart)
        $ErrorActionPreference = 'Stop'
        $changedFiles += $subFiles
    }
}

# 5. Pemeriksaan Keamanan Ketat (Anti-.env, Secret, Binary, & Perubahan DB Berisiko)
Write-Host "[2/6] Menjalankan pemindaian keamanan (.env, secret, token, & operasi DB berisiko)..." -ForegroundColor Yellow
foreach ($f in $changedFiles) {
    if (-not $f) { continue }
    $norm = $f.Replace('\', '/')
    if ($norm -match '(^|/)\.env($|\.(?!example$|mysql\.example$))') {
        throw "SECURITY BLOCK: File environment rahasia terdeteksi ($norm)!"
    }
    if ($norm -match '\.(apk|aab|zip|jks|keystore|sqlite|sqlite3|db)$|(^|/)vendor/|(^|/)node_modules/|local\.properties$|key\.properties$') {
        throw "SECURITY BLOCK: File binary/kredensial/database lokal terlarang terdeteksi ($norm)!"
    }

    if ($norm -notmatch '\.(png|ico|wasm|ttf|otf|jpg|jpeg|webp)$' -and $norm -ne 'scripts/safe_github_sync.ps1' -and $norm -ne '.githooks/pre-commit' -and (Test-Path $f -PathType Leaf)) {
        $secretHit = Select-String -Path $f -Pattern 'ghp_[A-Za-z0-9]{20,}|gho_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|AIza[0-9A-Za-z\-_]{35}|APP_KEY=base64:\S+|-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY-----|^[<]{7} HEAD' -ErrorAction SilentlyContinue
        if ($secretHit) {
            throw "SECURITY BLOCK: Pola secret/token/conflict marker ditemukan pada $norm (baris $($secretHit[0].LineNumber))!"
        }
    }

    if ($norm -match 'database/migrations/.*\.php$' -and (Test-Path $f -PathType Leaf)) {
        $riskyDb = Select-String -Path $f -Pattern 'DROP\s+DATABASE|dropAllTables' -ErrorAction SilentlyContinue
        if ($riskyDb) {
            throw "DATABASE SAFETY BLOCK: Operasi database destruktif ditemukan pada $norm! Membutuhkan konfirmasi manual."
        }
    }
}
Write-Host "      Pemindaian keamanan LULUS (0 secret, 0 .env, 0 konflik)." -ForegroundColor Green

# 6. Menjalankan Analisis Statis & Pengujian Otomatis pada Modul yang Berubah
if (-not $SkipTests) {
    $allStatusText = ($statusLines -join "`n").Replace('\', '/')
    $mobileTouched = $allStatusText -match 'laundryflow_mobile/'
    $backendTouched = $allStatusText -match 'laundryflow_backend/'

    if ($mobileTouched) {
        Write-Host "[3/6] Menjalankan flutter analyze & flutter test pada laundryflow_mobile..." -ForegroundColor Yellow
        $env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'
        $env:ANDROID_HOME = 'C:\Users\deind\AppData\Local\Android\Sdk'
        $env:Path = "C:\src\flutter\bin;$env:Path"
        Push-Location (Join-Path $RepoRoot 'laundryflow_mobile')
        $ErrorActionPreference = 'Continue'
        try {
            & flutter analyze
            $analyzeCode = $LASTEXITCODE
            if ($analyzeCode -ne 0) { throw "ABORTED: flutter analyze gagal!" }

            & flutter test --reporter compact
            $testCode = $LASTEXITCODE
            if ($testCode -ne 0) { throw "ABORTED: flutter test gagal!" }
        } finally {
            $ErrorActionPreference = 'Stop'
            Pop-Location
        }
    }

    if ($backendTouched) {
        Write-Host "[3/6] Menjalankan Laravel Pint & PHPUnit pada laundryflow_backend..." -ForegroundColor Yellow
        Push-Location (Join-Path $RepoRoot 'laundryflow_backend')
        $ErrorActionPreference = 'Continue'
        try {
            & php .\vendor\bin\pint --test
            $pintCode = $LASTEXITCODE
            if ($pintCode -ne 0) { throw "ABORTED: Laravel Pint mendeteksi masalah format!" }

            & php artisan test
            $artisanCode = $LASTEXITCODE
            if ($artisanCode -ne 0) { throw "ABORTED: php artisan test gagal!" }
        } finally {
            $ErrorActionPreference = 'Stop'
            Pop-Location
        }
    }
}

# 7. Staging Aman & Commit
Write-Host "[4/6] Menambahkan perubahan aman ke Git staging & membuat commit..." -ForegroundColor Yellow
Invoke-GitChecked -Arguments @('add', '-A') -FailureMessage 'ABORTED: git add gagal'

$ErrorActionPreference = 'Continue'
$stagedFiles = @(& git diff --cached --name-only)
$ErrorActionPreference = 'Stop'

$stagedLeaks = $stagedFiles | Where-Object {
    $_ -match '(^|/)\.env($|\.(?!example$|mysql\.example$))|(^|/)vendor/|(^|/)node_modules/|\.(apk|aab|zip|jks|keystore|sqlite|db)$|local\.properties$|key\.properties$'
}
if ($stagedLeaks) {
    Invoke-GitChecked -Arguments @('reset') -FailureMessage 'Gagal mereset staging'
    throw "SECURITY ABORT: File terlarang masuk ke staging ($stagedLeaks)! Staging dibatalkan."
}

$stagedCount = ($stagedFiles | Where-Object { $_ } | Measure-Object).Count
if ($stagedCount -eq 0) {
    Write-Host "[OK] Tidak ada perubahan staged yang perlu di-commit." -ForegroundColor Green
    exit 0
}

Invoke-GitChecked -Arguments @('commit', '-m', $CommitMessage) -FailureMessage 'ABORTED: Gagal membuat Git commit'

# 8. Push Aman (TANPA --force) & Verifikasi SHA di Remote GitHub
Write-Host "[5/6] Mengirim (push) commit ke $ExpectedRemote (branch: $actualBranch)..." -ForegroundColor Yellow
Invoke-GitChecked -Arguments @('push', '-u', 'origin', $actualBranch) -FailureMessage "ABORTED: git push ke origin/$actualBranch gagal"

Write-Host "[6/6] Memverifikasi kesesuaian commit SHA di GitHub remote..." -ForegroundColor Yellow
$ErrorActionPreference = 'Continue'
$localSha = (& git rev-parse HEAD | Out-String).Trim()
$remoteLine = (& git ls-remote origin "refs/heads/$actualBranch" | Select-Object -First 1 | Out-String).Trim()
$ErrorActionPreference = 'Stop'

$remoteSha = ($remoteLine -split '\s+')[0].Trim()
if ($localSha -ne $remoteSha) {
    throw "VERIFICATION FAILED: Local SHA ($localSha) tidak cocok dengan Remote SHA ($remoteSha)!"
}

Write-Host ""
Write-Host "=================================================================" -ForegroundColor Green
Write-Host " SINKRONISASI GITHUB BERHASIL & TERVERIFIKASI!" -ForegroundColor Green
Write-Host " Repository : https://github.com/Ainuyqn/laundrykita" -ForegroundColor Cyan
Write-Host " Branch     : $actualBranch" -ForegroundColor Cyan
Write-Host " Commit SHA : $localSha ($stagedCount file diperbarui)" -ForegroundColor Cyan
if ($actualBranch -ne 'main') {
    Write-Host " Buat PR    : https://github.com/Ainuyqn/laundrykita/pull/new/$actualBranch" -ForegroundColor Yellow
}
Write-Host "=================================================================" -ForegroundColor Green
