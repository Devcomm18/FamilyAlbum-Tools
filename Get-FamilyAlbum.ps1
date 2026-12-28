<#
.SYNOPSIS
  Backs up the originals from a FamilyAlbum web share link.
.EXAMPLE
  .\Get-FamilyAlbum.ps1 -Destination D:\FamilyAlbum -MaxFiles 5   # test run
  .\Get-FamilyAlbum.ps1 -Destination D:\FamilyAlbum               # everything
.NOTES
  Safe to re-run: files already on disk are skipped. Nothing is deleted from FamilyAlbum.
#>
[CmdletBinding()]
param(
    [string]$Destination = (Join-Path $HOME 'FamilyAlbum'),
    [int]$MaxFiles = 0          # 0 = no limit
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # makes downloads far faster on PowerShell 5.1
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

# Prompted, so the link never lands in the script or your command history
$album = (Read-Host 'Share link (https://.../f/xxxx)').Trim() -replace '[?#].*$', '' -replace '/+$', ''
if ($album -notmatch '^https?://[^/]+/f/[^/]+$') { throw 'That does not look like a share link.' }

function Get-Html($Response) {
    [Text.Encoding]::UTF8.GetString($Response.RawContentStream.ToArray())
}

# ---- Sign in ----
$first = Invoke-WebRequest -Uri $album -UseBasicParsing -SessionVariable session
$html = Get-Html $first
if ($html -notmatch 'gon\.media' -and $html -match 'session\[password\]') {
    $secure = Read-Host 'Album password' -AsSecureString
    $plain = (New-Object System.Net.NetworkCredential('', $secure)).Password
    if ($html -notmatch 'name="authenticity_token" value="([^"]+)"') { throw 'Login form has changed; no token found.' }
    $body = @{ 'session[password]' = $plain; 'authenticity_token' = $Matches[1] }
    $login = Invoke-WebRequest -Uri "$album/login" -Method Post -Body $body -WebSession $session -UseBasicParsing
    if ((Get-Html $login) -match 'session\[password\]') { throw 'Password was not accepted.' }
    Remove-Variable plain, body
}

# The page embeds its data as "gon.media={...}"; cut out exactly that JSON object
function Get-MediaPage([int]$Number) {
    $r = Invoke-WebRequest -Uri "$album`?page=$Number" -WebSession $session -UseBasicParsing
    $text = Get-Html $r
    $m = [regex]::Match($text, 'gon\.media\s*=\s*\{')
    if (-not $m.Success) { throw "No media data on page $Number. Wrong password, or the site has changed." }
    $start = $m.Index + $m.Length - 1
    $depth = 0; $inString = $false; $escaped = $false
    for ($i = $start; $i -lt $text.Length; $i++) {
        $c = [string]$text[$i]
        if ($inString) {
            if ($escaped) { $escaped = $false }
            elseif ($c -eq '\') { $escaped = $true }
            elseif ($c -eq '"') { $inString = $false }
        }
        elseif ($c -eq '"') { $inString = $true }
        elseif ($c -eq '{') { $depth++ }
        elseif ($c -eq '}') {
            $depth--
            if ($depth -eq 0) { return $text.Substring($start, $i - $start + 1) | ConvertFrom-Json }
        }
    }
    throw "Could not read the data on page $Number."
}

# Streams one file to disk so progress can be shown; returns final URL and expected size
function Save-Media([string]$Url, [string]$Path, [string]$Label) {
    $ProgressPreference = 'Continue'   # only affects this function
    $request = [Net.HttpWebRequest]::Create($Url)
    $request.CookieContainer = $session.Cookies
    $request.UserAgent = $session.UserAgent
    $response = $request.GetResponse()
    $source = $null; $target = $null
    try {
        $total = $response.ContentLength
        $source = $response.GetResponseStream()
        $target = [IO.File]::Create($Path)
        $buffer = New-Object byte[] 262144
        $done = [long]0
        $clock = [Diagnostics.Stopwatch]::StartNew(); $lastDraw = -500
        while (($read = $source.Read($buffer, 0, $buffer.Length)) -gt 0) {
            $target.Write($buffer, 0, $read)
            $done += $read
            if ($clock.ElapsedMilliseconds - $lastDraw -ge 250) {
                $lastDraw = $clock.ElapsedMilliseconds
                $speed = $done / 1MB / [Math]::Max($clock.Elapsed.TotalSeconds, 0.001)
                $status = '{0:N1} MB at {1:N1} MB/s' -f ($done / 1MB), $speed
                $percent = -1
                if ($total -gt 0) {
                    $percent = [int][Math]::Min(100, 100 * $done / $total)
                    $status = '{0}% of {1:N1} MB; {2}' -f $percent, ($total / 1MB), $status
                }
                Write-Progress -Activity $Label -Status $status -PercentComplete $percent
            }
        }
        [pscustomobject]@{ FinalUri = $response.ResponseUri; Expected = $total }
    }
    finally {
        if ($target) { $target.Dispose() }
        if ($source) { $source.Dispose() }
        $response.Dispose()
        Write-Progress -Activity $Label -Completed
    }
}

$extensions = @{
    'image/jpeg' = 'jpg'; 'image/png' = 'png'; 'image/heic' = 'heic'; 'image/gif' = 'gif'
    'video/mp4' = 'mp4'; 'video/quicktime' = 'mov'
}
$Destination = (New-Item -ItemType Directory -Path $Destination -Force).FullName
$log = Join-Path $Destination 'errors.log'
$found = 0; $new = 0; $skipped = 0; $failed = 0; $page = 1; $bytes = [long]0
$runTime = [Diagnostics.Stopwatch]::StartNew()

# Per-type totals for the final report
$stats = @{}
function Add-Stat([string]$Type, [long]$Size, [bool]$IsNew) {
    if (-not $stats.ContainsKey($Type)) { $stats[$Type] = @{ New = 0; NewBytes = [long]0; All = 0; AllBytes = [long]0 } }
    $row = $stats[$Type]
    $row.All++; $row.AllBytes += $Size
    if ($IsNew) { $row.New++; $row.NewBytes += $Size }
}

# ---- Walk every page ----
:pages while ($true) {
    $data = Get-MediaPage $page
    Write-Host "`nPage $page ($($data.mediaFiles.Count) items)" -ForegroundColor Cyan

    foreach ($item in $data.mediaFiles) {
        if ($MaxFiles -gt 0 -and $found -ge $MaxFiles) { break pages }
        $found++
        try {
            if ($item.tookAt -is [datetime]) { $taken = [DateTimeOffset]$item.tookAt }
            else { $taken = [DateTimeOffset]::Parse($item.tookAt, [Globalization.CultureInfo]::InvariantCulture) }
            $local = $taken.ToLocalTime()

            $ext = $extensions[[string]$item.contentType]
            if (-not $ext) { $ext = ([string]$item.contentType -split '/')[-1] }
            if (-not $ext) { $ext = 'bin' }

            $folder = Join-Path $Destination $local.ToString('yyyy')
            $null = New-Item -ItemType Directory -Path $folder -Force
            $file = Join-Path $folder ('{0}_{1}.{2}' -f $local.ToString('yyyy-MM-dd_HHmmss'), $item.uuid, $ext)

            # Metadata sidecar (date, size, comments, etc.), minus the temporary signed URLs
            $item | Select-Object * -ExcludeProperty expiringUrl, expiringThumbUrl, expiringVideoUrl, signature |
                ConvertTo-Json -Depth 10 | Set-Content -LiteralPath "$file.json" -Encoding UTF8

            $name = Split-Path $file -Leaf
            Write-Host ('  [{0}] {1}  ({2}, {3} comment(s))' -f $found, $name, $item.contentType, @($item.comments | Where-Object { $_ }).Count)

            if (Test-Path -LiteralPath $file) {
                $skipped++
                Add-Stat $item.contentType (Get-Item -LiteralPath $file).Length $false
                Write-Host '      already downloaded; skipped' -ForegroundColor DarkGray
                continue
            }

            $part = "$file.part"
            $timer = [Diagnostics.Stopwatch]::StartNew()
            $result = Save-Media "$album/media_files/$($item.uuid)/download" $part "Item $found (page $page): $name"

            # Refuse resized copies: the download must come from the "original" storage path
            if ($result.FinalUri.AbsolutePath -notmatch '/uploads/original/') { throw "Server did not return the original file ($($result.FinalUri.AbsolutePath))" }

            $expected = $result.Expected
            $actual = (Get-Item -LiteralPath $part).Length
            if ($actual -eq 0 -or ($expected -gt 0 -and $actual -ne $expected)) { throw "Incomplete download ($actual of $expected bytes)" }

            Move-Item -LiteralPath $part -Destination $file
            $saved = Get-Item -LiteralPath $file
            $saved.CreationTimeUtc = $taken.UtcDateTime
            $saved.LastWriteTimeUtc = $taken.UtcDateTime
            $new++
            $bytes += $actual
            Add-Stat $item.contentType $actual $true
            Write-Host ('      saved {0:N2} MB in {1:N1}s' -f ($actual / 1MB), $timer.Elapsed.TotalSeconds) -ForegroundColor Green
            Start-Sleep -Milliseconds 300   # go easy on their servers
        }
        catch {
            $failed++
            "$(Get-Date -Format s)  $($item.uuid)  $($_.Exception.Message)" | Add-Content -LiteralPath $log
            Write-Warning "$($item.uuid): $($_.Exception.Message)"
            if ($part -and (Test-Path -LiteralPath $part)) { Remove-Item -LiteralPath $part -Force }
        }
    }

    if (-not $data.hasNext) { break }
    $page++
}

Write-Host "`nListed: $found   Downloaded: $new   Already had: $skipped   Failed: $failed"
Write-Host ('Transferred {0:N1} MB in {1:hh\:mm\:ss}' -f ($bytes / 1MB), $runTime.Elapsed)

if ($stats.Count) {
    $report = foreach ($type in ($stats.Keys | Sort-Object)) {
        $row = $stats[$type]
        [pscustomobject]@{
            Type = $type
            'New files' = $row.New
            'New MB' = '{0:N1}' -f ($row.NewBytes / 1MB)
            'Total files' = $row.All
            'Total MB' = '{0:N1}' -f ($row.AllBytes / 1MB)
        }
    }
    $report | Format-Table -AutoSize | Out-String -Width 120 | Write-Host
    $report | Export-Csv -LiteralPath (Join-Path $Destination 'summary.csv') -NoTypeInformation
}
Write-Host "Saved to: $Destination"
if ($failed) { Write-Host "Run the script again to retry. Details: $log" }
