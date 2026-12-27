[CmdletBinding()]
param(
    [string]$FlutterPath = 'flutter',
    [string]$ReleaseDate = '2026-11-16',
    [ValidatePattern('^[a-zA-Z0-9_-]{1,24}$')]
    [string]$Variant,
    [switch]$SkipBuild
)
$ErrorActionPreference = 'Stop'
$date = [DateTime]::ParseExact($ReleaseDate, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
$root = (Resolve-Path -LiteralPath (Split-Path $PSScriptRoot -Parent)).Path
$release = Join-Path $root 'build\windows\x64\runner\Release'
$dist = Join-Path $root 'dist'
$archive = Join-Path $dist ('archive\windows\' + $date.ToString('yyyy-MM-dd'))
$suffix = if ($Variant) { '-' + $Variant } else { '' }
$zipPath = Join-Path $archive ('NetTest-windows-x64-' + $date.ToString('yyyyMMdd') + $suffix + '.zip')
if ((Test-Path -LiteralPath $zipPath) -or (Test-Path -LiteralPath "$zipPath.sha256")) {
    throw "Refusing to overwrite an existing release: $zipPath"
}
Push-Location -LiteralPath $root
try {
    if (-not $SkipBuild) {
        Get-Command -Name $FlutterPath -ErrorAction Stop | Out-Null
        & $FlutterPath build windows --release
        if ($LASTEXITCODE -ne 0) { throw 'Windows release build failed' }
    }
    $required = @('nettest.exe', 'flutter_windows.dll', 'libssl-3.dll', 'libcrypto-3.dll',
        'data/app.so', 'data/icudtl.dat', 'data/flutter_assets/NOTICES.Z')
    foreach ($name in $required) {
        if (-not (Test-Path -LiteralPath (Join-Path $release $name) -PathType Leaf)) {
            throw "Missing release runtime: $name"
        }
    }
    if (Test-Path -LiteralPath (Join-Path $release 'nettest.instance.json')) {
        throw 'Do not package a child-instance bundle as the main release'
    }
    # Built from code points: Windows PowerShell 5.1 reads this BOM-less file in the
    # ANSI code page (e.g. GBK), which would corrupt a literal Chinese file name.
    $notesName = (-join [char[]](0x4F7F, 0x7528, 0x8BF4, 0x660E)) + '.md'
    $documents = @{
        $notesName = (Join-Path $root "docs\releases\$ReleaseDate$suffix.md")
        'LICENSE.txt' = (Join-Path $root 'LICENSE')
        'CHANGELOG.md' = (Join-Path $root 'CHANGELOG.md')
        'THIRD_PARTY_NOTICES.md' = (Join-Path $root 'THIRD_PARTY_NOTICES.md')
        'OPENSSL_README.txt' = (Join-Path $root 'windows\openssl\README.txt')
        'OpenSSL-LICENSE.txt' = (Join-Path $root 'windows\openssl\LICENSE.txt')
    }
    foreach ($document in $documents.Values) {
        if (-not (Test-Path -LiteralPath $document -PathType Leaf)) { throw "Missing document: $document" }
    }
    New-Item -ItemType Directory -Path $archive -Force | Out-Null
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    # The release executable may already have been run locally. Package only
    # runtime files, never portable history, sidecar locks or other local data.
    $zip = [IO.Compression.ZipFile]::Open($zipPath, [IO.Compression.ZipArchiveMode]::Create)
    try {
        $runtime = @(Get-ChildItem -LiteralPath $release -File | Where-Object {
            $_.Extension -eq '.dll' -or $_.Name -in @('nettest.exe', 'native_assets.json')
        }) + @(Get-ChildItem -LiteralPath (Join-Path $release 'data') -File -Recurse -Force)
        foreach ($file in $runtime) {
            $relative = $file.FullName.Substring($release.Length + 1).Replace('\', '/')
            [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $file.FullName, $relative) | Out-Null
        }
        foreach ($name in $documents.Keys) {
            [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $documents[$name], $name) | Out-Null
        }
    }
    finally { $zip.Dispose() }
    $zip = [IO.Compression.ZipFile]::OpenRead($zipPath)
    try {
        foreach ($name in $required) {
            $entry = $zip.Entries | Where-Object { $_.FullName.Replace('\', '/') -eq $name } | Select-Object -First 1
            if ($null -eq $entry) { throw "Missing ZIP entry: $name" }
            $stream = $entry.Open()
            $sha = [Security.Cryptography.SHA256]::Create()
            try { $actual = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '') }
            finally { $stream.Dispose(); $sha.Dispose() }
            $expected = (Get-FileHash -LiteralPath (Join-Path $release $name) -Algorithm SHA256).Hash
            if ($actual -ne $expected) { throw "Runtime differs in ZIP: $name" }
        }
        foreach ($name in $documents.Keys) {
            if ($null -eq ($zip.Entries | Where-Object { $_.FullName -ceq $name } | Select-Object -First 1)) {
                throw "Missing ZIP document entry: $name"
            }
        }
    }
    finally { $zip.Dispose() }
    $hash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
    [IO.File]::WriteAllText("$zipPath.sha256", "$hash  $([IO.Path]::GetFileName($zipPath))`n",
        [Text.UTF8Encoding]::new($false))
    Write-Output "Created: $zipPath"
    Write-Output "SHA-256: $hash"
}
finally { Pop-Location }
