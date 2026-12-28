<#
.SYNOPSIS
  Creates an Immich-readable .xmp sidecar from each FamilyAlbum .json file.
.EXAMPLE
  .\ConvertTo-ImmichXmp.ps1 -Path D:\FamilyAlbum
.NOTES
  Photos, videos and .json files are not modified. Safe to re-run; .xmp files are rewritten.
  -SkipDate leaves the date to whatever is embedded in the media file.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Path,
    [switch]$SkipDate
)
$ErrorActionPreference = 'Stop'
$written = 0; $withComments = 0

foreach ($json in Get-ChildItem -LiteralPath $Path -Recurse -Filter *.json -File) {
    $media = $json.FullName -replace '\.json$', ''
    if (-not (Test-Path -LiteralPath $media)) { continue }   # failed or missing download

    $item = Get-Content -LiteralPath $json.FullName -Raw -Encoding UTF8 | ConvertFrom-Json

    $lines = foreach ($c in $item.comments) {
        if ($c -and -not $c.isDeleted -and $c.body) {
            if ($c.user.nickname) { "$($c.user.nickname): $($c.body)" } else { $c.body }
        }
    }
    if ($lines) { $withComments++ }
    # Drop characters XML cannot hold, then escape &, <, > and quotes
    $text = (@($lines) -join "`n") -replace '[\x00-\x08\x0B\x0C\x0E-\x1F]', ''
    $text = [Security.SecurityElement]::Escape($text)

    $fields = ''
    if ($text) {
        $fields += "   <dc:description><rdf:Alt><rdf:li xml:lang=`"x-default`">$text</rdf:li></rdf:Alt></dc:description>`n"
    }
    if (-not $SkipDate -and $item.tookAt) {
        if ($item.tookAt -is [datetime]) { $taken = [DateTimeOffset]$item.tookAt }
        else { $taken = [DateTimeOffset]::Parse($item.tookAt, [Globalization.CultureInfo]::InvariantCulture) }
        $date = $taken.ToLocalTime().ToString("yyyy-MM-dd'T'HH:mm:sszzz", [Globalization.CultureInfo]::InvariantCulture)
        $fields += "   <exif:DateTimeOriginal>$date</exif:DateTimeOriginal>`n"
    }
    if (-not $fields) { continue }

    $xmp = @"
<?xpacket begin="" id="W5M0MpCehiHzreSzNTczkc9d"?>
<x:xmpmeta xmlns:x="adobe:ns:meta/">
 <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
  <rdf:Description rdf:about="" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:exif="http://ns.adobe.com/exif/1.0/">
$fields  </rdf:Description>
 </rdf:RDF>
</x:xmpmeta>
<?xpacket end="w"?>
"@
    [IO.File]::WriteAllText("$media.xmp", $xmp, (New-Object Text.UTF8Encoding $false))
    $written++
}
Write-Host "Wrote $written .xmp files; $withComments include comments."
