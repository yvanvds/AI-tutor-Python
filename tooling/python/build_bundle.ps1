#!/usr/bin/env pwsh
# Build the bundled Python interpreter that ships with Python Teacher.
# Reads tooling/python/manifest.toml; produces build/python_bundle/.
# See PYTHON_IMPLEMENTATION.md section 4.1 for context.
#
# The interpreter is python.org's CPython, extracted by the Python install
# manager (`py install --target`, #353). python.org signs python.exe, the
# python3*.dll, the stdlib .pyd and Tcl/Tk with the Python Software Foundation
# certificate, which Smart App Control requires; the build fails if the
# interpreter files in the bundle lack a valid signature.
#
# Idempotent: if build/python_bundle/MANIFEST_LOCK.json already records
# the same python.org version + package set as the manifest, only
# python/Lib/turtle.cfg is (re)written and the signature check and the
# import verification (verify_bundle.py) are re-run; nothing is rebuilt.

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# Keep the bundle hermetic: ignore the user's per-user site-packages
# (e.g. %APPDATA%\Roaming\Python\Python314\site-packages from a co-installed
# system Python). Without this, pip would skip installing packages already
# present in user-site, leaving them out of the bundle.
$env:PYTHONNOUSERSITE = '1'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$RepoRoot  = (Resolve-Path (Join-Path $ScriptDir '..\..')).Path
$ManifestFile = Join-Path $ScriptDir 'manifest.toml'
$CacheDir     = Join-Path $ScriptDir '.cache'
$BundleDir    = Join-Path $RepoRoot  'build\python_bundle'
$PythonDir    = Join-Path $BundleDir 'python'
$PythonExe    = Join-Path $PythonDir 'python.exe'
$LockFile     = Join-Path $BundleDir 'MANIFEST_LOCK.json'
$VerifyScript = Join-Path $ScriptDir 'verify_bundle.py'
$TurtleCfg    = Join-Path $PythonDir 'Lib\turtle.cfg'

# Where the install manager keeps the runtime zip it downloads: inside this
# repo's cache instead of the user's own %LocalAppData%\Python\_cache. It gets
# there through a --config override for this one call; the user's install
# manager configuration is never changed.
$PyManagerDownloads = Join-Path $CacheDir 'pymanager'
$PyManagerConfig    = Join-Path $CacheDir 'pymanager.json'

# Recorded in MANIFEST_LOCK.json. A lock without it predates #353 (an
# unsigned python-build-standalone bundle) and never counts as a cache hit.
$InterpreterSource = 'python.org'

# Defaults the turtle module reads at import time from turtle.cfg next to
# turtle.py (#180). The stock shape is 'classic', a small arrowhead; students
# starting "Tekenen met turtle" expect a turtle. A turtle.cfg in the working
# directory still wins over this one. Every other setting stays the module's.
$TurtleCfgContent = "shape = turtle`ntitle = Turtle`n"

function Read-Manifest {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { throw "Manifest not found: $Path" }
    $section = ''
    $result  = @{}
    foreach ($raw in Get-Content -LiteralPath $Path -Encoding UTF8) {
        $line = $raw.Trim()
        if (-not $line -or $line.StartsWith('#')) { continue }
        if ($line -match '^\[(?<s>[^\]]+)\]$') {
            $section = $Matches.s
            if (-not $result.ContainsKey($section)) { $result[$section] = @{} }
            continue
        }
        if ($line -match '^(?<k>[A-Za-z_][A-Za-z0-9_-]*)\s*=\s*"(?<v>[^"]*)"\s*(#.*)?$') {
            if (-not $section) { throw "manifest.toml: key '$($Matches.k)' outside any [section]" }
            $result[$section][$Matches.k] = $Matches.v
        }
    }
    return $result
}

function Write-Step { param([string]$msg) Write-Host "[build_bundle] $msg" }

