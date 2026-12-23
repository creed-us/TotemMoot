<#
.SYNOPSIS
    Exports Totem Moot to the WoW: Forever AddOns folder.

.DESCRIPTION
    Checks the Lua, runs the tests, then replaces <AddOns>\TotemMoot with exactly the files
    the TOC loads. No other addon folder is touched. In game, type /reload; restart the game
    if a file was added or the TOC changed.

.PARAMETER Probe
    Exports the in-game test addon (TotemMootProbe) as well.

.PARAMETER RemoveProbe
    Deletes the exported test addon and stops.

.PARAMETER AddOns
    The AddOns folder to export to.

.EXAMPLE
    .\tools\Deploy.ps1 -Probe
#>
[CmdletBinding()]
param(
    [switch] $Probe,
    [switch] $RemoveProbe,
    [string] $AddOns = 'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns',
    [string] $LuaDir = 'C:\Program Files (x86)\Lua\5.1'
)

Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent

# Deletes an exported addon folder, but only one that is recognisably ours.
function Remove-Export([string] $Name) {
    $target = Join-Path $AddOns $Name
    if (-not (Test-Path -LiteralPath $target)) { return }

    $item = Get-Item -LiteralPath $target -Force
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "$target is a link, not a normal folder. Remove it yourself, then export again."
    }
    if (-not (Test-Path -LiteralPath (Join-Path $target "$Name.toc"))) {
        throw "$target exists but has no $Name.toc, so it may not be ours. Nothing was changed."
    }
    Remove-Item -LiteralPath $target -Recurse -Force
}

# The files a TOC loads, relative to its folder.
function Get-TocFile([string] $Toc) {
    Get-Content -LiteralPath $Toc |
        ForEach-Object { $_.Trim() } |
        Where-Object { $_ -and -not $_.StartsWith('#') }
}

function Export-AddOn([string] $Name, [string] $Source) {
    $toc = Join-Path $Source "$Name.toc"
    $files = @(Get-TocFile $toc)

    # Check everything before the old export is removed.
    foreach ($file in $files) {
        $path = Join-Path $Source $file
        if (-not (Test-Path -LiteralPath $path)) { throw "$Name.toc lists $file, which does not exist." }
        if ($path -like '*.lua') {
            & (Join-Path $LuaDir 'luac.exe') -p $path
            if ($LASTEXITCODE -ne 0) { throw "Syntax error in $file. Nothing was exported." }
        }
    }

    Remove-Export $Name
    $target = Join-Path $AddOns $Name
    foreach ($file in $files) {
        $destination = Join-Path $target $file
        New-Item -ItemType Directory -Force (Split-Path $destination -Parent) | Out-Null
        Copy-Item -LiteralPath (Join-Path $Source $file) -Destination $destination
    }

    # Artwork isn't listed in the TOC.
    $media = Join-Path $Source 'Media'
    if (Test-Path -LiteralPath $media) { Copy-Item -LiteralPath $media -Destination $target -Recurse }

    # The packager fills in the version on release; mark local exports so they stand out.
    $stamp = 'dev ' + (Get-Date -Format 'yyyy-MM-dd HH:mm')
    $text = [IO.File]::ReadAllText($toc).Replace('@project-version@', $stamp)
    [IO.File]::WriteAllText((Join-Path $target "$Name.toc"), $text)
    Write-Host "Exported $Name ($($files.Count) files) to $target"
}

if (-not (Test-Path -LiteralPath $AddOns)) { throw "AddOns folder not found: $AddOns" }

if ($RemoveProbe) {
    Remove-Export 'TotemMootProbe'
    Write-Host 'The test addon is removed. Its saved results are kept.'
    return
}

Push-Location $root
try {
    & (Join-Path $LuaDir 'lua.exe') tests/run_tests.lua
    if ($LASTEXITCODE -ne 0) { throw 'Tests failed. Nothing was exported.' }
}
finally { Pop-Location }

Export-AddOn 'TotemMoot' $root
if ($Probe) { Export-AddOn 'TotemMootProbe' (Join-Path $root 'tools\Probe') }
