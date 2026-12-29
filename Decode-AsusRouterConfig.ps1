<# 
.SYNOPSIS

 Decodes the .cfg file resulted from backing up the configuration of an Asus Router

.NOTES
 Author: Vlad Drumea (VladDBA)
 Website: https://vladdba.com/

 Based on this Bash script:
 https://github.com/billchaison/asus-router-decoder

.LINK
 https://github.com/VladDBA/Asus-Router-Config-Decoder

.EXAMPLE
 PS>.\Decode-AsusRouterConfig.ps1 '.\Settings_RT-AX86U Pro.CFG'

.EXAMPLE
 PS>.\Decode-AsusRouterConfig.ps1 'C:\Users\SomeUser\Documents\Settings_RT-AX86U Pro.CFG'

.EXAMPLE
 PS>.\Decode-AsusRouterConfig.ps1 'C:\Users\SomeUser\Documents\Settings_RT-AX86U Pro.CFG' -SkipHeaderCheck

.EXAMPLE
 PS>.\Decode-AsusRouterConfig.ps1 '.\Settings_RT-AX86U Pro.CFG' -OutputDirectory 'C:\Decoded'

.EXAMPLE
 PS>.\Decode-AsusRouterConfig.ps1 '.\Settings_RT-AX86U Pro.CFG' -OutputDirectory 'C:\Decoded' -SkipHeaderCheck

.PARAMETER File
 The path to the ASUS router backup configuration file (.CFG).
 Accepts both relative and absolute paths.

.PARAMETER OutputDirectory
 Optional. The directory where decoded output files will be saved.
 If not specified, output files are saved in the same directory as the input file.
 The directory will be created if it does not exist.

.PARAMETER SkipHeaderCheck
 Optional. Skips validation of the "HDR2" magic bytes at the start of the file.
 Use this if the file header is non-standard but the file is otherwise valid.

.PARAMETER Encoding
 Optional. The character encoding used for the decoded text files, UTF8 (default) or Latin1.
 If the settings are not valid UTF-8, the script falls back to Latin1 (one byte per character)
 and warns about it. Pass the same value to Encode-AsusRouterConfig.ps1 when re-encoding.

 In the decoded text file, carriage returns, line feeds and backslashes (when followed by r, n or another backslash)
 that are part of a setting's value are written as \r, \n and \\ so that each setting stays on a single line.

#>

[cmdletbinding()]
param (
    [Parameter(Position=0, Mandatory)]
    [string]$File,
    [Parameter(Position=1)]
    [string]$OutputDirectory,
    [Parameter(Position=2)]
    [switch]$SkipHeaderCheck,
    [ValidateSet("UTF8", "Latin1")]
    [string]$Encoding = "UTF8"
)

if (-not (Test-Path -LiteralPath $File)) {
    throw " Provide the ASUS router config file name."
}
# Resolve file path in case of relative path
$File = Get-Item -LiteralPath $File | Select-Object -ExpandProperty FullName -ErrorAction Stop

$Size = (Get-Item -LiteralPath $File).length

if ($Size -lt 10) {
    throw " File size is too small."
}
try {
    # No per-byte conversion needed here
    [byte[]]$FileData = [System.IO.File]::ReadAllBytes($File)
} catch {
    throw " Cannot read file. Try providing the full file path."
}

# Magic bytes 0x48 0x44 0x52 0x32 = ASCII "HDR2"
if ((($FileData[0] -ne 0x48) -or ($FileData[1] -ne 0x44) -or ($FileData[2] -ne 0x52) -or ($FileData[3] -ne 0x32)) -and (-not $SkipHeaderCheck)) {
    throw "File header check failed."
} else {
    # Bytes 4-6 store the data length as a 3-byte little-endian integer (byte 4 = LSB, byte 6 = MSB)
    $DataLength = [int]$FileData[4] + ([int]$FileData[5] * 256) + ([int]$FileData[6] * 65536)

    if ($DataLength -ne ($Size - 8)) {
        throw " Data length check failed."
    } else {
        Write-Verbose " Configuration file appears to be valid."
    }
}

# Determine output directory
if ($OutputDirectory) {
    if (-not (Test-Path -LiteralPath $OutputDirectory)) {
        $splatNewDir = @{
            ItemType = "Directory"
            Path     = $OutputDirectory
            Force    = $true
        }
        New-Item @splatNewDir | Out-Null
    }
    $FilePath = (Get-Item -LiteralPath $OutputDirectory).FullName
} else {
    $FilePath = [System.IO.Path]::GetDirectoryName($File)
}

$Rand = $FileData[7]
$i = 8
$Entries = [System.Collections.Generic.List[byte[]]]::new()
$CurrentEntry = [System.Collections.Generic.List[byte]]::new()

Write-Verbose " Decoding configuration file..."
while ($i -lt $Size) {
    $CurrentByte = $FileData[$i]
    $B = 0
    if ($CurrentByte -le 252) {
        # Same single-byte wraparound arithmetic the router firmware uses
        $B = (0xFF + $Rand - $CurrentByte) -band 0xFF
    }
    if ($B -eq 0) {
        # Bytes > 252 (and anything decoding to 0x00) terminate a setting.
        # Consecutive terminators, including the trailing padding, collapse into one.
        if ($CurrentEntry.Count -gt 0) {
            $Entries.Add($CurrentEntry.ToArray())
            $CurrentEntry.Clear()
        }
    } else {
        $CurrentEntry.Add([byte]$B)
    }
    $i++
}
if ($CurrentEntry.Count -gt 0) {
    $Entries.Add($CurrentEntry.ToArray())
}