# The Python install manager from python.org. `pymanager` always is the
# manager; `py` is too, unless the legacy py.exe launcher of the old installer
# shadows it, so check what answers before using it.
function Get-PyManager {
    foreach ($name in 'pymanager', 'py') {
        $cmd = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue |
            Select-Object -First 1
        if (-not $cmd) { continue }
        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            $banner = (& $cmd.Source help 2>$null | Select-Object -First 1) -as [string]
        } finally {
            $ErrorActionPreference = $prevEap
        }
        if ($banner -match 'Python install(ation)? manager') { return $cmd.Source }
    }
    throw ("The Python install manager from python.org is required to build the bundle " +
        "('py install --target' extracts the signed python.org runtime), but neither " +
        "'pymanager' nor a 'py' that is the install manager was found on PATH. Install " +
        "'Python Install Manager' from the Microsoft Store or from " +
        "https://www.python.org/downloads/windows/, open a new terminal and run this script again.")
}

# Write python/Lib/turtle.cfg. ASCII, no BOM: turtle's config parser reads the
# file as plain text, so a BOM would glue itself to the first key and the
# shape would silently stay 'classic' (Windows PowerShell 5.1 writes a BOM for
# -Encoding utf8). Runs on the cache-hit path too, so a bundle built before
# #180 gets the file without a rebuild.
function Write-TurtleConfig {
    Write-Step "Writing $TurtleCfg (shape = turtle)"
    [System.IO.File]::WriteAllText($TurtleCfg, $TurtleCfgContent, [System.Text.Encoding]::ASCII)
}

# Smart App Control blocks an unsigned python.exe / python3*.dll / _tkinter.pyd
# the moment it loads (#353). Fail the build rather than ship one. pythonw.exe
# is checked too: the app does not start it, but it is part of the same
# signed runtime, so an unsigned one means the runtime came from elsewhere.
function Test-InterpreterSignatures {
    $files = @(
        Join-Path $PythonDir 'python.exe'
        Join-Path $PythonDir 'pythonw.exe'
        Join-Path $PythonDir 'DLLs\_tkinter.pyd'
    )
    $dlls = @(Get-ChildItem -LiteralPath $PythonDir -Filter 'python3*.dll' -File)
    if ($dlls.Count -eq 0) { throw "No python3*.dll in $PythonDir" }
    $files += @($dlls | ForEach-Object { $_.FullName })

    $bad = @()
    foreach ($file in $files) {
        if (-not (Test-Path -LiteralPath $file)) { $bad += "$file (missing)"; continue }
        $sig = Get-AuthenticodeSignature -LiteralPath $file
        if ($sig.Status -ne 'Valid') {
            $bad += "$([System.IO.Path]::GetFileName($file)) ($($sig.Status))"
        }
    }
    if ($bad.Count -gt 0) {
        throw ("Interpreter files without a valid signature (Smart App Control would block them, #353): " +
            ($bad -join ', '))
    }
    Write-Step "Signatures valid: $(($files | ForEach-Object { [System.IO.Path]::GetFileName($_) }) -join ', ')"
}

# Launchers the app never starts, removed so there is less unsigned code to
# ship (#353): the console-script .exe files pip writes to Scripts\ (f2py,
# fonttools, ...), pip's own launcher templates in pip\_vendor\distlib\ and the
# Tcl extension build helper in tcl\nmake\. Students never run pip
# (packages/py_runner/README.md), so pip needs no launchers in the bundle.
function Remove-UnusedLaunchers {
    $dirs = @(
        Join-Path $PythonDir 'Scripts'
        Join-Path $PythonDir 'Lib\site-packages\pip\_vendor\distlib'
        Join-Path $PythonDir 'tcl\nmake'
    )
    $removed = 0
    foreach ($dir in $dirs) {
        if (-not (Test-Path -LiteralPath $dir)) { continue }
        foreach ($exe in @(Get-ChildItem -LiteralPath $dir -Filter '*.exe' -File)) {
            Remove-Item -LiteralPath $exe.FullName -Force
            $removed++
        }
    }
    $scripts = Join-Path $PythonDir 'Scripts'
    if ((Test-Path -LiteralPath $scripts) -and -not (Get-ChildItem -LiteralPath $scripts -Force)) {
        Remove-Item -LiteralPath $scripts -Force
    }
    Write-Step "Removed $removed unused launcher(s) (Scripts\*.exe, pip's distlib, tcl\nmake)"
}

