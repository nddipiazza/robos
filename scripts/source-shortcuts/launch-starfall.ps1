param(
    [switch]$InstallShortcuts,
    [switch]$CheckBackends,
    [switch]$BenchmarkFinalWave
)

$ErrorActionPreference = 'Stop'
# A source launch can inherit a PowerShell 7 module path.
Import-Module (Join-Path $PSHOME 'Modules/Microsoft.PowerShell.Utility/Microsoft.PowerShell.Utility.psd1')
$project = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../games/robos-rts'))
$tools = Join-Path $env:USERPROFILE '.cache/robos-tools'
$vanilla = Join-Path $tools 'godot-4.8/Godot_v4.8-stable_win64.exe'
if ($env:GODOT_BIN -and (Test-Path -LiteralPath $env:GODOT_BIN -PathType Leaf)) {
    $vanilla = $env:GODOT_BIN
}
$mono = Join-Path $tools 'godot-4.8-dotnet/Godot_v4.8-stable_mono_win64'
$dotnet = Join-Path $tools 'dotnet-10-sdk'
$monoExe = Join-Path $mono 'Godot_v4.8-stable_mono_win64.exe'

if ($InstallShortcuts) {
    $name = 'RobOS Starfall Command (From Source).lnk'
    $folders = @(
        [Environment]::GetFolderPath('DesktopDirectory')
        (Join-Path ([Environment]::GetFolderPath('Programs')) 'RobOS (From Source)')
        (Join-Path $env:APPDATA 'Microsoft/Internet Explorer/Quick Launch/User Pinned/TaskBar')
    )
    $shell = New-Object -ComObject WScript.Shell
    $launcher = Join-Path $PSScriptRoot 'launch-starfall.ps1'
    foreach ($folder in $folders) {
        if (-not $folder) { continue }
        $path = Join-Path $folder $name
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
        $link = $shell.CreateShortcut($path)
        if ($link.WorkingDirectory -ine $project) { continue }
        $link.TargetPath = Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/powershell.exe'
        $link.Arguments = '-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}"' -f $launcher
        $link.Save()
        Write-Output "Updated $path"
    }
    & (Join-Path $PSScriptRoot 'repair-starfall-icon.ps1')
    return
}

function Test-CurrentArtifact($file, $sources) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return $false }
    $stamp = (Get-Item -LiteralPath $file).LastWriteTimeUtc
    foreach ($source in $sources) {
        if ($source.LastWriteTimeUtc -gt $stamp) { return $false }
    }
    return $true
}

function Get-NativeManifest {
    $native = Join-Path $project 'native'
    $build = Join-Path $project '.godot/starfall-native-4.8'
    $dll = Join-Path $build 'Release/libstarfall_native.dll'
    $manifest = Join-Path $build 'Release/starfall_native.gdextension'
    $compiler = Get-ChildItem -LiteralPath (Join-Path $tools 'llvm-mingw') -Filter 'clang++.exe' -Recurse -File -ErrorAction SilentlyContinue |
        Select-Object -First 1 -ExpandProperty FullName
    $sources = @(
        Get-Item -LiteralPath (Join-Path $native 'CMakeLists.txt')
        Get-ChildItem -LiteralPath @((Join-Path $native 'godot'), (Join-Path $native 'src'), (Join-Path $native 'include')) -Recurse -File |
            Where-Object { $_.Extension -in @('.cpp', '.hpp', '.h') }
    )
    if (-not (Test-CurrentArtifact $dll $sources) -or -not (Test-Path -LiteralPath $manifest)) {
        $cmake = Get-ChildItem -LiteralPath (Join-Path $tools 'cmake') -Filter 'cmake.exe' -Recurse -File -ErrorAction SilentlyContinue |
            Select-Object -First 1 -ExpandProperty FullName
        if (-not $cmake) { return }
        if (-not (Test-Path -LiteralPath (Join-Path $build 'CMakeCache.txt'))) {
            $godotCpp = Join-Path $tools 'godot-cpp-4.8'
            $ninja = Join-Path $tools 'ninja/ninja.exe'
            if (-not $compiler -or -not (Test-Path -LiteralPath $ninja) -or -not (Test-Path -LiteralPath $godotCpp)) { return }
            $configure = @('-DCMAKE_BUILD_TYPE=Release', '-DBUILD_TESTING=OFF',
                "-DCMAKE_MAKE_PROGRAM=$ninja", "-DCMAKE_CXX_COMPILER=$compiler", "-DGODOT_CPP_DIR=$godotCpp")
            $python = Join-Path $tools 'starfall-voice-venv/Scripts/python.exe'
            if (Test-Path -LiteralPath $python -PathType Leaf) { $configure += "-DPython3_EXECUTABLE=$python" }
            & $cmake -S $native -B $build -G Ninja @configure | Out-Host
            if ($LASTEXITCODE -ne 0) { return }
        }
        & $cmake --build $build --config Release --target starfall_native | Out-Host
        if ($LASTEXITCODE -ne 0) { return }
    }
    if (-not (Test-Path -LiteralPath $dll) -or -not (Test-Path -LiteralPath $manifest)) { return }
    # A process can keep its DLL open while another source launch builds a new one.
    $releaseId = (Get-FileHash -LiteralPath $dll).Hash.Substring(0, 16)
    $runtime = Join-Path $tools "starfall-native-runtime/$releaseId"
    $target = Join-Path $runtime 'starfall_native.gdextension'
    if (-not (Test-Path -LiteralPath $target)) {
        [IO.Directory]::CreateDirectory($runtime) | Out-Null
        [IO.File]::Copy($dll, (Join-Path $runtime 'libstarfall_native.dll'), $true)
        if ($compiler) {
            foreach ($dependency in @('libc++.dll', 'libunwind.dll')) {
                $candidate = Join-Path (Split-Path -Parent $compiler) $dependency
                if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                    [IO.File]::Copy($candidate, (Join-Path $runtime $dependency), $true)
                }
            }
        }
        [IO.File]::Copy($manifest, $target, $true)
    }
    return $target
}