# Convert each setting to a string, UTF-8 unless the settings are not valid UTF-8
$Latin1Encoding = [System.Text.Encoding]::GetEncoding("iso-8859-1")
$TextEncoding = [System.Text.UTF8Encoding]::new($false, $true)
if ($Encoding -eq "Latin1") {
    $TextEncoding = $Latin1Encoding
}
try {
    $Settings = @($Entries | ForEach-Object { $TextEncoding.GetString($_) })
} catch {
    Write-Warning " The settings are not valid UTF-8, decoding them as Latin1. Use -Encoding Latin1 with Encode-AsusRouterConfig.ps1 when re-encoding."
    $TextEncoding = $Latin1Encoding
    $Settings = @($Entries | ForEach-Object { $TextEncoding.GetString($_) })
}

# Keep each setting on a single line by escaping CR, LF, and any backslash that would be mistaken for an escape sequence
$DecodedLines = @($Settings | ForEach-Object {
        [regex]::Replace($_, "\\(?=[rn\\\r\n])", "\\").Replace("`r", "\r").Replace("`n", "\n")
    })

# Write the decoded settings to the output file
$FileNameNoExt = [System.IO.Path]::GetFileNameWithoutExtension($File)
$DestName = $FileNameNoExt + "_Decoded.txt"
$OutputFile = Join-Path -Path $FilePath -ChildPath $DestName
$DecodedString = ($DecodedLines -join [System.Environment]::NewLine) + [System.Environment]::NewLine
[System.IO.File]::WriteAllText($OutputFile, $DecodedString, $TextEncoding)
Write-Host " ->Decoded configuration file has been saved to:"
Write-Host "   $OutputFile" -ForegroundColor Green
# Export dhcp_staticlist
$DHCPMatch = $DecodedLines | Where-Object { $_ -match "^dhcp_staticlist=.+" } | Select-Object -First 1
if ($DHCPMatch) {
    Write-Host " Found DHCP client list"
    $DHCPInfo = $DHCPMatch -replace "dhcp_staticlist=", ""
    $Header = "        MAC       |      IP       |   HostName "
    $DHCPInfo = $DHCPInfo -replace "<", "`n" -replace ">>", " | " -replace ">", " | "
    $DHCPInfo = "$Header$DHCPInfo"
    $DestName = $FileNameNoExt + "_DHCP.txt"
    $DHCPFile = Join-Path -Path $FilePath -ChildPath $DestName
    [System.IO.File]::WriteAllText($DHCPFile, $DHCPInfo + [System.Environment]::NewLine, $TextEncoding)
    Write-Host " ->DHCP client list has been saved to:"
    Write-Host "   $DHCPFile" -ForegroundColor Green
}
# Retrieve admin username & password, and any configured SSID and password
Write-Host " ->Attempting to identify:`n    HTTP (admin) username & password`n    PPPOE credentials`n    SSIDs (Wi-Fi names)`n    WPA PSKs (Wi-Fi passwords)"

$CredLines = $DecodedLines | Where-Object { $_ -match "_wpa_psk=.+|wl.*_ssid=.+|http_passwd=.+|http_username=.+|pppoe_passwd=.+|pppoe_username=.+" }

# For WiFi entries, only include SSID/WPA PSK pairs - skip orphaned SSIDs or PSKs
$WifiSSIDLines  = $CredLines | Where-Object { $_ -match "^wl[^_]+_ssid=" }
$WifiPSKLines   = $CredLines | Where-Object { $_ -match "^wl[^_]+_wpa_psk=" }
$OtherCredLines = $CredLines | Where-Object { $_ -notmatch "^wl[^_]+_(ssid|wpa_psk)=" }
$PairedWifiLines = foreach ($SSIDLine in $WifiSSIDLines) {
    if ($SSIDLine -match "^([^_]+)_ssid=") {
        # Escape prefix for regex (e.g. "wl0.1" -> "wl0\.1") to avoid dot matching any char
        $WifiPrefix = [regex]::Escape($Matches[1])
        $MatchingPSK = $WifiPSKLines | Where-Object { $_ -match "^${WifiPrefix}_wpa_psk=" }
        if ($MatchingPSK) {
            $SSIDLine
            $MatchingPSK
        }
    }
}
$CredLines = @(@($OtherCredLines) + @($PairedWifiLines) | Where-Object { $_ })
# Show passwords as they are on the router, not with the \\ escaping used in the decoded text file
$CredLines = @($CredLines | ForEach-Object { $_ -replace "\\\\", "\" })

Write-Host $("=" * 60) -ForegroundColor Green
$CredLines
Write-Host $("=" * 60) -ForegroundColor Green
if ($CredLines) {
    $DestName = $FileNameNoExt + "_Credentials.txt"
    $CredFile = Join-Path -Path $FilePath -ChildPath $DestName
    $CredString = ($CredLines -join [System.Environment]::NewLine) + [System.Environment]::NewLine
    [System.IO.File]::WriteAllText($CredFile, $CredString, $TextEncoding)
    Write-Host " ->Credentials have been saved to:"
    Write-Host "   $CredFile" -ForegroundColor Green
}