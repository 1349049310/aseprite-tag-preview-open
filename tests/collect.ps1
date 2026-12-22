param([string]$Name="benchmark")
$ErrorActionPreference="Stop"
Set-Location -LiteralPath (Split-Path $PSScriptRoot)
$raw=Get-Content -LiteralPath '.test-profile/extensions/animation-monitor/__pref.lua' -Raw
if ($raw -notmatch 'report="([^"]+)"') {throw 'Missing report'}
$lines=$Matches[1].Split('|')
if($lines[0] -ne 'PASS' -or $lines.Length -ne 9) {throw $lines[0]}
$header='round,size,tags,layers,preview,strokes,pen_p50,pen_p95,pen_p99,pen_max,gap_p50,gap_p95,gap_p99,gap_max,gaps_over_33ms,paints,paint_p50,paint_p95,paint_p99,paint_max,matches,lag_p50,lag_p95,lag_p99,lag_max,coalesced,frame_checks,frame_errors'
if ($lines[1].Split(',').Length -eq 31) {$header+=',renders,hits,samples'}
$header,$lines[1..8] | ForEach-Object { $_ } | Set-Content -LiteralPath "results/$Name.csv" -Encoding utf8
Import-Csv -LiteralPath "results/$Name.csv" | Format-Table round,size,preview,pen_p95,gap_p50,gap_p95,gaps_over_33ms,paint_p50,lag_p95,coalesced,frame_errors,renders,hits -AutoSize | Out-String -Width 180