$engine = $vanilla
$gameArgs = @()
$assembly = Join-Path $project '.godot/mono/temp/bin/Debug/Starfall.Managed.dll'
$sdk = Join-Path $dotnet 'dotnet.exe'
if ((Test-Path -LiteralPath $monoExe) -and (Test-Path -LiteralPath $sdk)) {
    $env:DOTNET_ROOT = $dotnet
    $csproj = Join-Path $project 'Starfall.Managed.csproj'
    $managedSources = @(Get-Item -LiteralPath $csproj) + @(Get-ChildItem -LiteralPath (Join-Path $project 'managed') -Filter '*.cs' -Recurse -File)
    $managedReady = Test-CurrentArtifact $assembly $managedSources
    if (-not $managedReady) {
        & $sdk build $csproj '-p:Optimize=true' "-p:RestoreSources=$mono/GodotSharp/Tools/nupkgs" --nologo --verbosity minimal | Out-Host
        $managedReady = $LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $assembly)
    }
    if ($managedReady) {
        $engine = $monoExe
        $gameArgs += '--managed-vision'
    }
}
try {
    $extension = Get-NativeManifest
    if ($extension) {
        $gameArgs += @("--native-combat=$extension", "--native-movement=$extension")
    }
} catch {
    Write-Warning "Starfall could not prepare its native engine. $($_.Exception.Message)"
}
if (-not (Test-Path -LiteralPath $engine)) { throw "Starfall could not find its Godot runtime at $engine" }
if ($CheckBackends -or $BenchmarkFinalWave) {
    if ($gameArgs.Count -ne 3) { throw 'Starfall could not prepare all optimized backends.' }
    $console = $engine.Substring(0, $engine.Length - 4) + '_console.exe'
    if ($BenchmarkFinalWave) {
        & $console --path $project --resolution 1280x720 --disable-vsync --script res://tests/e2e/coop_supply_benchmark.gd -- 200 --late-wave "--native-combat=$extension" --native-movement $extension --managed-vision
    } else {
        $startup = @(& $console --headless --path $project --quit-after 12 -- @gameArgs)
        $startupStatus = $LASTEXITCODE
        $startup | Write-Output
        $backendsLine = $startup | Where-Object { $_ -like '[[]StarfallBackends]*' } | Select-Object -First 1
        if ($startupStatus -ne 0 -or -not $backendsLine) { throw 'Starfall failed its backend startup check.' }
        $backends = $backendsLine.Substring('[StarfallBackends] '.Length) | ConvertFrom-Json
        if (-not ($backends.native_combat -and $backends.native_movement -and $backends.managed_vision)) {
            throw 'Starfall did not load every requested backend.'
        }
        exit 0
    }
    exit $LASTEXITCODE
}

# A visible window is the requested game. The shortcut hides the launcher shell.
$arguments = @('--path', ('"{0}"' -f $project))
if ($gameArgs.Count) {
    $arguments += '--'
    $arguments += $gameArgs | ForEach-Object { '"{0}"' -f $_ }
}
Start-Process -FilePath $engine -ArgumentList $arguments -WorkingDirectory $project
