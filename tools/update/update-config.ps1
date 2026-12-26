# Called by Update-mpv.cmd, which sets SRC, CFG and BACK. ASCII only for PowerShell 5.1.
#   plan   compare CFG with the package, ask about edited files, write updated-files.txt
#   apply  back up, copy and verify the files in updated-files.txt
param([Parameter(Mandatory = $true)][ValidateSet('plan', 'apply')][string]$Mode)
$ErrorActionPreference = 'Stop'
$list = Join-Path $env:BACK 'updated-files.txt'
$new = Join-Path $env:SRC 'config'
$old = Join-Path $env:BACK 'config'

function Get-Hash([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}

# versions.txt holds text hashes without CR, so CRLF copies match as well.
function Get-HashWithoutCR([string]$Path) {
    $latin1 = [Text.Encoding]::GetEncoding(28591)
    $text = $latin1.GetString([IO.File]::ReadAllBytes($Path)).Replace([string][char]13, '')
    $sha = [Security.Cryptography.SHA256]::Create()
    [BitConverter]::ToString($sha.ComputeHash($latin1.GetBytes($text))).Replace('-', '')
}

function Copy-Config([string]$From, [string]$To) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($To))
    Copy-Item -LiteralPath $From -Destination $To -Force
}

if ($Mode -eq 'plan') {
    $known = @{}
    foreach ($line in (Get-Content -LiteralPath (Join-Path $env:SRC 'versions.txt'))) { $known[$line] = $true }
    $write = @()
    $added = 0
    $kept = 0
    foreach ($file in (Get-Content -LiteralPath (Join-Path $env:SRC 'files.txt'))) {
        $dest = Join-Path $env:CFG $file
        if (Test-Path -LiteralPath $dest -PathType Container) { throw "A folder is in the way: $dest" }
        if (-not (Test-Path -LiteralPath $dest)) {
            $write += $file
            $added++
            continue
        }
        $hash = Get-Hash $dest
        if ($hash -eq (Get-Hash (Join-Path $new $file))) { continue }
        if (-not $known["$hash  $file"] -and -not $known["$(Get-HashWithoutCR $dest)  $file"]) {
            Write-Host -NoNewline "You edited $file. Overwrite it with the new version? [y/N] "
            # Drop keys pressed earlier, such as Enter after the Y/N menu, so they do not answer here.
            if (-not [Console]::IsInputRedirected) {
                while ([Console]::KeyAvailable) { [void][Console]::ReadKey($true) }
            }
            if ((Read-Host) -ne 'y') {
                Write-Host "  Kept. The new version is in $(Join-Path $new $file)"
                $kept++
                continue
            }
        }
        $write += $file
    }
    [IO.File]::WriteAllLines($list, [string[]]$write)
    Write-Host "Configuration: $added new, $($write.Count - $added) to update, $kept kept."
    exit 0
}

$write = @(Get-Content -LiteralPath $list)
# robocopy /XJ skips junctions, so back up anything it missed before the first write.
foreach ($file in $write) {
    $dest = Join-Path $env:CFG $file
    $copy = Join-Path $old $file
    if ((Test-Path -LiteralPath $dest) -and -not (Test-Path -LiteralPath $copy)) { Copy-Config $dest $copy }
}
foreach ($file in $write) {
    $from = Join-Path $new $file
    $dest = Join-Path $env:CFG $file
    Copy-Config $from $dest
    if ((Get-Hash $dest) -ne (Get-Hash $from)) { throw "Not updated: $dest" }
}
# local.conf belongs to the user. Create it once and never overwrite it.
$local = Join-Path $env:CFG 'local.conf'
if (-not (Test-Path -LiteralPath $local)) { Copy-Config (Join-Path $new 'local.conf.example') $local }
Write-Host "Configuration: $($write.Count) files written."
