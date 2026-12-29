# Throwaway benchmark: how long one bin/solr CLI call takes under different JVM options.
# Run from the dev distribution directory (solr/packaging/build/dev).
$ErrorActionPreference = 'Continue'
$isWin = $IsWindows -or ($env:OS -eq 'Windows_NT')
$runs = 10
$solr = Join-Path (Get-Location) $(if ($isWin) { 'bin\solr.cmd' } else { 'bin/solr' })
$java = Join-Path $env:JAVA_HOME (Join-Path 'bin' ($(if ($isWin) { 'java.exe' } else { 'java' })))
$jsa = Join-Path ([IO.Path]::GetTempPath()) 'solr-cli.jsa'
$url = 'http://localhost:1/solr/admin/info/system'

function Invoke-Once([string]$toolOpts, [scriptblock]$cmd) {
  $env:SOLR_TOOL_OPTS = $toolOpts
  (Measure-Command { & $cmd *> $null }).TotalSeconds
}

function Bench([string]$label, [string]$toolOpts, [scriptblock]$cmd) {
  $null = Invoke-Once $toolOpts $cmd   # warm-up (file cache, archive creation)
  $t = 1..$runs | ForEach-Object { Invoke-Once $toolOpts $cmd }
  $sorted = $t | Sort-Object
  $median = ($sorted[[int][math]::Floor(($runs - 1) / 2)] + $sorted[[int][math]::Ceiling(($runs - 1) / 2)]) / 2
  "{0,-30} median {1,6:N3}s   min {2,6:N3}s   max {3,6:N3}s" -f $label, $median, $sorted[0], $sorted[-1]
}

$api = { & $solr api --solr-url $url }
$version = { & $solr version }

"== $($PSVersionTable.OS)  java: $java"
& $java -version 2>&1 | Select-Object -First 1
Bench 'java -version alone'       ''  { & $java -version }
if ($isWin) { Bench 'java -version | findstr' '' { cmd /c "`"$java`" -version 2>&1 | findstr version" } }
Bench 'solr version: baseline'    ''  $version
Bench 'solr api: baseline'        ''  $api
Bench 'solr api: C1 only'         '-XX:TieredStopAtLevel=1' $api
Remove-Item -ErrorAction SilentlyContinue $jsa
Bench 'solr api: AppCDS'          "-XX:+AutoCreateSharedArchive -XX:SharedArchiveFile=$jsa" $api
Bench 'solr api: AppCDS + C1'     "-XX:TieredStopAtLevel=1 -XX:+AutoCreateSharedArchive -XX:SharedArchiveFile=$jsa" $api
Bench 'solr version: AppCDS + C1' "-XX:TieredStopAtLevel=1 -XX:+AutoCreateSharedArchive -XX:SharedArchiveFile=$jsa" $version
if (Test-Path $jsa) { "archive size: {0:N1} MB" -f ((Get-Item $jsa).Length / 1MB) } else { 'archive was NOT created' }
