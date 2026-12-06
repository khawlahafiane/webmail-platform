param(
  [string]$Branch = "main",
  [string]$Gateway = "http://localhost:9091",
  [switch]$Loop,
  [int]$EverySeconds = 300
)

function Read-Json($path) {
  if (Test-Path $path) { return (Get-Content $path -Raw | ConvertFrom-Json) }
  return $null
}

function Count-Sev($list, $name) {
  return @($list | Where-Object { $_ -eq $name }).Count
}

function Emit($tool, $list, $sevs) {
  foreach ($s in $sevs) {
    $n = Count-Sev $list $s
    $script:lines.Add(('webmail_ci_findings{{tool="{0}",severity="{1}"}} {2}' -f $tool, $s, $n))
  }
}

function Publish-Metrics {
  $script:lines = New-Object System.Collections.Generic.List[string]

  $runs = gh run list --branch $Branch --workflow ci-security.yml --status completed --limit 1 --json databaseId,conclusion,createdAt,updatedAt,headSha | ConvertFrom-Json
  if (-not $runs) { Write-Host "Aucun run termine pour $Branch"; return }
  $r = @($runs)[0]

  $dir = Join-Path $env:TEMP "ci-metrics"
  if (Test-Path $dir) { Remove-Item -Recurse -Force $dir }
  New-Item -ItemType Directory $dir | Out-Null
  gh run download $r.databaseId --dir $dir 2>$null

  $sg = Read-Json (Join-Path $dir "semgrep-reports\semgrep.json")
  $tf = Read-Json (Join-Path $dir "trivy-reports\trivy-fs.json")
  $ti = Read-Json (Join-Path $dir "trivy-image-reports\trivy-image.json")
  $zp = Read-Json (Join-Path $dir "zap-reports\zap.json")

  if ($sg) {
    $l = @($sg.results | ForEach-Object { $_.extra.severity })
    Emit "semgrep" $l @("ERROR","WARNING","INFO")
  }
  foreach ($t in @(@("trivy_fs",$tf), @("trivy_image",$ti))) {
    if ($t[1]) {
      $l = @($t[1].Results | ForEach-Object { $_.Vulnerabilities } | Where-Object { $_ } | ForEach-Object { $_.Severity })
      Emit $t[0] $l @("CRITICAL","HIGH","MEDIUM","LOW")
    }
  }
  if ($zp) {
    $map = @{ "3"="HIGH"; "2"="MEDIUM"; "1"="LOW"; "0"="INFO" }
    $l = @($zp.site | ForEach-Object { $_.alerts } | Where-Object { $_ } | ForEach-Object { $map[[string]$_.riskcode] })
    Emit "zap" $l @("HIGH","MEDIUM","LOW","INFO")
  }

  $jobs = (gh run view $r.databaseId --json jobs | ConvertFrom-Json).jobs
  $gate = $jobs | Where-Object { $_.name -like "Quality gate*" } | Select-Object -First 1
  if ($gate) {
    $passed = 0
    if ($gate.conclusion -eq "success") { $passed = 1 }
    $script:lines.Add("webmail_ci_gate_passed $passed")
  }

  $c = [DateTimeOffset]::Parse([string]$r.createdAt, [Globalization.CultureInfo]::InvariantCulture)
  $u = [DateTimeOffset]::Parse([string]$r.updatedAt, [Globalization.CultureInfo]::InvariantCulture)
  $script:lines.Add(("webmail_ci_run_duration_seconds {0}" -f [int]($u - $c).TotalSeconds))
  $script:lines.Add(("webmail_ci_last_run_timestamp_seconds {0}" -f $u.ToUnixTimeSeconds()))
  $sha = $r.headSha.Substring(0,7)
  $script:lines.Add(('webmail_ci_run_info{{sha="{0}",conclusion="{1}"}} 1' -f $sha, $r.conclusion))

  $body = ($script:lines -join "`n") + "`n"
  $inst = $Branch -replace '[^A-Za-z0-9_-]', '_'
  Invoke-RestMethod -Method Put -Uri "$Gateway/metrics/job/webmail_ci/instance/$inst" -Body $body -ContentType "text/plain" | Out-Null
  Write-Host ("Metriques envoyees : run {0}, branche {1}, {2} series" -f $r.databaseId, $Branch, $script:lines.Count)
}

if ($Loop) {
  while ($true) {
    try { Publish-Metrics } catch { Write-Host "Erreur :" $_ }
    Start-Sleep -Seconds $EverySeconds
  }
} else {
  Publish-Metrics
}

