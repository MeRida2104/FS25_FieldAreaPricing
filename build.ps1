<#
.SYNOPSIS
    Baut FS25_FieldAreaPricing.zip aus dem Projektordner.

.DESCRIPTION
    In die ZIP kommen nur die Dateien aus der Whitelist ($Include): modDesc.xml, das Icon
    und die Ordner scripts/ und languages/. reference/, CLAUDE.md, .git, README.md, build.ps1 und alte
    ZIPs landen dadurch nie im Archiv. Zur Sicherheit prueft das Skript das zusaetzlich.

    Die ZIP wird ueber System.IO.Compression mit "/" als Pfadtrenner gebaut.
    Compress-Archive unter Windows PowerShell 5.1 schreibt "\" in die Pfade, die das Spiel
    eventuell nicht findet.

    Hinweis: Diese Datei ist absichtlich reines ASCII (keine Umlaute), weil Windows
    PowerShell 5.1 Skripte ohne BOM nicht als UTF-8 liest.

.PARAMETER OutputDir
    Zielordner fuer die ZIP. Standard: Projektordner.

.EXAMPLE
    .\build.ps1
#>
[CmdletBinding()]
param(
    [string]$OutputDir = ''
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# $PSScriptRoot ist in Windows PowerShell 5.1 im param-Block leer, daher erst hier auswerten
if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = $PSScriptRoot
}

$modName = 'FS25_FieldAreaPricing'
$root    = (Resolve-Path -LiteralPath $PSScriptRoot).Path.TrimEnd('\', '/')
$zipPath = Join-Path (Resolve-Path -LiteralPath $OutputDir).Path "$modName.zip"

# Whitelist: nur diese Dateien und Ordner kommen in die ZIP
$Include = @(
    'modDesc.xml',
    'icon_FieldAreaPricing.dds',
    'scripts',
    'languages'
)

# Sicherheitsnetz: Pfade (relativ, mit "/"), die niemals in der ZIP landen duerfen
$Forbidden = @(
    '^reference/',
    '^\.git(/|$)',
    '^CLAUDE\.md$',
    '\.zip$',
    '^build\.ps1$'
)

Write-Host "Baue $modName.zip aus $root"

# --- Dateien sammeln -------------------------------------------------------
$entries = New-Object System.Collections.Generic.List[object]
foreach ($item in $Include) {
    $path = Join-Path $root $item
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Fehlt im Projektordner: $item"
    }
    $fsItem = Get-Item -LiteralPath $path
    if ($fsItem.PSIsContainer) {
        $files = @(Get-ChildItem -LiteralPath $path -Recurse -File)
    } else {
        $files = @($fsItem)
    }
    foreach ($file in $files) {
        $relative = $file.FullName.Substring($root.Length).TrimStart('\', '/') -replace '\\', '/'
        foreach ($pattern in $Forbidden) {
            if ($relative -match $pattern) {
                throw "Verbotene Datei waere in der ZIP gelandet: $relative"
            }
        }
        $entries.Add([pscustomobject]@{ FullName = $file.FullName; Relative = $relative })
    }
}

if ($entries.Count -eq 0) {
    throw 'Keine Dateien gefunden.'
}

# --- Plausibilitaetspruefungen --------------------------------------------
$modDescPath = Join-Path $root 'modDesc.xml'
try {
    [xml]$modDesc = Get-Content -LiteralPath $modDescPath -Raw -Encoding UTF8
} catch {
    throw "modDesc.xml ist kein gueltiges XML: $($_.Exception.Message)"
}

$relativeNames = @($entries | ForEach-Object { $_.Relative })

$iconFile = [string]$modDesc.modDesc.iconFilename
if ([string]::IsNullOrWhiteSpace($iconFile) -or ($relativeNames -notcontains $iconFile)) {
    throw "Icon aus modDesc.xml fehlt in der ZIP: '$iconFile'"
}

foreach ($sourceFile in @($modDesc.modDesc.extraSourceFiles.sourceFile)) {
    $name = [string]$sourceFile.filename
    if ($relativeNames -notcontains $name) {
        throw "sourceFile aus modDesc.xml fehlt in der ZIP: '$name'"
    }
}

$l10nPrefix = [string]$modDesc.modDesc.l10n.filenamePrefix
if (-not [string]::IsNullOrWhiteSpace($l10nPrefix)) {
    # Guidelines 8.2: Texte mindestens auf Englisch und Deutsch, dazu Französisch
    foreach ($lang in @('en', 'de', 'fr')) {
        $name = "{0}_{1}.xml" -f $l10nPrefix, $lang
        if ($relativeNames -notcontains $name) {
            throw "Sprachdatei aus modDesc.xml fehlt in der ZIP: '$name'"
        }
        try {
            [xml]$null = Get-Content -LiteralPath (Join-Path $root $name) -Raw -Encoding UTF8
        } catch {
            throw "$name ist kein gueltiges XML: $($_.Exception.Message)"
        }
    }
}

Write-Host ("modDesc.xml: Version {0}, descVersion {1}" -f $modDesc.modDesc.version, $modDesc.modDesc.descVersion)

# --- ZIP bauen ---------------------------------------------------------------
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

if (Test-Path -LiteralPath $zipPath) {
    Remove-Item -LiteralPath $zipPath -Force
}

$zip = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($entry in $entries) {
        [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
            $zip, $entry.FullName, $entry.Relative, [System.IO.Compression.CompressionLevel]::Optimal)
        Write-Host "  + $($entry.Relative)"
    }
} finally {
    $zip.Dispose()
}

$size = (Get-Item -LiteralPath $zipPath).Length
Write-Host ("Fertig: {0} ({1} Dateien, {2:N0} Bytes)" -f $zipPath, $entries.Count, $size)
