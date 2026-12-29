# Grand Theft Oxygen: installs and updates the mod, switches between versions, and collects the logs.
# The .cmd files next to the "setup" folder start this. Works with the PowerShell that comes with Windows.
#
#   gto.ps1 install|switch|logs [folder] [-Yes]
#   gto.ps1 backdrop [picture] [-Yes]
#
# It only touches these, all in the folder with vodka.exe, vodka-continued.exe, larp.exe or tequila.exe:
#   packages\grand_theft_oxygen   the mod
#   scripts\gto_backdrop*         a picture of yours behind "Which Vice City?", if you want one
#   gto-versions                  the versions you had before, and copies of your settings
# Settings, scores and test answers are in scripts\.data and stay where they are. If they are gone, the newest copy goes back.
param([string]$What = 'install', [string]$Folder = '', [switch]$Yes)

$ErrorActionPreference = 'Stop'
$Id = 'grand_theft_oxygen'
$Characters = 30 # how many the characters setup makes
$Games = 'vodka', 'vodka-continued', 'larp', 'larpcity', 'tequila'
$Exes = 'vodka.exe, vodka-continued.exe, larp.exe or tequila.exe'
$Here = Split-Path -Parent $PSScriptRoot
$Notes = Join-Path $env:LOCALAPPDATA 'GrandTheftOxygen'
$Remembered = Join-Path $Notes 'runner.txt'

function Say([string]$Text = '', [string]$Color = 'Gray') { Write-Host "  $Text" -ForegroundColor $Color }
function Stop-Here([string]$Text) { throw [System.InvalidOperationException]::new($Text) }
function At([string]$Base) { $p = $Base; foreach ($part in $args) { $p = Join-Path $p $part }; $p }

# --- Which version ------------------------------------------------------------------------------------------

function Get-Version([string]$Package) {
    if (-not (Test-Path -LiteralPath (Join-Path $Package 'vise.mod.json'))) { return $null }
    $file = At $Package 'scripts' 'lib' 'version.luau'
    if (Test-Path -LiteralPath $file) {
        $found = [regex]::Match([IO.File]::ReadAllText($file), 'number\s*=\s*(\d+)')
        if ($found.Success) { return "version $($found.Groups[1].Value)" }
    }
    # These did not say it themselves yet.
    if (Test-Path -LiteralPath (At $Package 'scripts' 'lib' 'core' 'trial.luau')) { return 'version 16' }
    if (Test-Path -LiteralPath (At $Package 'scripts' 'lib' 'modes' 'testing.luau')) { return 'version 15' }
    return 'an older version'
}

function Get-Files([string]$Root) {
    $full = (Get-Item -LiteralPath $Root).FullName
    $list = @{}
    foreach ($f in Get-ChildItem -LiteralPath $Root -Recurse -File -Force) {
        $list[$f.FullName.Substring($full.Length)] = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
    }
    $list
}

function Test-Same([string]$A, [string]$B) {
    $x = Get-Files $A
    $y = Get-Files $B
    if ($x.Count -ne $y.Count) { return $false }
    foreach ($name in $x.Keys) { if ($y[$name] -ne $x[$name]) { return $false } }
    return $true
}

# --- Which folder -------------------------------------------------------------------------------------------

# The folder with the game's exe in it, for a folder that somebody picked. Or nothing.
function Get-Runner([string]$Path) {
    if (-not $Path) { return }
    $Path = $Path.Trim().Trim('"', "'")
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return }
    if (Test-Path -LiteralPath $Path -PathType Leaf) { $Path = Split-Path -Parent $Path }
    # Tequila keeps its experimental version in a folder of its own, with a tequila.exe in it that isn't the one to use.
    if (Test-Path -LiteralPath (Join-Path $Path 'tequila-native.exe')) { $Path = Split-Path -Parent $Path }
    foreach ($try in $Path, (Join-Path $Path 'bin'), (At $Path 'Larp' 'bin'), (At $Path 'target' 'release')) {
        foreach ($game in $Games) {
            if (Test-Path -LiteralPath (Join-Path $try "$game.exe")) { return (Get-Item -LiteralPath $try).FullName }
        }
    }
}

