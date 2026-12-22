param([string]$AsepriteRoot = "${env:ProgramFiles(x86)}\Steam\steamapps\common\Aseprite")
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Path $PSScriptRoot -Parent
$scriptPath = Join-Path $repo 'dist\PreviewMenu.ps1'
$root = Join-Path $repo '.menu-unit'
$data = Join-Path $root 'data'
$target = Join-Path $data 'gui.xml'
$marker = Join-Path $data 'animation-monitor-menu.json'
$source = Join-Path $AsepriteRoot 'data\gui.xml'
$sourceHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $source).Hash
$config = @{ UserRoot = $root; AsepriteRoot = $AsepriteRoot }
$utf8 = [Text.UTF8Encoding]::new($false)

function Assert-MenuCondition($Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
}
function Assert-MenuConflict([string]$Reason) {
    foreach ($restore in @($false, $true)) {
        $before = foreach ($path in @($target, $marker)) {
            if (Test-Path -LiteralPath $path) { (Get-FileHash -LiteralPath $path).Hash } else { 'absent' }
        }
        $failed = $false
        try { & $scriptPath @config -Restore:$restore | Out-Null } catch { $failed = $true }
        Assert-MenuCondition $failed "Did not reject $Reason (restore=$restore)"
        $after = foreach ($path in @($target, $marker)) {
            if (Test-Path -LiteralPath $path) { (Get-FileHash -LiteralPath $path).Hash } else { 'absent' }
        }
        Assert-MenuCondition (($before -join ',') -eq ($after -join ',')) "Conflict changed files: $Reason"
    }
}

if (Test-Path -LiteralPath $root) { throw "Test requires a fresh directory at $root" }
New-Item -ItemType Directory -Path $root | Out-Null
try {
    & $scriptPath @config -Restore | Out-Null
    Assert-MenuCondition (-not (Test-Path -LiteralPath $data)) 'Empty restore created files'
    & $scriptPath @config
    $xml = [IO.File]::ReadAllText($target)
    $json = [IO.File]::ReadAllText($marker)
    $record = $json | ConvertFrom-Json
    $original = [IO.File]::ReadAllText($source)
    $attribute = ' group="animation_monitor_preview"'
    Assert-MenuCondition ($xml.Length -eq $original.Length + $attribute.Length -and
        $xml.Replace($attribute, '') -ceq $original) 'Changed more than one XML attribute'
    $node = ([xml]$xml).SelectSingleNode('//menu[@id="view_menu"]/menu[@text="@.view_preview"]/item[@command="ShowBrushPreviewInPreview"]')
    Assert-MenuCondition ($node.group -ceq 'animation_monitor_preview') 'Group is not inside View > Preview'
    Assert-MenuCondition ($record.sourceSha256 -ceq $sourceHash -and $record.version -and
        $record.installedSha256 -ceq (Get-FileHash -LiteralPath $target).Hash) 'Incorrect marker'
    & $scriptPath @config
    Assert-MenuCondition ([IO.File]::ReadAllText($marker) -ceq $json) 'Reinstall changed marker'
    [IO.File]::WriteAllText($target, "$xml<!-- user change -->", $utf8)
    Assert-MenuConflict 'modified XML'
    [IO.File]::WriteAllText($target, $xml, $utf8)
    [IO.File]::WriteAllText($marker, $json.Replace($record.version, '0.0.0.0'), $utf8)
    Assert-MenuConflict 'modified metadata'
    [IO.File]::WriteAllText($marker, $json.Replace('{', '{"userSetting":true,'), $utf8)
    Assert-MenuConflict 'custom metadata'
    [IO.File]::WriteAllText($marker, $json, $utf8)
    [IO.File]::Delete($target)
    Assert-MenuConflict 'orphan marker'
    [IO.File]::WriteAllText($target, $xml, $utf8)
    & $scriptPath @config -Restore
    Assert-MenuCondition (-not (Test-Path -LiteralPath $target) -and
        -not (Test-Path -LiteralPath $marker)) 'Failed restore'
    [IO.File]::WriteAllText($target, '<gui/>', $utf8)
    Assert-MenuConflict 'existing custom menu'
    Assert-MenuCondition ((Get-FileHash -LiteralPath $source).Hash -ceq $sourceHash) 'Installation changed'
    Write-Output 'PASS menu install, exact XML group, idempotence, restore, XML and marker conflicts, custom configuration'
} finally {
    # Never delete a pre-existing directory or anything except these test fixtures.
    foreach ($file in @($target, $marker)) {
        if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) }
    }
    if ([IO.Directory]::Exists($data)) { [IO.Directory]::Delete($data, $false) }
    [IO.Directory]::Delete($root, $false)
}