# Run tooling/python/verify_bundle.py with the bundled interpreter. Every
# [packages] key plus every module in [verify].stdlib must import, Tcl/Tk must
# start (turtle), a new turtle must be a turtle (turtle.cfg, #180), and
# matplotlib must render via Agg. Throws on failure so a broken bundle never
# reaches the installer.
function Test-Bundle {
    param([string[]]$Modules)
    if (-not (Test-Path -LiteralPath $VerifyScript)) { throw "Verify script not found: $VerifyScript" }
    Write-Step "Verifying bundle imports: $($Modules -join ', ')"
    & $PythonExe -s -X utf8 $VerifyScript @Modules
    if ($LASTEXITCODE -ne 0) { throw "Bundle verification failed (exit $LASTEXITCODE)" }
}

# --- Parse + validate manifest -------------------------------------------------

$cfg = Read-Manifest -Path $ManifestFile
if (-not $cfg.ContainsKey('python'))   { throw "manifest.toml: missing [python] section" }
if (-not $cfg.ContainsKey('packages')) { throw "manifest.toml: missing [packages] section" }

$python = $cfg['python']
$pkgs   = $cfg['packages']

if (-not $python.ContainsKey('version') -or -not $python['version']) {
    throw "manifest.toml [python] is missing required key 'version'"
}
$pyVersion = $python['version']
if ($pyVersion -notmatch '^\d+\.\d+\.\d+$') {
    throw "manifest.toml [python].version must be an exact python.org release like 3.14.4, got '$pyVersion'"
}
# The install manager's tag for exactly this release, 64-bit: every python.org
# package lists "<version>-64" among the tags it installs for. The suffix pins
# x64 also on an ARM64 build machine, where the default would be -arm64.
$pyTag = "$pyVersion-64"

if ($pkgs.Count -eq 0) {
    throw "manifest.toml [packages] is empty; expected at least one package"
}

# Modules that must import from the finished bundle: every package plus the
# stdlib extras (tkinter/turtle) from [verify].
$verifyModules = @($pkgs.Keys | Sort-Object)
if ($cfg.ContainsKey('verify') -and $cfg['verify'].ContainsKey('stdlib')) {
    $verifyModules += @($cfg['verify']['stdlib'] -split '\s+' | Where-Object { $_ })
}

# --- Idempotency: skip if lock file matches ------------------------------------

if ((Test-Path -LiteralPath $LockFile) -and (Test-Path -LiteralPath $PythonExe)) {
    try {
        $lock = Get-Content -LiteralPath $LockFile -Raw -Encoding UTF8 | ConvertFrom-Json
        $lockSource = $lock.python.PSObject.Properties['source']
        $sameInterp = ($null -ne $lockSource) -and
                      ($lockSource.Value -eq $InterpreterSource) -and
                      ($lock.python.version -eq $pyVersion)
        $samePkgs = $true
        $lockNames = @($lock.packages.PSObject.Properties.Name) | Sort-Object
        $cfgNames  = @($pkgs.Keys) | Sort-Object
        if (($lockNames -join ',') -ne ($cfgNames -join ',')) {
            $samePkgs = $false
        } else {
            foreach ($name in $cfgNames) {
                if ($lock.packages.$name.requested -ne $pkgs[$name]) { $samePkgs = $false; break }
            }
        }
        if ($sameInterp -and $samePkgs) {
            Write-Step "Bundle already matches manifest (cache hit); re-verifying."
            Write-TurtleConfig
            Test-InterpreterSignatures
            Test-Bundle -Modules $verifyModules
            Write-Step "Nothing to rebuild."
            exit 0
        }
        if (-not $sameInterp) {
            Write-Step "Bundle interpreter differs from python.org $pyVersion; rebuilding."
        }
    } catch {
        Write-Step "Lock file unreadable or bundle check failed ($($_.Exception.Message)); rebuilding."
    }
}

# --- Extract the python.org runtime with the install manager -------------------

$pyManager = Get-PyManager
Write-Step "Python install manager: $pyManager"