function Find-Runners {
    $places = @()
    $up = $Here
    for ($i = 0; $i -lt 4 -and $up; $i++) { $places += $up; $up = Split-Path -Parent $up }
    foreach ($name in 'vodka', 'Vodka Continued', 'larp', 'larpcity', 'larp-more-better', 'Tequila') { $places += Join-Path $env:LOCALAPPDATA $name }
    $sources = At $env:LOCALAPPDATA 'AmericasLauncher' 'sources'
    if (Test-Path -LiteralPath $sources) {
        $places += @(Get-ChildItem -LiteralPath $sources -Directory | ForEach-Object { $_.FullName; Get-ChildItem -LiteralPath $_.FullName -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName } })
    }
    $found = @()
    foreach ($place in $places) {
        $runner = Get-Runner $place
        if ($runner -and $found -notcontains $runner) { $found += $runner }
    }
    $found
}

function Show-Runner([string]$Runner) {
    $version = Get-Version (At $Runner 'packages' $Id)
    if ($version) { "$Runner  ($version)" } else { "$Runner  (the mod is not in it)" }
}

function Select-Runner {
    if ($Folder) {
        $runner = Get-Runner $Folder
        if (-not $runner) { Stop-Here "There is no $Exes in $Folder" }
    } else {
        $runner = $null
        if (Test-Path -LiteralPath $Remembered) { $runner = Get-Runner ([IO.File]::ReadAllText($Remembered)) }
        if ($runner -and -not $Yes) {
            Say "Your game folder: $runner"
            $answer = Read-Host '  Press Enter if that is right, or type N to pick another one'
            if ($answer -match '^\s*n') { $runner = $null }
        }
        if (-not $runner) {
            $found = @(Find-Runners)
            if ($found.Count -eq 1 -and $Yes) { $runner = $found[0] }
            while (-not $runner) {
                if ($found.Count -gt 0) {
                    Say 'Which one do you play with?' 'White'
                    for ($i = 0; $i -lt $found.Count; $i++) { Say "$($i + 1)  $(Show-Runner $found[$i])" }
                    $ask = '  Type its number, or drag another folder in here, and press Enter'
                } else {
                    Say "I need the folder with $Exes in it." 'White'
                    $ask = '  Drag that folder in here and press Enter'
                }
                $answer = "$(Read-Host $ask)".Trim()
                if (-not $answer) { Stop-Here 'No folder picked, so nothing was changed.' }
                $number = 0
                if ([int]::TryParse($answer, [ref]$number)) {
                    if ($number -ge 1 -and $number -le $found.Count) { $runner = $found[$number - 1] }
                } else {
                    $runner = Get-Runner $answer
                }
                if (-not $runner) { Say 'That is not it.' 'Yellow' }
            }
        }
    }
    New-Item -ItemType Directory -Force -Path $Notes | Out-Null
    [IO.File]::WriteAllText($Remembered, $runner)
    $runner
}

function Assert-GameClosed {
    $running = @(Get-Process -Name ($Games + 'tequila-native') -ErrorAction SilentlyContinue)
    if ($running.Count -gt 0) { Stop-Here "The game is still running ($($running[0].ProcessName).exe). Close it and start this again. Nothing was changed." }
}

# --- Putting a version in -----------------------------------------------------------------------------------

