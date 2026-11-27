param([string]$Drive)

# Ejects every volume of the Garmin device (internal flash and SD card).
# The Montana only leaves USB mass-storage mode once all of them are released.

$letters = @()
if ($Drive) { $letters += $Drive.TrimEnd(':').ToUpper() }

# Every partition of a Garmin disk (the SD card shows up here).
Get-Disk | Where-Object { $_.FriendlyName -match 'Garmin' } | ForEach-Object {
    Get-Partition -DiskNumber $_.Number -ErrorAction SilentlyContinue |
        Where-Object { $_.DriveLetter } | ForEach-Object { $letters += [string]$_.DriveLetter }
}
# Plus removable volumes whose Explorer name says Garmin.
$ns = (New-Object -ComObject Shell.Application).NameSpace(17)
$ns.Items() | Where-Object { $_.Name -match 'Garmin' -and $_.Path -match '^[A-Za-z]:\\$' } |
    ForEach-Object { $letters += $_.Path.Substring(0, 1).ToUpper() }

$letters = $letters | Sort-Object -Unique
if (-not $letters) { Write-Host 'No Garmin volumes found.'; exit 2 }

foreach ($l in $letters) {
    $item = $ns.ParseName("${l}:")
    if ($null -eq $item) { $item = $ns.ParseName("${l}:\") }
    if ($null -eq $item) { Write-Host "${l}: not listed by Explorer, skipped"; continue }
    Write-Host "Ejecting ${l}: ($($item.Name))"
    $item.InvokeVerb('Eject')
    Start-Sleep -Seconds 2
}

Start-Sleep -Seconds 2
$left = $letters | Where-Object { Test-Path "${_}:\" }
if ($left) { Write-Host ("Still present: " + (($left | ForEach-Object { "${_}:" }) -join ' ')); exit 1 }
exit 0
