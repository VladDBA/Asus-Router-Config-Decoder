# Asus Router Config Decoder

PowerShell script that decodes the .cfg file resulted from backing up the configuration of an Asus router.\
It saves the entire decoded content of the .cfg file as `[FileName]_Decoded.txt`.\
Admin, PPPOE, and WiFi credentials as `[FileName]_Credentials.txt`.\
If the config file contains a DHCP client list, it will be formatted as pipe-delimited text and saved as `[FileName]_DHCP.txt`.\
It also displays the following information if found in the config file:

- Admin username
- Admin password
- SSIDs (Wi-Fi names)
- WPA PSKs (Wi-Fi passwords)
- PPPOE credentials

Based on the [this Bash script](https://github.com/billchaison/asus-router-decoder)

Works with PowerShell version 5.1 and above.

[Related blog post](https://vladdba.com/2024/05/19/powershell-decode-asus-router-configuration-backup-file/)

## Usage examples

```powershell
.\Decode-AsusRouterConfig.ps1 '.\Settings_RT-XXXXX.CFG'
```

```powershell
.\Decode-AsusRouterConfig.ps1 'C:\Path\To\File\Settings_RT-XXXXX.CFG'
```

```powershell
.\Decode-AsusRouterConfig.ps1 '.\Settings_RT-AX86U Pro.CFG' -OutputDirectory 'C:\Decoded'
```

## Editing and restoring a configuration

`Encode-AsusRouterConfig.ps1` turns an edited `_Decoded.txt` file back into a `.cfg` file (saved as `[FileName]_new.cfg`) that can be restored to the router.

```powershell
.\Encode-AsusRouterConfig.ps1 '.\Settings_RT-AX86U Pro.CFG' '.\Settings_RT-AX86U Pro_Decoded.txt'
```

Notes about the decoded text file:

- It is saved as UTF-8 (without BOM). If the settings aren't valid UTF-8, the decoder falls back to Latin1 and warns you, in which case pass `-Encoding Latin1` to the encoder.
- Each setting is on its own line. Carriage returns, line feeds, and backslashes (when followed by `r`, `n`, or another backslash) inside a value are written as `\r`, `\n`, and `\\`, and are turned back by the encoder.
- Blank lines are ignored, and the encoder pads the output the same way the router firmware does.

## Tested with configuration files from

- Asus RT-BE88U
- Asus RT-AX86U Pro
- Asus RT-AC86U
- Asus RT-AX58U
- Asus RT-AX55
- Asus BD4
- Asus AX-11000

## Example screenshot

![Screenshot1](Example.png)