# An update of the game's launcher can empty the scripts folder, and our settings and scores with it. The newest copy we
# kept goes back in then, never over a file that is there. Returns the day of that copy.
function Restore-Settings([string]$Runner) {
    $data = At $Runner 'scripts' '.data' "$Id.json"
    if (Test-Path -LiteralPath $data) { return $null }
    $copies = @(Get-ChildItem -Path (Join-Path $Runner 'gto-versions') -Filter 'settings-*.json' -File -ErrorAction SilentlyContinue)
    $copies += @(Get-ChildItem -Path $Notes -Filter 'settings.json' -File -ErrorAction SilentlyContinue)
    $best = $copies | Where-Object { $_.Length -gt 2 } | Sort-Object LastWriteTime | Select-Object -Last 1
    if (-not $best) { return $null }
    try {
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $data) | Out-Null
        Copy-Item -LiteralPath $best.FullName -Destination $data
    } catch { return $null } # the mod starts with the usual settings then
    # Never in this folder before, as far as it shows: then nothing was lost here.
    $script:FirstTime = $best.Name -eq 'settings.json' -and -not $script:HadMod
    return $best.LastWriteTime.ToString('MMMM d, HH:mm', [Globalization.CultureInfo]::InvariantCulture)
}

# Copies $From into the game. What is in there now goes to gto-versions. If a step fails, all is as it was.
function Set-Version([string]$Runner, [string]$From) {
    $new = Get-Version $From
    $live = At $Runner 'packages' $Id
    $store = Join-Path $Runner 'gto-versions'
    $stamp = Get-Date -Format 'yyyy-MM-dd-HHmmss'
    New-Item -ItemType Directory -Force -Path $store, (Join-Path $Runner 'packages') | Out-Null

    $data = At $Runner 'scripts' '.data' "$Id.json"
    if (Test-Path -LiteralPath $data) {
        Copy-Item -LiteralPath $data -Destination (Join-Path $store "settings-$stamp.json")
        # And one outside the game folder, for when a launcher makes a new one.
        New-Item -ItemType Directory -Force -Path $Notes | Out-Null
        Copy-Item -LiteralPath $data -Destination (Join-Path $Notes 'settings.json') -Force
    }

    $fresh = Join-Path $store "incoming-$stamp"
    Copy-Item -LiteralPath $From -Destination $fresh -Recurse -Force
    if (-not (Test-Same $From $fresh)) {
        Remove-Item -LiteralPath $fresh -Recurse -Force
        Stop-Here 'The files did not copy well. Is the disk full? Nothing was changed.'
    }

    $old = $null
    $kept = $null
    $script:HadMod = (Test-Path -LiteralPath $live) -or (Test-Path -LiteralPath (Join-Path $store 'last.txt'))
    if (Test-Path -LiteralPath $live) {
        $old = Get-Version $live
        if (-not $old) { $old = 'an unknown version' }
        $kept = Join-Path $store $old
        if (Test-Path -LiteralPath $kept) { $kept = Join-Path $store "$old, $stamp" }
        try { Move-Item -LiteralPath $live -Destination $kept } catch {
            Remove-Item -LiteralPath $fresh -Recurse -Force
            Stop-Here "Windows would not let go of $live. Close the game and any window that shows that folder, and start this again. Nothing was changed."
        }
    }
    try { Move-Item -LiteralPath $fresh -Destination $live } catch {
        if ($kept) { Move-Item -LiteralPath $kept -Destination $live }
        Stop-Here "It could not be put in place: $($_.Exception.Message) Everything is as it was before."
    }
    # One copy of each version is enough, unless somebody changed files in it.
    if ($kept -and $kept -ne (Join-Path $store $old) -and (Test-Same $kept (Join-Path $store $old))) {
        Remove-Item -LiteralPath $kept -Recurse -Force
        $kept = Join-Path $store $old
    }
    if ($kept -and $old -ne $new) { [IO.File]::WriteAllText((Join-Path $store 'last.txt'), (Split-Path -Leaf $kept)) }

    Say
    if ($old -eq $new) { Say "Done. The game has $new, as before." 'Green' } elseif ($old) { Say "Done. The game had $old and now has $new." 'Green' } else { Say "Done. The game now has $new." 'Green' }
    $from = Restore-Settings $Runner
    if ($from -and $script:FirstTime) { Say "This folder had no settings of ours yet, so it got the last ones we saved for you, from $from." 'Green' }
    elseif ($from) { Say "Your settings and scores were gone, as happens when the launcher updates. They are back, as they were on $from." 'Green' }
    elseif (Test-Path -LiteralPath $data) { Say 'Your settings, scores and test answers are still there.' }
    if ((Test-Path -LiteralPath (Join-Path $Runner 'vise_core.dll')) -and -not (Test-Path -LiteralPath (At $Runner 'scripts' 'lib' 'world_nav.luau'))) {
        Say "A part of VISE is missing (scripts\lib), so the mod can't start. An update of the launcher does that. Install VISE again, then start the game." 'Yellow'
    }
    if ($kept) { Say 'To go back, use "Switch version".' }
    if (Test-Path -LiteralPath (At $Runner 'packages' '.disabled' $Id)) {
        Say 'There is also a switched-off copy in packages\.disabled. If the mod does not start, delete that one.' 'Yellow'
    }
}