New-Item -ItemType Directory -Force -Path $PyManagerDownloads | Out-Null
# No BOM: the install manager parses this with Python's json module.
$pyManagerJson = @{ download_dir = $PyManagerDownloads } | ConvertTo-Json
[System.IO.File]::WriteAllText($PyManagerConfig, $pyManagerJson, (New-Object System.Text.UTF8Encoding($false)))

if (Test-Path -LiteralPath $BundleDir) {
    Write-Step "Removing existing $BundleDir ..."
    Remove-Item -LiteralPath $BundleDir -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $BundleDir | Out-Null

# --target extracts the runtime into a folder without installing it: no
# registry entry, no shortcut, no PATH change. The manager checks the signed
# python.org index and the zip's sha256 before it extracts anything; the zip
# is cached in $PyManagerDownloads. -y answers its confirmation prompts.
Write-Step "Extracting python.org Python $pyTag to $PythonDir ..."
& $pyManager install -y "--config=$PyManagerConfig" "--target=$PythonDir" $pyTag
if ($LASTEXITCODE -ne 0) { throw "py install --target failed (exit $LASTEXITCODE)" }

if (-not (Test-Path -LiteralPath $PythonExe)) {
    throw "Expected $PythonExe after 'py install --target'; the runtime layout may have changed"
}
$actualVersion = (& $PythonExe -s -c "import platform; print(platform.python_version())" | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or $actualVersion -ne $pyVersion) {
    throw "Extracted runtime reports Python '$actualVersion', manifest asks for $pyVersion"
}

Test-InterpreterSignatures

# The python.org runtime carries the HTML documentation (~80 MB). Nothing in
# the app opens it, and the bundle never had it before #353.
$docDir = Join-Path $PythonDir 'Doc'
if (Test-Path -LiteralPath $docDir) {
    Write-Step "Removing $docDir (offline HTML docs) ..."
    Remove-Item -LiteralPath $docDir -Recurse -Force
}

Write-TurtleConfig

# --- pip install pinned packages ----------------------------------------------

# pip comes with the python.org runtime (Lib\site-packages\pip), so no
# ensurepip step is needed.
$pkgArgs = foreach ($name in ($pkgs.Keys | Sort-Object)) { "$name==$($pkgs[$name])" }
Write-Step "Installing packages: $($pkgArgs -join ', ')"
# -s: also belt-and-braces against user-site leakage during install.
& $PythonExe -s -m pip install --no-warn-script-location --disable-pip-version-check @pkgArgs
if ($LASTEXITCODE -ne 0) { throw "pip install failed (exit $LASTEXITCODE)" }

Remove-UnusedLaunchers

# --- Pre-compile to .pyc (best-effort, non-fatal) -----------------------------

Write-Step "Pre-compiling to .pyc ..."
& $PythonExe -s -m compileall -q $PythonDir
if ($LASTEXITCODE -ne 0) {
    Write-Warning "[build_bundle] compileall reported errors (exit $LASTEXITCODE) - non-fatal."
}

# --- Verify the bundle is usable ------------------------------------------------

Test-Bundle -Modules $verifyModules

# --- Resolve installed versions ------------------------------------------------

$resolvedPkgs = [ordered]@{}
foreach ($name in ($pkgs.Keys | Sort-Object)) {
    $installed = $null
    $showOutput = & $PythonExe -s -m pip show --disable-pip-version-check $name
    if ($LASTEXITCODE -eq 0) {
        foreach ($line in $showOutput) {
            if ($line -match '^Version:\s*(.+)$') { $installed = $Matches[1].Trim(); break }
        }
    }
    $resolvedPkgs[$name] = [ordered]@{
        requested = $pkgs[$name]
        installed = $installed
    }
}

# --- Write MANIFEST_LOCK.json --------------------------------------------------

$lockData = [ordered]@{
    python = [ordered]@{
        version = $pyVersion
        source  = $InterpreterSource
        tag     = $pyTag
    }
    packages = $resolvedPkgs
    built_at = (Get-Date).ToUniversalTime().ToString('o')
}
$lockData | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $LockFile -Encoding utf8

Write-Step "Done. Bundle at $BundleDir"
