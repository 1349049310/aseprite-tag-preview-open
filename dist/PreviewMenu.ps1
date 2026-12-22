# 可选的 Windows 菜单集成。请先关闭 Aseprite。升级前运行本脚本并加上 -Restore，升级后重新安装。
[CmdletBinding()]
param(
    [string]$UserRoot = (Join-Path $env:APPDATA 'Aseprite'),
    [string]$AsepriteRoot = "${env:ProgramFiles(x86)}\Steam\steamapps\common\Aseprite",
    [switch]$Restore
)
$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false, $true)
$attribute = ' group="animation_monitor_preview"'
$owner = 'animation-monitor-menu-v1'

function Get-MenuDigest([string]$Text) {
    $hash = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($hash.ComputeHash($utf8.GetBytes($Text))).Replace('-', '') }
    finally { $hash.Dispose() }
}

function Get-MenuRecordDigest($Record) {
    Get-MenuDigest (@($Record.owner, $Record.source, $Record.version, $Record.sourceSha256,
        $Record.installedSha256, $Record.target) -join "`n")
}

function Add-PreviewGroup([string]$Original) {
    $xml = [Xml.XmlDocument]::new()
    $xml.XmlResolver = $null
    $xml.LoadXml($Original.TrimStart([char]0xFEFF))
    $xpath = '/gui/menus/menu[@id="main_menu"]/menu[@id="view_menu"]/menu[@text="@.view_preview"]/item[@command="ShowBrushPreviewInPreview"]'
    $items = $xml.SelectNodes($xpath)
    $pattern = [regex]'<item\s+command="ShowBrushPreviewInPreview"[^<>]*/>'
    $matchesFound = $pattern.Matches($Original)
    if ($items.Count -ne 1 -or $items[0].HasAttribute('group') -or $matchesFound.Count -ne 1 -or
        $Original.Contains('animation_monitor_preview')) {
        throw '当前 gui.xml 的预览菜单结构不兼容，未写入配置。'
    }
    # 仅插入一个属性，保留源文件编码、换行、注释及其余字节。
    $match = $matchesFound[0]
    $result = $Original.Insert($match.Index + $match.Length - 2, $attribute)
    $xml.LoadXml($result.TrimStart([char]0xFEFF))
    if ($xml.SelectSingleNode($xpath).GetAttribute('group') -ne 'animation_monitor_preview') {
        throw '预览菜单校验失败，未写入配置。'
    }
    return $result
}

function Write-NewMenuFile([string]$Path, [string]$Text) {
    # File.Move 的双参数形式拒绝覆盖已存在的目标。
    $temp = "$Path.$([guid]::NewGuid().ToString('N')).tmp"
    $stream = [IO.File]::Open($temp, [IO.FileMode]::CreateNew)
    try {
        try {
            $bytes = $utf8.GetBytes($Text)
            $stream.Write($bytes, 0, $bytes.Length)
        } finally { $stream.Dispose() }
        [IO.File]::Move($temp, $Path)
    } finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
}

$UserRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($UserRoot)
$AsepriteRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($AsepriteRoot)
$data = Join-Path $UserRoot 'data'
$target = Join-Path $data 'gui.xml'
$marker = Join-Path $data 'animation-monitor-menu.json'
$source = Join-Path $AsepriteRoot 'data\gui.xml'
if ($target.StartsWith(($AsepriteRoot.TrimEnd('\') + '\'), [StringComparison]::OrdinalIgnoreCase)) {
    throw '用户配置目录不能指向 Aseprite 安装目录。'
}
foreach ($path in @($UserRoot, $data, $target, $marker)) {
    if ((Test-Path -LiteralPath $path) -and
        ((Get-Item -Force -LiteralPath $path).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "为保护现有配置，不能使用链接路径 $path"
    }
}

$hasXml = Test-Path -LiteralPath $target
$hasMarker = Test-Path -LiteralPath $marker
if ($hasXml -ne $hasMarker) {
    throw "发现已有自定义菜单或不完整的安装。请检查 $data ，脚本未更改文件。"
}
if ($hasXml) {
    $record = [IO.File]::ReadAllText($marker, $utf8) | ConvertFrom-Json
    $installed = $utf8.GetString([IO.File]::ReadAllBytes($target))
    $original = $installed.Replace($attribute, '')
    if (($record.PSObject.Properties.Name -join ',') -cne 'owner,source,version,sourceSha256,installedSha256,target,digest' -or
        $record.owner -cne $owner -or $record.target -ne $target -or
        $record.digest -cne (Get-MenuRecordDigest $record) -or
        $record.installedSha256 -cne (Get-MenuDigest $installed) -or
        $record.sourceSha256 -cne (Get-MenuDigest $original) -or
        $installed -cne (Add-PreviewGroup $original)) {
        throw "菜单或安装记录已被修改。为保留你的更改，脚本未覆盖或删除 $data 中的文件。"
    }
    if ($Restore) {
        # 安装时拒绝所有现有配置，所以仅移除本脚本创建的两份文件即可恢复。
        [IO.File]::Delete($target)
        [IO.File]::Delete($marker)
        Write-Output '已移除按标签预览的菜单副本。重启 Aseprite 后恢复原生菜单。'
        return
    }
    if ($source -ne $record.source -or (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -ne $record.sourceSha256) {
        throw 'Aseprite 安装位置或菜单已变化。请先运行 PreviewMenu.ps1 -Restore，再重新安装菜单。'
    }
    Write-Output '已安装按标签预览菜单，无需重复安装。'
    return
}
if ($Restore) {
    Write-Output '没有需要恢复的菜单副本。'
    return
}

$exe = Get-Item -LiteralPath (Join-Path $AsepriteRoot 'Aseprite.exe')
$original = $utf8.GetString([IO.File]::ReadAllBytes($source))
$installed = Add-PreviewGroup $original
$record = [ordered]@{
    owner = $owner
    source = $source
    version = $exe.VersionInfo.ProductVersion -replace ',', '.'
    sourceSha256 = Get-MenuDigest $original
    installedSha256 = Get-MenuDigest $installed
    target = $target
}
$record.digest = Get-MenuRecordDigest $record
$json = $record | ConvertTo-Json
[IO.Directory]::CreateDirectory($data) | Out-Null
Write-NewMenuFile $target $installed
try {
    Write-NewMenuFile $marker $json
} catch {
    if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -eq $record.installedSha256) {
        [IO.File]::Delete($target)
    }
    throw
}
Write-Output "已在 $data 添加菜单副本。重启 Aseprite 后，选择「视图 → 预览 → 按标签预览」。"
Write-Output '此副本会优先于安装目录的 gui.xml 加载。请在升级 Aseprite 前运行 PreviewMenu.ps1 -Restore，升级后再重新安装菜单。'