function Install-Mod {
    $source = Join-Path $Here $Id
    $new = Get-Version $source
    if (-not $new) { Stop-Here "The folder $Id is missing here. Right-click the zip, choose Extract All, and start this from the new folder." }
    Say "This download has $new." 'White'
    $runner = Select-Runner
    Assert-GameClosed
    $now = Get-Version (At $runner 'packages' $Id)
    if ($now) { Say "In your game now: $now" } else { Say 'The mod is not in your game yet.' }
    if (-not (Test-Path -LiteralPath (Join-Path $runner 'vise_core.dll'))) {
        Say 'VISE does not seem to be in that folder, and the mod needs it. The guide shows how to install it.' 'Yellow'
    }
    if (-not $Yes) {
        $answer = Read-Host "  Press Enter to put $new in, or type N to stop"
        if ($answer -match '^\s*n') { Stop-Here 'Stopped. Nothing was changed.' }
    }
    Set-Version $runner $source
    # The All-In-One download has the characters setup in here, adds them after this, and says itself how that went.
    if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'characters'))) { Show-Characters $runner }
}

# This download is easy to take for the All-In-One, and without the characters the Gruesome look shows nothing.
function Show-Characters([string]$Runner) {
    $have = @(Get-ModFolders $Runner | ForEach-Object { Get-ChildItem -LiteralPath $_ -Recurse -Filter '*.character' }).Count
    Say
    Say 'This download is only the mod. Our characters, skins and clothes come with the All-In-One download.'
    if ($have -lt $Characters) { Say "Your game has $have of our $Characters characters. Get the All-In-One download to see them all." 'Yellow' }
}

function Switch-Version {
    $runner = Select-Runner
    Assert-GameClosed
    $store = Join-Path $runner 'gto-versions'
    $now = Get-Version (At $runner 'packages' $Id)
    $list = @()
    if (Test-Path -LiteralPath $store) {
        $list = @(Get-ChildItem -LiteralPath $store -Directory | Where-Object { $_.Name -notlike 'incoming-*' -and (Get-Version $_.FullName) } | Sort-Object Name -Descending)
    }
    if ($list.Count -eq 0) { Stop-Here 'There is no other version here yet. Each update keeps the one you had.' }
    if ($now) { Say "In your game now: $now" 'White' }
    $last = Join-Path $store 'last.txt'
    $usual = 0
    if (Test-Path -LiteralPath $last) {
        $name = [IO.File]::ReadAllText($last).Trim()
        for ($i = 0; $i -lt $list.Count; $i++) { if ($list[$i].Name -eq $name) { $usual = $i } }
    }
    for ($i = 0; $i -lt $list.Count; $i++) {
        $mark = ''
        if ($i -eq $usual) { $mark = '  (the one you had before)' }
        Say "$($i + 1)  $($list[$i].Name)$mark"
    }
    $pick = $usual
    if (-not $Yes) {
        $answer = "$(Read-Host "  Type a number, press Enter for $($usual + 1), or type N to stop")".Trim()
        if ($answer) {
            $number = 0
            if (-not [int]::TryParse($answer, [ref]$number) -or $number -lt 1 -or $number -gt $list.Count) { Stop-Here 'Stopped. Nothing was changed.' }
            $pick = $number - 1
        }
    }
    Set-Version $runner $list[$pick].FullName
}

