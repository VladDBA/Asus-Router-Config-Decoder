<# 
.SYNOPSIS
 Re-encodes an edited _Decoded.txt file back into a native .cfg file
 that can be restored to an Asus router.

.NOTES
 Author: Vlad Drumea (VladDBA)
 Website: https://vladdba.com/

.LINK
 https://github.com/VladDBA/Asus-Router-Config-Decoder

.EXAMPLE
 PS>.\Encode-AsusRouterConfig.ps1 '.\Settings_RT-AX86U Pro.CFG' '.\Settings_RT-AX86U Pro_Decoded.txt'

.EXAMPLE
 PS>.\Encode-AsusRouterConfig.ps1 'C:\Users\SomeUser\Documents\Settings_RT-AX86U Pro.CFG' 'C:\Users\SomeUser\Documents\Settings_RT-AX86U Pro_Decoded.txt'

.EXAMPLE
 PS>.\Encode-AsusRouterConfig.ps1 '.\Settings_RT-AX86U Pro.CFG' '.\Settings_RT-AX86U Pro_Decoded.txt' -OutputDirectory 'C:\Encoded'

.PARAMETER CfgFile
 The path to the original ASUS router backup configuration file (.CFG).
 Required to read the Rand byte used during encoding.
 Accepts both relative and absolute paths.

.PARAMETER DecodedFile
 The path to the decoded text file (_Decoded.txt) to be re-encoded.
 Accepts both relative and absolute paths.

.PARAMETER OutputDirectory
 Optional. The directory where the re-encoded .cfg file will be saved.
 If not specified, the output file is saved in the same directory as the original .cfg file.
 The directory will be created if it does not exist.

.PARAMETER SkipHeaderCheck
 Optional. Skips validation of the "HDR2" magic bytes at the start of the original .cfg file.
 The original file's first four bytes are reused as-is in the re-encoded file.

.PARAMETER Encoding
 Optional. The character encoding of the decoded text file, UTF8 (default) or Latin1.
 Must match what Decode-AsusRouterConfig.ps1 used, which it reports when it has to fall back to Latin1.

 In the decoded text file, \r, \n and \\ are turned back into a carriage return, a line feed and a backslash.
 Blank lines are ignored and the output is padded the way the router firmware pads it.

#>

[cmdletbinding()]
param (
    [Parameter(Position=0, Mandatory)]
    [string]$CfgFile,
    [Parameter(Position=1, Mandatory)]
    [string]$DecodedFile,
    [Parameter(Position=2)]
    [string]$OutputDirectory,
    [switch]$SkipHeaderCheck,
    [ValidateSet("UTF8", "Latin1")]
    [string]$Encoding = "UTF8"
)

if (-not (Test-Path -LiteralPath $CfgFile)) {
    throw " Original .cfg file not found: $CfgFile"
}
if (-not (Test-Path -LiteralPath $DecodedFile)) {
    throw " Decoded text file not found: $DecodedFile"
}

# Resolve paths in case of relative paths
$CfgFile = Get-Item -LiteralPath $CfgFile | Select-Object -ExpandProperty FullName -ErrorAction Stop
$DecodedFile = Get-Item -LiteralPath $DecodedFile | Select-Object -ExpandProperty FullName -ErrorAction Stop

# Read and validate the original cfg file
try {
    [byte[]]$CfgData = [System.IO.File]::ReadAllBytes($CfgFile)
} catch {
    throw " Cannot read .cfg file. Try providing the full file path."
}

if ($CfgData.Length -lt 8) {
    throw " Original .cfg file is too small."
}

# Magic bytes 0x48 0x44 0x52 0x32 = ASCII "HDR2"
if (($CfgData[0] -ne 0x48 -or $CfgData[1] -ne 0x44 -or $CfgData[2] -ne 0x52 -or $CfgData[3] -ne 0x32) -and (-not $SkipHeaderCheck)) {
    throw " Original .cfg file header check failed - not a valid HDR2 file."
}

