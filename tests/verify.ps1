# PowerShell 7. Only the disposable profile receives the test extension.
param(
    [string]$Aseprite="${env:ProgramFiles(x86)}\Steam\steamapps\common\Aseprite\Aseprite.exe",
    [string]$Name='local',
    [switch]$Bench
)
$ErrorActionPreference='Stop'
if ($Name -notmatch '^[A-Za-z0-9_-]+$') { throw 'Invalid result name' }
$root=Split-Path $PSScriptRoot -Parent
$previousFolder=$env:ASEPRITE_USER_FOLDER
Push-Location -LiteralPath $root
try {
    ./build.ps1
    ./build.ps1 -TestProfile -Compare
    ./tests/menu_spec.ps1 -AsepriteRoot (Split-Path $Aseprite -Parent)
    $out=New-Item -ItemType Directory -Force -Path "results/$Name"
    $env:ASEPRITE_USER_FOLDER=(New-Item -ItemType Directory -Force -Path .batch-profile).FullName
    $suites='timeline','monitor','grid','library','edits','large','pixels','reflection'
    $commands=foreach ($s in $suites) { '--script'; "tests/${s}_spec.lua" }
    $log=& $Aseprite --noinapp -b @commands --script dist/animation-monitor/main.lua | Out-String
    $rc=$LASTEXITCODE
    $log | Tee-Object -FilePath "$out/batch.txt"
    if ($rc -ne 0 -or ($log -split '_spec PASS').Length -ne $suites.Length+1) { throw 'Batch tests failed' }
    $env:ASEPRITE_USER_FOLDER=(Resolve-Path -LiteralPath .test-profile).Path
    $prefs='.test-profile/extensions/animation-monitor/__pref.lua'
    $tests='controls','actions','moving'
    if ($Bench) { $tests+='paired','paircycle','chinese' }
    foreach ($t in $tests) {
        # Keep the monitor from reading a previous run if a command fails to start.
        [IO.File]::WriteAllText((Join-Path $root $prefs),'return {}')
        $proc=Start-Process -FilePath $Aseprite -WindowStyle Hidden -WorkingDirectory $root -ArgumentList "--noinapp --script tests/$t.lua" -PassThru
        Write-Output "Test $t pid=$($proc.Id)"
        if (!$proc.WaitForExit(240000)) { throw "Timed out $t, test PID $($proc.Id)" }
        if ($proc.ExitCode -ne 0) { throw "Aseprite exited $($proc.ExitCode)" }
        if ($t -in 'paired','paircycle','chinese') {
            ./tests/collect.ps1 "$Name/$t"
        } else {
            $key=if ($t -eq 'moving') { 'motion' } else { $t }
            $raw=Get-Content -LiteralPath $prefs -Raw
            if ($raw -notmatch ($key+'="([^"]+)"')) { throw "Missing $key report" }
            $status=$Matches[1]
            $status | Tee-Object -FilePath "$out/$t.txt"
            if (!$status.StartsWith('PASS|')) { throw "Failed $key" }
        }
    }
} finally {
    $env:ASEPRITE_USER_FOLDER=$previousFolder
    Pop-Location
}
