param([switch]$TestProfile,[switch]$Compare)
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
$target = if ($TestProfile) { '.test-profile/extensions/animation-monitor' } else { 'dist/animation-monitor' }
New-Item -ItemType Directory -Force -Path $target | Out-Null
Copy-Item -LiteralPath 'extension/package.json','extension/FONT-LICENSE.txt' -Destination $target -Force
$parts = foreach ($name in 'Timeline','Library','Monitor','Grid','Glyphs','Pixels','Reflection','Controls','Toolbar','Actions','Window') {
    $source = Get-Content -Raw -Encoding UTF8 -LiteralPath "extension/$($name.ToLowerInvariant()).lua"
    "local $name = (function()`n$source`nend)()"
}
$parts += Get-Content -Raw -Encoding UTF8 -LiteralPath 'extension/entry.lua'
if ($TestProfile) {
    if ($Compare) {
        $release=[IO.Compression.ZipFile]::OpenRead((Join-Path $PSScriptRoot 'dist/AnimationMonitor-0.1.0.aseprite-extension'))
        try {
            $reader=[IO.StreamReader]::new($release.GetEntry('main.lua').Open())
            try { $old=$reader.ReadToEnd() } finally { $reader.Dispose() }
        } finally { $release.Dispose() }
        $parts += "local function legacyWindow()`nlocal init,exit`n$old`nreturn Window.new(Monitor,Timeline)`nend"
    } else {
        $parts += 'local legacyWindow=nil'
    }
    $fixture=Get-Content -Raw -Encoding UTF8 -LiteralPath 'tests/fixture.lua'
    $parts += "local fixture = (function()`n$fixture`nend)()"
    $parts += Get-Content -Raw -Encoding UTF8 -LiteralPath 'tests/gui.lua'
    $parts += Get-Content -Raw -Encoding UTF8 -LiteralPath 'tests/controls_gui.lua'
}
[System.IO.File]::WriteAllText((Join-Path $PSScriptRoot "$target/main.lua"),($parts -join "`n"),[System.Text.UTF8Encoding]::new($false))
if (!$TestProfile) {
    $version = (Get-Content -Raw -LiteralPath 'extension/package.json' | ConvertFrom-Json).version
    $file = Join-Path $PSScriptRoot "dist/AnimationMonitor-$version.aseprite-extension"
    $output = [System.IO.File]::Create($file)
    try {
        $zip=[System.IO.Compression.ZipArchive]::new($output,[System.IO.Compression.ZipArchiveMode]::Create)
        try {
            foreach ($name in 'package.json','main.lua','FONT-LICENSE.txt') {
                [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, (Join-Path $PSScriptRoot "$target/$name"), $name) | Out-Null
            }
        } finally { $zip.Dispose() }
    } finally { $output.Dispose() }
    Get-Item -LiteralPath $file | Select-Object FullName,Length
}
