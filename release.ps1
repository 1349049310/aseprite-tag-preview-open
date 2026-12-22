# Publish the previously tested files. Fail if the source has changed since the GUI run.
$ErrorActionPreference='Stop'
Push-Location -LiteralPath $PSScriptRoot
try {
    $ver=(Get-Content -Raw -Encoding utf8 -LiteralPath 'extension/package.json' | ConvertFrom-Json).version
    $stem="AnimationMonitor-$ver"
    $pkg="dist/$stem.aseprite-extension"
    $profile='.test-profile/extensions/animation-monitor/main.lua'
    $tested=Get-Content -LiteralPath $profile -Encoding utf8 -Raw
    $built=Get-Content -LiteralPath 'dist/animation-monitor/main.lua' -Encoding utf8 -Raw
    if (!$tested.StartsWith($built,[StringComparison]::Ordinal)) { throw 'Test build mismatch' }
    if ($built -match 'MonitorControlsTest|MonitorPairedTest|MonitorMotionTest|app\.useTool|app\.command\.Exit') { throw 'Unexpected test code in release' }
    $zip=[IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $pkg).Path)
    try {
        if ($zip.Entries.Count -ne 3) { throw 'Unexpected package layout' }
        foreach ($name in 'main.lua','package.json','FONT-LICENSE.txt') {
            $stream=$zip.GetEntry($name).Open()
            try { $digest=(Get-FileHash -Algorithm SHA256 -InputStream $stream).Hash }
            finally { $stream.Dispose() }
            if ($digest -ne (Get-FileHash -LiteralPath "dist/animation-monitor/$name").Hash) { throw "Package differs from build $name" }
        }
    } finally { $zip.Dispose() }
    $files=@($pkg,'dist/PreviewMenu.ps1','dist/Six-Tags.aseprite','README.md','results/final/测试报告.md','extension/FONT-LICENSE.txt')
    $files+='results/测试报告.md','results/cycling.csv','results/benchmark.csv','results/moving.txt'
    foreach ($name in 'batch.txt','controls.txt','actions.txt','moving.txt','paired.csv','paircycle.csv','chinese.csv') {
        $files+="results/final/$name"
    }
    $bundle=Join-Path $PSScriptRoot "dist/$stem.zip"
    $stream=[IO.File]::Create($bundle)
    try {
        $archive=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create)
        try {
            foreach ($file in $files) {
                [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive,(Join-Path $PSScriptRoot $file),$file) | Out-Null
            }
        } finally { $archive.Dispose() }
    } finally { $stream.Dispose() }
    Get-FileHash -Algorithm SHA256 -LiteralPath @($pkg,$bundle) | Format-List Hash,Path
} finally { Pop-Location }
