$ErrorActionPreference = 'Stop'
# A source game may inherit a PowerShell 7 module path while launching Windows PowerShell.
Import-Module (Join-Path $PSHOME 'Modules/Microsoft.PowerShell.Utility/Microsoft.PowerShell.Utility.psd1')

$project = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../games/robos-rts'))
$sourceIcon = Join-Path $project 'icon.ico'
$cacheDir = Join-Path $env:LOCALAPPDATA 'Programs/RobOS/icons'
$hash = (Get-FileHash -LiteralPath $sourceIcon).Hash
$cachedIcon = Join-Path $cacheDir ('source-robos-rts-' + $hash.Substring(0, 10).ToLowerInvariant() + '.ico')
$changedItems = @()

if (!(Test-Path -LiteralPath $cachedIcon) -or (Get-FileHash -LiteralPath $cachedIcon).Hash -ne $hash) {
    [IO.Directory]::CreateDirectory($cacheDir) | Out-Null
    [IO.File]::Copy($sourceIcon, $cachedIcon, $true)
    $changedItems += $cachedIcon
}

$shortcutName = 'RobOS Starfall Command (From Source).lnk'
$shortcutFolders = @(
    [Environment]::GetFolderPath('DesktopDirectory')
    (Join-Path ([Environment]::GetFolderPath('Programs')) 'RobOS (From Source)')
    (Join-Path $env:APPDATA 'Microsoft/Internet Explorer/Quick Launch/User Pinned/TaskBar')
)
$shell = New-Object -ComObject WScript.Shell
foreach ($folder in $shortcutFolders) {
    if (!$folder) { continue }
    $shortcutPath = Join-Path $folder $shortcutName
    if (!(Test-Path -LiteralPath $shortcutPath -PathType Leaf)) { continue }
    $shortcut = $shell.CreateShortcut($shortcutPath)
    if ($shortcut.WorkingDirectory -ine $project) { continue }
    if ($shortcut.IconLocation -ine "$cachedIcon,0") {
        $shortcut.IconLocation = "$cachedIcon,0"
        $shortcut.Save()
        $changedItems += $shortcutPath
    }
}

if ($changedItems.Count -gt 0) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class RobosStarfallIcon {
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    public static extern void SHChangeNotify(int change, uint flags, string path, IntPtr unused);
}
'@
    foreach ($item in $changedItems) {
        # SHCNE_UPDATEITEM with a Unicode path refreshes this item in Explorer.
        [RobosStarfallIcon]::SHChangeNotify(0x2000, 0x0005, $item, [IntPtr]::Zero)
    }
}