# Byte 7 is the Rand cipher key used in the encode/decode transformation
$Rand = $CfgData[7]
Write-Verbose " Rand byte: $Rand (0x$("{0:X2}" -f $Rand))"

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
    $FilePath = [System.IO.Path]::GetDirectoryName($CfgFile)
}

# Read decoded text file using the same encoding the decoder wrote it with
if ($Encoding -eq "Latin1") {
    $TextEncoding = [System.Text.Encoding]::GetEncoding("iso-8859-1")
} else {
    $TextEncoding = [System.Text.UTF8Encoding]::new($false, $true)
}
try {
    $DecodedRaw = [System.IO.File]::ReadAllText($DecodedFile, $TextEncoding)
} catch {
    throw " Cannot read decoded text file as $Encoding. $($_.Exception.Message)"
}

# Every non-blank line is one setting, so line endings and trailing blank lines don't matter
$DecodedLines = @($DecodedRaw -split "\r?\n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

# Encode each decoded byte using the inverse of the decode transformation:
#   decode formula: B = 0xFF + Rand - EncodedByte
#   encode formula: EncodedByte = 0xFF + Rand - B
# Each setting is followed by 0xFF, which the decoder treats as a setting separator (> 252).
Write-Verbose " Encoding configuration..."
$EncodedBytes = [System.Collections.Generic.List[byte]]::new()
$WarnCount = 0
foreach ($Line in $DecodedLines) {
    # Turn \r, \n and \\ back into a carriage return, a line feed and a backslash
    $Evaluator = [System.Text.RegularExpressions.MatchEvaluator]{
        param($Match)
        switch ($Match.Groups[1].Value) {
            "r" { "`r" }
            "n" { "`n" }
            default { "\" }
        }
    }
    $Setting = [regex]::Replace($Line, "\\([rn\\])", $Evaluator)
    foreach ($B in $TextEncoding.GetBytes($Setting)) {
        $Encoded = (0xFF + $Rand - $B) -band 0xFF
        if ($Encoded -gt 252) {
            # Encoded value > 252 would be misread as a separator during decoding.
            # This can occur when Rand is large relative to the character code.
            $WarnCount++
        }
        $EncodedBytes.Add([byte]$Encoded)
    }
    $EncodedBytes.Add(0xFF)
}

if ($WarnCount -gt 0) {
    Write-Warning " $WarnCount byte(s) produced encoded values > 252 with Rand=$Rand. These will be misinterpreted as line separators during decoding and the resulting .cfg may not restore correctly."
}

# Pad to the next 1024 byte boundary, with a minimum of 3072 bytes, like the router firmware does
$PaddedLen = $EncodedBytes.Count + (1024 - ($EncodedBytes.Count % 1024))
if ($PaddedLen -lt 3072) {
    $PaddedLen = 3072
}
if ($PaddedLen -gt 0xFFFFFF) {
    throw " Encoded configuration is too large for the HDR2 format."
}
while ($EncodedBytes.Count -lt $PaddedLen) {
    $EncodedBytes.Add(0xFF)
}

# Build the 8-byte header:
#   Bytes 0-3: HDR2 magic (0x48 0x44 0x52 0x32), copied from original .cfg
#   Bytes 4-6: data length as 3-byte little-endian integer
#   Byte    7: Rand cipher key (copied from original .cfg)
$DataLen = $EncodedBytes.Count
$OutputBytes = [byte[]](
    $CfgData[0], $CfgData[1], $CfgData[2], $CfgData[3],
    [byte]($DataLen -band 0xFF),
    [byte](($DataLen -shr 8) -band 0xFF),
    [byte](($DataLen -shr 16) -band 0xFF),
    $Rand
) + $EncodedBytes.ToArray()

# Write re-encoded cfg file
$CfgFileNameNoExt = [System.IO.Path]::GetFileNameWithoutExtension($CfgFile)
$OutputFileName = $CfgFileNameNoExt + "_new.cfg"
$OutputFile = Join-Path -Path $FilePath -ChildPath $OutputFileName

[System.IO.File]::WriteAllBytes($OutputFile, $OutputBytes)
Write-Host " ->Re-encoded configuration file has been saved to:"
Write-Host "   $OutputFile" -ForegroundColor Green