# --- Collecting the logs ------------------------------------------------------------------------------------

# Reads a text file, also while the game is writing to it. Only the start and the end of a very long one.
function Read-Log([string]$Path) {
    $most = 4MB
    $stream = [IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite, Delete')
    try {
        $read = {
            param([long]$From, [int]$Count)
            [void]$stream.Seek($From, 'Begin')
            $bytes = New-Object byte[] $Count
            $got = 0
            while ($got -lt $Count) {
                $n = $stream.Read($bytes, $got, $Count - $got)
                if ($n -le 0) { break }
                $got += $n
            }
            [Text.Encoding]::UTF8.GetString($bytes, 0, $got)
        }
        $size = $stream.Length
        if ($size -le 2 * $most) { return (& $read 0 ([int]$size)) }
        return (& $read 0 $most) + "`r`n... the middle was left out ...`r`n" + (& $read ($size - $most) $most)
    } finally { $stream.Dispose() }
}

# Takes the name of whoever uses this computer out.
function Hide-Names([string]$Text) {
    $Text = [regex]::Replace($Text, '(?i)([\\/]+(?:users|home)[\\/]+)[^\\/\r\n"''<>|:*?]+', '$1...')
    $names = @($env:USERNAME, $env:COMPUTERNAME)
    if ($env:USERPROFILE) { $names += Split-Path -Leaf $env:USERPROFILE }
    foreach ($name in $names | Where-Object { $_ -and $_.Length -ge 3 } | Select-Object -Unique) {
        $Text = [regex]::Replace($Text, '(?i)(?<![A-Za-z0-9])' + [regex]::Escape($name) + '(?![A-Za-z0-9])', '...')
    }
    $Text
}

# LarpCity can have its mods folder next to the bin folder instead of in it.
function Get-ModFolders([string]$Runner) {
    @($Runner, (Split-Path -Parent $Runner)) | ForEach-Object { Join-Path $_ 'mods' } | Where-Object { Test-Path -LiteralPath $_ }
}

function Find-InMods([string]$Runner) {
    foreach ($mods in Get-ModFolders $Runner) {
        $path = At $mods @args
        if (Test-Path -LiteralPath $path) { return $path }
    }
    At $Runner 'mods' @args
}

function Get-Names([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return '(no such folder)' }
    $names = @(Get-ChildItem -LiteralPath $Path | ForEach-Object { if ($_.PSIsContainer) { "$($_.Name)\" } else { $_.Name } })
    if ($names.Count -eq 0) { return '(empty)' }
    $names -join ', '
}

function Get-Summary([string]$Runner) {
    $lines = @("Grand Theft Oxygen logs, $(Get-Date -Format 'yyyy-MM-dd HH:mm')", '')
    $version = Get-Version (At $Runner 'packages' $Id)
    if (-not $version) { $version = 'not installed' }
    $lines += "Mod: $version"
    $lines += "Game folder: $Runner"
    try {
        $lines += "Windows: $((Get-CimInstance Win32_OperatingSystem).Caption) $([Environment]::OSVersion.Version)"
        $lines += "Processor: $((Get-CimInstance Win32_Processor | Select-Object -First 1).Name)"
        foreach ($card in Get-CimInstance Win32_VideoController) { $lines += "Graphics: $($card.Name), driver $($card.DriverVersion)" }
        $lines += "Memory: $([math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)) GB"
    } catch { $lines += 'Windows would not say more about this computer.' }
    foreach ($name in 'packages', 'plugins', 'scripts') { $lines += ''; $lines += "In $name`: $(Get-Names (Join-Path $Runner $name))" }
    foreach ($mods in Get-ModFolders $Runner) {
        $lines += ''
        $lines += "In $mods`: $(Get-Names $mods)"
        $lines += "Characters: $(@(Get-ChildItem -LiteralPath $mods -Recurse -Filter '*.character').Count)"
    }
    $lines -join "`r`n"
}

function Save-Logs {
    $runner = Select-Runner
    $stamp = Get-Date -Format 'yyyy-MM-dd-HHmm'
    $work = Join-Path ([IO.Path]::GetTempPath()) "gto-logs-$PID"
    New-Item -ItemType Directory -Force -Path $work | Out-Null
    try {
        $wanted = [ordered]@{
            'vise.log'               = Join-Path $runner 'vise.log'
            'vicerpf_mods.log'       = Find-InMods $runner 'vicerpf_mods.log'
            'characters-loader.txt'  = Find-InMods $runner 'Custom Characters' 'loader' 'log.txt'
            'characters-list.txt'    = Find-InMods $runner 'Custom Characters' 'loader' 'list.txt'
            'characters-setup.txt'   = Join-Path $Notes 'error.txt'
            'install.txt'            = Join-Path $Notes 'install.txt'
            'skin-colors.txt'        = Join-Path $Notes 'skin-colors.txt'
            'worn-clothes.txt'       = Join-Path $Notes 'worn-clothes.txt'
            'player-skins.txt'       = Join-Path $Notes 'player-skins.txt'
            'wounds.txt'             = Join-Path $Notes 'wounds.txt'
            'vise-install.txt'       = Join-Path $Notes 'vise-install.txt'
            'vise-before-remove.log' = Join-Path $Notes 'vise-before-remove.log'
            'settings.json'          = At $runner 'scripts' '.data' "$Id.json"
        }
        foreach ($name in $wanted.Keys) {
            if (Test-Path -LiteralPath $wanted[$name] -PathType Leaf) {
                $text = Read-Log $wanted[$name]
                if ($name -eq 'settings.json') {
                    try {
                        $history = @((ConvertFrom-Json $text).history) | Where-Object { $_ }
                        if ($history) {
                            $words = ($history -join "`n----------------------------------------`n") -replace "`r?`n", "`r`n"
                            [IO.File]::WriteAllText((Join-Path $work 'gto-history.txt'), (Hide-Names $words))
                            Say 'gto-history.txt: our own lines from the last few times you played'
                        }
                    } catch { Say 'The settings file could not be read, so there is no history.' 'Yellow' }
                }
                [IO.File]::WriteAllText((Join-Path $work $name), (Hide-Names $text))
                Say $name
            } else {
                Say "$name is not there" 'DarkGray'
            }
        }
        [IO.File]::WriteAllText((Join-Path $work 'summary.txt'), (Hide-Names (Get-Summary $runner)))
        Say 'summary.txt: your version, computer and the names of your other mods'

        $desktop = [Environment]::GetFolderPath('Desktop')
        if (-not $desktop -or -not (Test-Path -LiteralPath $desktop)) { $desktop = $Here }
        $zip = Join-Path $desktop "GTO-logs-$stamp.zip"
        Compress-Archive -Path (Join-Path $work '*') -DestinationPath $zip -Force
        Say
        Say "Done. Send this file: $zip" 'Green'
        Say 'Your Windows user name and computer name were taken out.'
        if (-not $Yes) { try { Start-Process explorer.exe "/select,`"$zip`"" } catch { } }
    } finally { Remove-Item -LiteralPath $work -Recurse -Force }
}

# --- A picture of your own behind "Which Vice City?" ----------------------------------------------------------

function Select-Picture {
    if ($Yes) { Stop-Here 'Say which picture.' }
    Add-Type -AssemblyName System.Windows.Forms
    $window = New-Object System.Windows.Forms.OpenFileDialog
    $window.Title = 'Pick a picture for the page after loading'
    $window.Filter = 'Pictures|*.jpg;*.jpeg;*.png;*.bmp'
    if ($window.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { Stop-Here 'No picture picked, so nothing was changed.' }
    $window.FileName
}

# The part of a picture with the shape we need: x, y, width, height. A little more is taken off the bottom than off the top.
function Get-Cut([int]$Width, [int]$Height, [double]$Shape) {
    if ($Width / $Height -gt $Shape) {
        $w = [int][Math]::Round($Height * $Shape)
        return [int][Math]::Floor(($Width - $w) / 2), 0, $w, $Height
    }
    $h = [Math]::Min($Height, [int][Math]::Round($Width / $Shape))
    return 0, [int][Math]::Floor(($Height - $h) * 0.4), $Width, $h
}

# The mod can't tell the shape of a picture, so it gets one of two: 16:9, or 32:9 for a very wide one. VISE takes none over
# 2048 pixels wide or high, so a large one is cut into parts of 1920 by 1080, each with 4 pixels of its neighbours around it.
$Parts = '_part1.png', '_part2.png', '_part3.png', '_part4.png'
$Halves = '_wide1.png', '_wide2.png'
function Set-Backdrop {
    $picture = $Folder.Trim().Trim('"', "'")
    $script:Folder = ''
    if (-not $picture) { $picture = Select-Picture }
    if (-not (Test-Path -LiteralPath $picture -PathType Leaf)) { Stop-Here "There is no picture $picture" }
    $picture = (Get-Item -LiteralPath $picture).FullName
    # One that lies in a game's scripts folder is meant for that game, not for the one we remember.
    $runner = $null
    $around = Split-Path -Parent $picture
    if ((Split-Path -Leaf $around) -eq 'scripts') { $runner = Get-Runner (Split-Path -Parent $around) }
    if (-not $runner) { $runner = Select-Runner }
    $scripts = Join-Path $runner 'scripts'
    if (-not (Test-Path -LiteralPath $scripts)) { Stop-Here "There is no scripts folder in $runner. Install VISE and the mod first." }

    # Room for four. The next one takes the place of one of them.
    $endings = $Parts + $Halves + '.png', '.jpg', '_wide.png'
    $number = 0
    # One that is there already stays where it is, only cut anew.
    if ((Split-Path -Parent $picture) -eq (Get-Item -LiteralPath $scripts).FullName -and (Split-Path -Leaf $picture) -match '^gto_backdrop_([1-4])(_wide)?\.(png|jpg)$') { $number = [int]$Matches[1] }
    for ($i = 1; $i -le 4 -and -not $number; $i++) {
        if (@($endings | Where-Object { Test-Path -LiteralPath (Join-Path $scripts "gto_backdrop_$i$_") }).Count -eq 0) { $number = $i }
    }
    if (-not $number -and $Yes) { $number = 4 }
    while (-not $number) {
        $answer = "$(Read-Host '  You have four pictures already. Type the number of the one to replace, 1 to 4, or N to stop')".Trim()
        if ($answer -match '^n') { Stop-Here 'Nothing was changed.' }
        if ($answer -match '^[1-4]$') { $number = [int]$answer }
    }

    Add-Type -AssemblyName System.Drawing
    try { $from = [System.Drawing.Image]::FromFile($picture) } catch {
        Stop-Here 'Windows cannot read that picture. Open it in Paint, save it as PNG and try that one.'
    }
    $to = $null
    $made = @()
    try {
        # Photos from a phone can lie on their side and say so.
        if ($from.PropertyIdList -contains 274) {
            switch ([int]($from.GetPropertyItem(274).Value | Measure-Object -Maximum).Maximum) {
                3 { $from.RotateFlip([System.Drawing.RotateFlipType]::Rotate180FlipNone) }
                6 { $from.RotateFlip([System.Drawing.RotateFlipType]::Rotate90FlipNone) }
                8 { $from.RotateFlip([System.Drawing.RotateFlipType]::Rotate270FlipNone) }
            }
        }
        $wide = $from.Width / $from.Height -gt 2.6
        $shape = if ($wide) { 32 / 9 } else { 16 / 9 }
        $x, $y, $w, $h = Get-Cut $from.Width $from.Height $shape
        $width = if ($wide -or $w -gt 2048) { 3840 } else { 1920 }
        $height = [int][Math]::Round($width / $shape)
        $names = @(if ($wide) { $Halves } elseif ($width -gt 2048) { $Parts } else { '.png' })
        $margin = if ($names.Count -gt 1) { 4 } else { 0 }
        $edges = New-Object System.Drawing.Imaging.ImageAttributes
        $edges.SetWrapMode([System.Drawing.Drawing2D.WrapMode]::TileFlipXY) # else the edges get a pale line
        for ($i = 0; $i -lt $names.Count; $i++) {
            $to = New-Object System.Drawing.Bitmap((1920 + 2 * $margin), (1080 + 2 * $margin), [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
            $pen = [System.Drawing.Graphics]::FromImage($to)
            try {
                $pen.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                $pen.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
                $where = New-Object System.Drawing.Rectangle(($margin - 1920 * ($i % 2)), ($margin - 1080 * [int][Math]::Floor($i / 2)), $width, $height)
                # Its own edge once more under it, for the margin where there is no neighbour.
                $under = New-Object System.Drawing.Rectangle(($where.X - $margin), ($where.Y - $margin), ($width + 2 * $margin), ($height + 2 * $margin))
                if ($margin) { $pen.DrawImage($from, $under, $x, $y, $w, $h, [System.Drawing.GraphicsUnit]::Pixel, $edges) }
                $pen.DrawImage($from, $where, $x, $y, $w, $h, [System.Drawing.GraphicsUnit]::Pixel, $edges)
            } finally { $pen.Dispose() }
            $fresh = Join-Path $scripts "gto_backdrop_$number$($names[$i]).new"
            $made += $fresh
            $to.Save($fresh, [System.Drawing.Imaging.ImageFormat]::Png)
            $to.Dispose()
        }
        $edges.Dispose()
    } finally {
        $from.Dispose()
        if ($to) { $to.Dispose() }
    }
    foreach ($old in $endings) {
        $path = Join-Path $scripts "gto_backdrop_$number$old"
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    }
    foreach ($file in $made) { Move-Item -LiteralPath $file -Destination ($file -replace '\.new$', '') -Force }
    Say
    Say "Done. This is your picture number $number, in $scripts" 'Green'
    Say 'To see it: our settings (END), Extras, Detour, "What is behind that page" on "My own picture".' 'White'
    if ($number -ne 1) { Say "And `"Which of my pictures`" on $number." 'White' }
    Say 'If the game is running, start it again.'
}

# ------------------------------------------------------------------------------------------------------------

Write-Host
if (-not $Yes) { Say 'Grand Theft Oxygen, by The GTO Team'; Say }
try {
    switch ($What) {
        'install' { Install-Mod }
        'switch' { Switch-Version }
        'logs' { Save-Logs }
        'backdrop' { Set-Backdrop }
        default { Stop-Here "I don't know how to '$What'." }
    }
} catch [System.InvalidOperationException] {
    Say
    Say $_.Exception.Message 'Yellow'
    exit 1
} catch {
    Say
    Say "That did not work: $($_.Exception.Message)" 'Red'
    Say "Please report this with a picture of this window, as the read-me says. ($($_.InvocationInfo.ScriptLineNumber))"
    exit 1
}
