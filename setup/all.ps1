# Grand Theft Oxygen: puts the mod, its characters and its skins in the game in one go, or takes them out.
# "Install or update.cmd" and "Remove.cmd" start this. Works with the PowerShell that comes with Windows.
#
#   all.ps1 install|remove [folder] [-Yes] [-ModOnly]
#
# It finds the right folder and checks what is in it. The work itself is done by parts that also run by themselves:
#   setup\gto.ps1                          the mod: versions, settings, logs
#   setup\characters\add_characters.py     the characters and skins, made on this computer from the player's own game
#   setup\wounds\build_guts.py            the open wounds, made on this computer in the same way
#   setup\vise (not in every download)     VISE's own release and installer, for whoever has no VISE or an older one
# The mod goes first and stays in when the characters don't work out.
param([string]$What = 'install', [string]$Folder = '', [switch]$Yes, [switch]$ModOnly)

$ErrorActionPreference = 'Stop'
$Id = 'grand_theft_oxygen'
$Multi = 'gtomod_multi'                # the co-op mod beside it
$Games = 'vodka', 'vodka-continued', 'larp', 'larpcity', 'tequila'
$Exes = 'vodka.exe, vodka-continued.exe, larp.exe or tequila.exe'
$OldestVise = [version]'0.9.5'
$OldestViseNew = [version]'1.1.0'      # the first one that knows LMB and Tequila as they are now
function At([string]$Base) { $p = $Base; foreach ($part in $args) { $p = Join-Path $p $part }; $p }
$Here = Split-Path -Parent $PSScriptRoot
$Notes = Join-Path $env:LOCALAPPDATA 'GrandTheftOxygen'
$Remembered = Join-Path $Notes 'runner.txt'      # gto.ps1 uses this one too
$OnlyMod = Join-Path $Notes 'only-the-mod.txt'   # the folder where somebody chose to go without the characters
$Added = Join-Path $Notes 'characters.json'      # what add_characters.py put where
$Characters = Join-Path $PSScriptRoot 'characters'
$Wounds = At $PSScriptRoot 'wounds' 'build_guts.py'
$ViseFolder = Join-Path $PSScriptRoot 'vise'
$ViseLink = 'github.com/letilav0/VISE/releases/latest'
$Python = Join-Path $Characters ('python\python.exe'.Replace('\', [IO.Path]::DirectorySeparatorChar))

function Say([string]$Text = '', [string]$Color = 'Gray') { Write-Host "  $Text" -ForegroundColor $Color }
function Stop-Here([string]$Text) { throw [System.InvalidOperationException]::new($Text) }
function Note([string]$Text) {
    try {
        New-Item -ItemType Directory -Force -Path $Notes | Out-Null
        [IO.File]::AppendAllText((Join-Path $Notes 'install.txt'), "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Text`r`n")
    } catch { }
}

# --- What is in a folder ------------------------------------------------------------------------------------

function Get-Version([string]$Package) {
    if (-not (Test-Path -LiteralPath (Join-Path $Package 'vise.mod.json'))) { return $null }
    $file = At $Package 'scripts' 'lib' 'version.luau'
    if (Test-Path -LiteralPath $file) {
        $found = [regex]::Match([IO.File]::ReadAllText($file), 'number\s*=\s*(\d+)')
        if ($found.Success) { return "version $($found.Groups[1].Value)" }
    }
    return 'an older version'
}

# Whether version $A is newer than $B. Both as Get-Version says them.
function Test-Newer([string]$A, [string]$B) {
    $x = [regex]::Match($A, '^version (\d+)$')
    $y = [regex]::Match($B, '^version (\d+)$')
    $x.Success -and $y.Success -and [int]$x.Groups[1].Value -gt [int]$y.Groups[1].Value
}

function Get-Built([string]$Runner) {
    $times = foreach ($game in $Games) {
        $exe = Join-Path $Runner "$game.exe"
        if (Test-Path -LiteralPath $exe) { (Get-Item -LiteralPath $exe).LastWriteTime }
    }
    $times | Sort-Object -Descending | Select-Object -First 1
}

function Test-Vise([string]$Runner) { Test-Path -LiteralPath (Join-Path $Runner 'vise_core.dll') }

# From the file that VISE itself reads its version from, or the one that it wrote at the top of its log the last time
# the game ran. Or nothing.
function Get-ViseVersion([string]$Runner) {
    if (-not (Test-Vise $Runner)) { return }
    try {
        $found = [regex]::Match([IO.File]::ReadAllText((Join-Path $Runner 'vise-bundle.json')), '"version"\s*:\s*"v?(\d+\.\d+(\.\d+)?)')
        if ($found.Success) { return [version]$found.Groups[1].Value }
    } catch { }
    $log = Join-Path $Runner 'vise.log'
    if (-not (Test-Path -LiteralPath $log)) { return }
    try {
        $top = (Get-Content -LiteralPath $log -TotalCount 60) -join "`n"
        $found = [regex]::Match($top, '\bversion=v?(\d+\.\d+(\.\d+)?)')
        if ($found.Success) { return [version]$found.Groups[1].Value }
    } catch { }
}

# One setting from vise.ini, or nothing.
function Get-ViseSetting([string]$Runner, [string]$Name) {
    try {
        $found = [regex]::Match([IO.File]::ReadAllText((Join-Path $Runner 'vise.ini')), "(?im)^[ \t]*$Name[ \t]*=[ \t]*([^;#\r\n]*)")
        if ($found.Success) { return $found.Groups[1].Value.Trim() }
    } catch { }
}

# Whether that VISE can run scripts. Vodka Continued's "Quit Game" puts in a small VISE without that part.
function Test-ViseScripts([string]$Runner) {
    $plugins = Get-ViseSetting $Runner 'plugins_dir'
    if (-not $plugins) { $plugins = 'plugins' }
    [bool]@(Get-ChildItem -LiteralPath (Join-Path $Runner $plugins) -Recurse -Filter 'vise-luau.asi*' -ErrorAction SilentlyContinue).Count
}

# Whether it is told to draw nothing over the game, to keep frame generation. "Quit Game" sets that too.
function Test-ViseHidden([string]$Runner) { (Test-Vise $Runner) -and (Get-ViseSetting $Runner 'frame_gen_compat') -eq 'safe' }

# What add_characters.py noted for this folder: the name it knows the folder by, its files and its mods folder.
function Get-Added([string]$Runner) {
    if (-not (Test-Path -LiteralPath $Added)) { return }
    try { $note = ConvertFrom-Json ([IO.File]::ReadAllText($Added)) } catch { return }
    if ($note.runner -eq $Runner) { return @{ Name = $note.runner; Files = @($note.files); Mods = (Join-Path $Runner 'mods'); Game = $note.game } }
    if ($note.runners) {
        foreach ($p in $note.runners.PSObject.Properties) {
            if ($p.Name -eq $Runner) {
                $mods = $p.Value.mods
                if (-not $mods) { $mods = Join-Path $Runner 'mods' }
                return @{ Name = $p.Name; Files = @($p.Value.files); Mods = $mods; Game = $p.Value.game }
            }
        }
    }
}

function Get-CharacterCount([string]$Runner) {
    $it = Get-Added $Runner
    if (-not $it) { return 0 }
    @($it.Files | Where-Object { $_ -like '*.character' -and (Test-Path -LiteralPath (Join-Path $it.Mods ($_.Replace('\', [IO.Path]::DirectorySeparatorChar)))) }).Count
}

# --- Which folder -------------------------------------------------------------------------------------------

# The folder with the game's exe in it, for a folder that somebody picked. Or nothing.
function Get-Runner([string]$Path) {
    if (-not $Path) { return }
    $Path = $Path.Trim().Trim('"', "'")
    try {
        if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return }
        if (Test-Path -LiteralPath $Path -PathType Leaf) { $Path = Split-Path -Parent $Path }
        # Tequila keeps its experimental version in a folder of its own, with a tequila.exe in it that isn't the one to use.
        if (Test-Path -LiteralPath (Join-Path $Path 'tequila-native.exe')) { $Path = Split-Path -Parent $Path }
        foreach ($try in $Path, (Join-Path $Path 'bin'), (At $Path 'Larp' 'bin'), (At $Path 'target' 'release')) {
            foreach ($game in $Games) {
                if (Test-Path -LiteralPath (Join-Path $try "$game.exe") -PathType Leaf) { return (Get-Item -LiteralPath $try).FullName }
            }
        }
    } catch { }
}

# What somebody plays with there, by its name.
function Get-Kind([string]$Runner) {
    if (Test-Path -LiteralPath (Join-Path $Runner 'tequila.exe')) { return 'Tequila' }
    if (Test-Path -LiteralPath (Join-Path $Runner 'vodka-continued.exe')) { return 'Vodka Continued' }
    if (Test-Path -LiteralPath (Join-Path $Runner 'vodka.exe')) { return 'VODKA' }
    # LMB's program is called larp.exe too, in its own folder or in the "bin" folder there.
    $around = @($Runner)
    if ((Split-Path -Leaf $Runner) -eq 'bin') { $around += Split-Path -Parent $Runner }
    foreach ($folder in $around) {
        if ((Split-Path -Leaf $folder) -match '^(lmb|larp[ -]?more[ -]?better)') { return 'LMB' }
        foreach ($file in 'larp-launcher.exe', 'lmb.toml') { if (Test-Path -LiteralPath (Join-Path $folder $file)) { return 'LMB' } }
    }
    'LarpCity'
}

function Get-OldestVise([string]$Runner) { if ((Get-Kind $Runner) -in 'LMB', 'Tequila') { $OldestViseNew } else { $OldestVise } }

# The folders right inside $Path, without a fuss about those that Windows won't show.
function Get-Inside([string]$Path, [string]$Like = '.') {
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Container)) { return }
    Get-ChildItem -LiteralPath $Path -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $Like } | ForEach-Object { $_.FullName }
}

# Every folder in the settings of VODKA's launcher (Vodka Continued uses the same file), Tequila's and Americas Launcher.
function Get-LauncherFolders {
    foreach ($base in $env:APPDATA, $env:LOCALAPPDATA) {
        if (-not $base) { continue }
        foreach ($file in (At $base 'app.skuza.vodka' 'launcher-config.json'), (At $base 'app.tequila.launcher' 'launcher-config.json'), (At $base 'AmericasLauncher' 'config.json')) {
            if (-not (Test-Path -LiteralPath $file)) { continue }
            try {
                foreach ($m in [regex]::Matches([IO.File]::ReadAllText($file), '"((?:[A-Za-z]:|/)(?:[^"\\]|\\.)+)"')) {
                    ConvertFrom-Json ('["' + $m.Groups[1].Value + '"]') | ForEach-Object { $_ }
                }
            } catch { }
        }
    }
}

function Find-Runners([string]$Before) {
    $places = @($Before)
    $up = $Here
    while ($up) { $places += $up; $up = Split-Path -Parent $up }
    if (Test-Path -LiteralPath $Added) {
        try {
            $note = ConvertFrom-Json ([IO.File]::ReadAllText($Added))
            $places += $note.runner, $note.last
            if ($note.runners) { $places += @($note.runners.PSObject.Properties | ForEach-Object { $_.Name }) }
        } catch { }
    }
    $places += @(Get-LauncherFolders)
    foreach ($source in Get-Inside (At $env:LOCALAPPDATA 'AmericasLauncher' 'sources')) { $places += $source; $places += @(Get-Inside $source) }

    # Anything called vodka, larp, lmb or tequila in the usual places, such as CNF-Larp-Community, and the folders in it.
    $around = @($env:LOCALAPPDATA, (Join-Path $env:LOCALAPPDATA 'Programs'), $env:USERPROFILE, $env:ProgramFiles)
    foreach ($name in 'Desktop', 'MyDocuments') { $around += [Environment]::GetFolderPath($name) }
    if ($env:USERPROFILE) { foreach ($name in 'Desktop', 'Documents', 'Downloads', 'Games') { $around += Join-Path $env:USERPROFILE $name } }
    foreach ($drive in [IO.DriveInfo]::GetDrives()) {
        try {
            if ($drive.DriveType -eq 'Fixed' -and $drive.IsReady) { $around += $drive.Name; $around += Join-Path $drive.Name 'Games' }
        } catch { }
    }
    foreach ($base in $around | Where-Object { $_ } | Select-Object -Unique) {
        foreach ($match in Get-Inside $base 'vodka|larp|tequila|^lmb') { $places += $match; $places += @(Get-Inside $match) }
    }

    $found = @()
    foreach ($place in $places) {
        $runner = Get-Runner $place
        if ($runner -and $found -notcontains $runner) { $found += $runner }
    }
    $found | Sort-Object { Get-Built $_ } -Descending
}

function Show-Runner([string]$Runner) {
    $has = @()
    $version = Get-Version (At $Runner 'packages' $Id)
    if ($version) { $has += "our mod, $version" }
    $count = Get-CharacterCount $Runner
    if ($count) { $has += "$count of our characters" }
    if (Test-Vise $Runner) { $has += 'VISE' } else { $has += 'no VISE' }
    $kind = Get-Kind $Runner
    if ($kind -eq 'LMB') { $kind = 'larp.exe' }      # works, but we don't play on it, so our texts don't name it
    "$kind, from $((Get-Built $Runner).ToString('yyyy-MM-dd HH:mm')); has $($has -join ', ')"
}

# With -Clear this doesn't ask when there is no doubt: one folder, or the one from last time when no other is newer.
# $script:Asked says whether it did ask.
function Select-Runner([switch]$Clear) {
    $script:Asked = $false
    if ($Folder) {
        $runner = Get-Runner $Folder
        if (-not $runner) { Stop-Here "There is no $Exes in $Folder" }
        return $runner
    }
    Say 'Looking for VODKA, Vodka Continued, Tequila and LarpCity on this computer...'
    $before = $null
    if (Test-Path -LiteralPath $Remembered) { $before = Get-Runner ([IO.File]::ReadAllText($Remembered)) }
    $found = @(Find-Runners $before)
    if ($Yes) {
        if ($before) { return $before }
        if ($found.Count -eq 1) { return $found[0] }
        Stop-Here 'There is no single game folder to pick. Name it after the command.'
    }
    if ($Clear) {
        if ($found.Count -eq 1) { return $found[0] }
        if ($before -and -not @($found | Where-Object { (Get-Built $_) -gt (Get-Built $before) }).Count) { return $before }
    }
    $script:Asked = $true
    $usual = 0      # what Enter alone picks
    if ($found.Count -eq 1) { $usual = 1 }
    Say
    if ($found.Count -eq 0) {
        Say "I couldn't find VODKA, Vodka Continued, Tequila or LarpCity. I need the folder with $Exes in it." 'White'
        $ask = '  Drag that folder in here and press Enter'
    } else {
        if ($found.Count -eq 1) { Say 'I found this one:' 'White' } else { Say 'I found more than one. Which one do you play with?' 'White' }
        for ($i = 0; $i -lt $found.Count; $i++) {
            $mark = ''
            if ($before -and $found[$i] -eq $before) { $usual = $i + 1; $mark = '   <- the one from last time' }
            Say
            Say "$($i + 1)  $($found[$i])$mark" 'White'
            Say "   $(Show-Runner $found[$i])"
        }
        Say
        $ask = '  Type its number, or drag another folder in here, and press Enter'
        if ($usual) { $ask = "  Press Enter for number $usual, or type another number, or drag another folder in here" }
    }
    while ($true) {
        $answer = "$(Read-Host $ask)".Trim()
        $number = 0
        if (-not $answer) {
            if (-not $usual) { Stop-Here 'No folder picked, so nothing was changed.' }
            return $found[$usual - 1]
        }
        if ([int]::TryParse($answer, [ref]$number)) {
            if ($number -ge 1 -and $number -le $found.Count) { return $found[$number - 1] }
        } else {
            $runner = Get-Runner $answer
            if ($runner) { return $runner }
        }
        Say "There is no $Exes there." 'Yellow'
    }
}

# Counts down, and says whether a key was pressed to stop it.
function Test-Interrupted([int]$Seconds) {
    if ([Console]::IsInputRedirected) { return [bool]"$(Read-Host '  Starting. Type C to change something')".Trim() }
    while ([Console]::KeyAvailable) { [void][Console]::ReadKey($true) }
    $pressed = $false
    for ($left = $Seconds * 10; $left -gt 0 -and -not $pressed; $left--) {
        if ($left % 10 -eq 0) { Write-Host "`r  Starting in $($left / 10) seconds. Press any key to change something. " -NoNewline -ForegroundColor White }
        Start-Sleep -Milliseconds 100
        if ([Console]::KeyAvailable) { [void][Console]::ReadKey($true); $pressed = $true }
    }
    Write-Host
    $pressed
}

function Assert-GameClosed {
    $running = @(Get-Process -Name ($Games + 'tequila-native' + 'game_scarlett_master') -ErrorAction SilentlyContinue)
    if ($running.Count -gt 0) { Stop-Here "The game is still running ($($running[0].ProcessName).exe). Close it and start this again. Nothing was changed." }
}

# --- The two parts ------------------------------------------------------------------------------------------

# Don't catch the output of these two in a variable: the parts ask their questions in this window.
function Start-ModPart([string]$Runner) {
    $global:LASTEXITCODE = 0
    & (Join-Path $PSScriptRoot 'gto.ps1') install $Runner -Yes
}

function Start-CharacterPart([string]$Runner, [string[]]$Order) {
    $it = Get-Added $Runner
    if ($it) { $Runner = $it.Name }      # spelled as it was the first time, so that it knows its own files again
    $global:LASTEXITCODE = 1
    & $Python -X utf8 (Join-Path $Characters 'add_characters.py') @Order --runner $Runner
}

# --- The open wounds ----------------------------------------------------------------------------------------

# build_guts.py makes three models from a small object of the player's own game and lists them in this file.
function Test-Wounds([string]$Runner) { Test-Path -LiteralPath (At $Runner 'mods' 'gto_guts_files.txt') }

# Nothing else depends on them, so a problem here is only told. What it says goes to wounds.txt in the notes.
# Returns nothing when all went well.
function Start-WoundPart([string]$Runner, [string]$Order) {
    $work = At $Notes 'wounds'
    $log = Join-Path $Notes 'wounds.txt'
    try {
        if (-not (Test-Path -LiteralPath $Python)) { return "$(Split-Path -Leaf $Python) is missing from the download." }
        [IO.Directory]::CreateDirectory($work) | Out-Null
        if ($Order -eq 'remove') { $said = 'remove', $Runner }
        else {
            $it = Get-Added $Runner
            if (-not $it -or -not $it.Game) { return 'They need the folder of your game, which the characters part finds.' }
            $said = 'update', $it.Game, $Characters, $Runner, $work
        }
        # What a program says as an error would stop a script here, so for this one call it may not.
        $ErrorActionPreference = 'Continue'
        $global:LASTEXITCODE = 1
        $lines = @(& $Python -X utf8 $Wounds @said 2>&1 | ForEach-Object { "$_" })
        $code = $LASTEXITCODE
        $ErrorActionPreference = 'Stop'
        [IO.File]::WriteAllText($log, ($lines -join "`r`n"))
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
        if ($code -ne 0) { return "The reason is in $log" }
    } catch { return $_.Exception.Message }
}

# The loader files that VicePeds and other mods bring too. add_characters.py puts newer ones over them, so those of
# another mod are kept in gto-versions, and "Remove" puts them back. (The loader keeps other mods' files in mods\rpf itself.)
$Shared = 'vicerpf_mods.dll', 'CustomCharacters.dll', 'Custom Characters\loader\CustomCharacters.exe'

function Get-SharedPlaces([string]$Runner) {
    foreach ($where in 'mods', 'mods-beside-bin') {      # LarpCity can have its mods folder next to the bin folder
        $base = $Runner
        if ($where -ne 'mods') {
            if ((Split-Path -Leaf $Runner) -ne 'bin') { continue }
            $base = Split-Path -Parent $Runner
        }
        foreach ($file in $Shared) {
            $rel = $file.Replace('\', [IO.Path]::DirectorySeparatorChar)
            @{ Live = (At $base 'mods' $rel); Kept = (At $Runner 'gto-versions' 'other-mods-loader' $where $rel); Name = $file }
        }
    }
}

function Test-OurLoader([string]$Path) {
    $known = Join-Path $Characters 'our-loaders.txt'
    if ((Test-Path -LiteralPath $known) -and [IO.File]::ReadAllText($known) -match "(?im)^$((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash)\b") { return $true }
    $latin = [Text.Encoding]::GetEncoding(28591)
    $mark = $latin.GetString([Text.Encoding]::Unicode.GetBytes('Grand Theft Oxygen, build'))
    $latin.GetString([IO.File]::ReadAllBytes($Path)).Contains($mark)
}

# What the loader files were after our last run, one SHA256 a line: whatever is different later came from another mod.
function Get-LoaderRecord([string]$Runner) { At $Runner 'gto-versions' 'our-loader.txt' }

function Save-LoaderRecord([string]$Runner) {
    $lines = @(Get-SharedPlaces $Runner | Where-Object { Test-Path -LiteralPath $_.Live } | ForEach-Object { (Get-FileHash -LiteralPath $_.Live -Algorithm SHA256).Hash })
    [IO.File]::WriteAllText((Get-LoaderRecord $Runner), ($lines -join "`r`n"))
}

function Test-FromAnotherMod($It, $Note, [string]$Record) {
    $isLoader = $It.Name -eq 'vicerpf_mods.dll'
    if (Test-OurLoader $It.Live) { return $false }
    if (-not $Note) { return $true }
    if ($Record) { return -not $Record.Contains((Get-FileHash -LiteralPath $It.Live -Algorithm SHA256).Hash) }
    # No record yet. The first setups put in a loader without our name in it, and noted that they did.
    $isLoader -and $Note.Files -notcontains $It.Name
}

function Save-OtherLoader([string]$Runner) {
    $note = Get-Added $Runner
    $record = ''
    if (Test-Path -LiteralPath (Get-LoaderRecord $Runner)) { $record = [IO.File]::ReadAllText((Get-LoaderRecord $Runner)) }
    foreach ($it in Get-SharedPlaces $Runner) {
        if (-not (Test-Path -LiteralPath $it.Live) -or -not (Test-FromAnotherMod $it $note $record)) { continue }
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $it.Kept) | Out-Null
        Copy-Item -LiteralPath $it.Live -Destination $it.Kept -Force
        Say "Another mod's $(Split-Path -Leaf $it.Live) was there. A copy is kept, and `"Remove`" puts it back."
    }
}

# Only where a file still is. When it is gone, that other mod may be gone too, so its copy just stays where it is.
function Restore-OtherLoader([string]$Runner) {
    foreach ($it in Get-SharedPlaces $Runner) {
        if (-not (Test-Path -LiteralPath $it.Kept)) { continue }
        if (Test-OurLoader $it.Kept) { Remove-Item -LiteralPath $it.Kept; continue }     # an earlier setup took our own older one for another mod's
        if (Test-Path -LiteralPath $it.Live) {
            Copy-Item -LiteralPath $it.Kept -Destination $it.Live -Force
            Remove-Item -LiteralPath $it.Kept
            Say "The other mod's $(Split-Path -Leaf $it.Live) is back."
        } else { Say "Another mod's $(Split-Path -Leaf $it.Live) is not in the game any more. The copy of it stays in $($it.Kept)" }
    }
    $record = Get-LoaderRecord $Runner
    if (Test-Path -LiteralPath $record) { Remove-Item -LiteralPath $record }
}

# The loader's own notes stay behind when it is taken out. They go too, unless a loader is still there to use them.
function Clear-LoaderNotes([string]$Mods) {
    $ours = At $Mods 'Custom Characters'
    $loader = Join-Path $ours 'loader'
    if (-not (Test-Path -LiteralPath $loader) -or (Test-Path -LiteralPath (Join-Path $loader 'CustomCharacters.exe'))) { return }
    try {
        foreach ($name in 'game.txt', 'list.txt', 'lock', 'log.txt', 'state.json') {
            $file = Join-Path $loader $name
            if (Test-Path -LiteralPath $file -PathType Leaf) { Remove-Item -LiteralPath $file -Force }
        }
        foreach ($folder in (Join-Path $loader 'base'), $loader, $ours) {
            if ((Test-Path -LiteralPath $folder) -and -not @(Get-ChildItem -LiteralPath $folder -Force).Count) { Remove-Item -LiteralPath $folder }
        }
    } catch { Say "Some small files stay in ${loader}. They do nothing." }
}

# Why the characters can't be made with what is here. Or nothing.
function Get-MissingPart {
    foreach ($file in 'add_characters.py', 'python\python.exe', 'python\python313.dll', 'app\external\vicerpf\target\release\vicerpf.exe',
        'app\external\vicerpf-carve\target\release\vicerpf.exe', 'app\build\Release\CustomCharacters.dll',
        'app\build\modloader\Release\vicerpf_mods.dll', 'app\tools\characters\loader\target\release\CustomCharacters.exe', 'app\tools\characters\make.py') {
        if (-not (Test-Path -LiteralPath (Join-Path $Characters ($file.Replace('\', [IO.Path]::DirectorySeparatorChar))))) { return Split-Path -Leaf $file }
    }
}

# --- VISE ---------------------------------------------------------------------------------------------------

# VISE runs the mod. Some downloads bring its official release along, in setup\vise. It goes in only where VISE is missing
# or too old, or where an older one came with us, with VISE's own installer, which keeps the player's VISE settings, scripts and plugins.
# "Remove" may take out only a VISE that came with us: our-vise.txt has the SHA256 of its files.
function Get-IncludedVise {
    $about = Join-Path $ViseFolder 'about.txt'
    if (-not (Test-Path -LiteralPath $about)) { return }
    $it = @{}
    foreach ($m in [regex]::Matches([IO.File]::ReadAllText($about), '(?m)^(version|file|sha256)=([^\r\n]+)')) { $it[$m.Groups[1].Value] = $m.Groups[2].Value.Trim() }
    $it.Zip = Join-Path $ViseFolder $it.file
    if (Test-Path -LiteralPath $it.Zip) { $it }
}

function Get-OurVise([string]$Runner) { At $Runner 'gto-versions' 'our-vise.txt' }

function Get-ViseMark([string]$Runner) {
    (@('vise_core.dll', '.vise-install-manifest.json' | ForEach-Object {
        $file = Join-Path $Runner $_
        if (Test-Path -LiteralPath $file) { (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash } else { 'none' }
    }) -join "`r`n")
}

# Whether the VISE in that folder is still the one we put in, and not one that the player updated or changed since.
function Test-OurVise([string]$Runner) {
    $record = Get-OurVise $Runner
    (Test-Vise $Runner) -and (Test-Path -LiteralPath $record) -and [IO.File]::ReadAllText($record).Trim() -eq (Get-ViseMark $Runner)
}

function Get-ViseManifest([string]$Runner) {
    try { ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $Runner '.vise-install-manifest.json'))) } catch { }
}

# Starts VISE's own installer. What it says goes to vise-install.txt in the notes. Returns nothing when all went well.
function Start-ViseInstaller($Vise, [string]$Order) {
    if ((Get-FileHash -LiteralPath $Vise.Zip -Algorithm SHA256).Hash -ne $Vise.sha256) { return 'Its file is damaged. Download the zip again.' }
    $temp = Join-Path ([IO.Path]::GetTempPath()) "gto-vise-$([Guid]::NewGuid().ToString('N').Substring(0, 8))"
    [IO.Directory]::CreateDirectory($Notes) | Out-Null
    $log = Join-Path $Notes 'vise-install.txt'
    try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::ExtractToDirectory($Vise.Zip, $temp)
        $cmd = Get-ChildItem -LiteralPath $temp -Recurse -Filter 'Install-VISE.cmd' | Select-Object -First 1
        if (-not $cmd) { return 'Its installer is missing. Your antivirus may have taken it.' }
        # As one text, with quotes around the whole of it, so that spaces and signs like & in a folder's name are fine.
        $run = Start-Process -FilePath $env:ComSpec -ArgumentList "/d /s /c `"`"$($cmd.FullName)`" $Order > `"$log`" 2>&1 < nul`"" -NoNewWindow -Wait -PassThru
        if ($run.ExitCode -eq 0) { return }
        $said = Get-Content -LiteralPath $log -ErrorAction SilentlyContinue | Where-Object { $_ -match '\[ERROR\]' } | Select-Object -First 1
        if ($said) { return "$said".Replace('[ERROR]', '').Trim() }
        "Its installer stopped with number $($run.ExitCode). What it said is in $log"
    } catch { $_.Exception.Message }
    finally { try { if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force } } catch { } }
}

# Puts it in. Returns nothing when all went well.
function Add-Vise($Vise, [string]$Runner) {
    $had = Test-Vise $Runner
    $ours = -not $had -or (Test-OurVise $Runner)
    # Whoever has an older one keeps the menu that they chose, or that they chose to go without.
    $menu = 'vise'
    if ($had) {
        $manifest = Get-ViseManifest $Runner
        if ($manifest -and $manifest.trainer_menu -match '^(vise|kerosene|kerosene-only|none)$') { $menu = $manifest.trainer_menu }
        elseif (-not (Test-Path -LiteralPath (At $Runner 'plugins' 'vise-menu.asi'))) { $menu = 'none' }
    }
    $bad = Start-ViseInstaller $Vise "/install `"$Runner`" -Menu $menu"
    if ($bad) { return $bad }
    foreach ($file in 'vise_core.dll', 'xinput1_4.dll') {
        if (-not (Test-Path -LiteralPath (Join-Path $Runner $file)) -and -not (Test-Path -LiteralPath (Join-Path $Runner "$file.off"))) { return "$file is not there afterwards. Your antivirus may have taken it." }
    }
    # LMB and Tequila have their own mouse and keyboard, and VISE 1.1.0's own part for textures can crash there. Our mod needs
    # neither. A part in .disabled stays off, also when VISE is updated.
    if (-not $had -and (Get-Kind $Runner) -in 'LMB', 'Tequila') {
        foreach ($part in 'vise-textures.asi', 'vise-mnk.asi') {
            $file = At $Runner 'plugins' $part
            if (-not (Test-Path -LiteralPath $file)) { continue }
            [IO.Directory]::CreateDirectory((At $Runner 'plugins' '.disabled')) | Out-Null
            Move-Item -LiteralPath $file -Destination (At $Runner 'plugins' '.disabled' $part) -Force
        }
    }
    $record = Get-OurVise $Runner
    if ($ours) {
        [IO.Directory]::CreateDirectory((Split-Path -Parent $record)) | Out-Null
        [IO.File]::WriteAllText($record, (Get-ViseMark $Runner))
    }
}

# What else in that folder needs VISE: other mods' packages, scripts, plugins and loose files.
function Get-OtherViseMods([string]$Runner) {
    $manifest = Get-ViseManifest $Runner
    $vises = @()
    if ($manifest) { $vises = @($manifest.installed_files | ForEach-Object { "$_".Replace('\', '/') }) }
    foreach ($folder in Get-Inside (Join-Path $Runner 'packages')) { if ((Split-Path -Leaf $folder) -notin $Id, $Multi) { "packages\$(Split-Path -Leaf $folder)" } }
    foreach ($place in @('scripts', '\.luau?$'), @('plugins', '\.(asi|dll)$'), @('mods/stream', '.'), @('mods/textures', '.')) {
        $base = Join-Path $Runner $place[0].Replace('/', [IO.Path]::DirectorySeparatorChar)
        if (-not (Test-Path -LiteralPath $base)) { continue }
        foreach ($file in Get-ChildItem -LiteralPath $base -Recurse -File -ErrorAction SilentlyContinue) {
            $rel = $place[0] + $file.FullName.Substring($base.Length).Replace('\', '/')
            if ($file.Name -match $place[1] -and $file.Name -ne 'README.txt' -and $vises -notcontains $rel.Replace('/.disabled/', '/')) { $rel.Replace('/', '\') }
        }
    }
}

# The VISE Menu's "Live hover previews" show a gun next to you while you go through the list, and make every frame about 12 ms
# longer until the game is started again (seen with VISE 1.1.0). VISE has them on from the start. We switch them off once, note
# that, and never touch them again, so whoever switches them on keeps them. Nothing else in VISE's settings changes.
$NewSettings = "{`n  `"ui`": {`n    `"live_hover_previews`": false`n  }`n}`n"

function Get-PreviewPlaces([string]$Runner) {
    $plugins = Get-ViseSetting $Runner 'plugins_dir'
    if (-not $plugins) { $plugins = 'plugins' }
    @{ Menu = (At $Runner $plugins 'vise-menu.asi'); Settings = (At $Runner $plugins 'vise-menu-settings.json'); Record = (At $Runner 'gto-versions' 'vise-previews.txt') }
}

# Returns whether it switched them off just now.
function Stop-Previews([string]$Runner) {
    $at = Get-PreviewPlaces $Runner
    if ((Test-Path -LiteralPath $at.Record) -or -not (Test-Path -LiteralPath $at.Menu)) { return $false }
    try {
        [IO.Directory]::CreateDirectory((Split-Path -Parent $at.Record)) | Out-Null
        if (-not (Test-Path -LiteralPath $at.Settings)) {
            [IO.File]::WriteAllText($at.Settings, $NewSettings)
            [IO.File]::WriteAllText($at.Record, 'made')
            return $true
        }
        $latin = [Text.Encoding]::GetEncoding(28591)       # every byte stays as it is, whatever the names in there
        $was = $latin.GetString([IO.File]::ReadAllBytes($at.Settings))
        if ($was -match '"live_hover_previews"\s*:\s*false') { [IO.File]::WriteAllText($at.Record, 'was off'); return $false }
        $now = ([regex]'("live_hover_previews"\s*:\s*)true').Replace($was, '${1}false', 1)
        if ($now -eq $was) { $now = ([regex]'("ui"\s*:\s*\{)(?=\s*")').Replace($was, "`$1`n    `"live_hover_previews`": false,", 1) }
        if ($now -eq $was) { return $false }                # not a file we understand
        Copy-Item -LiteralPath $at.Settings -Destination (At $Runner 'gto-versions' 'vise-menu-settings-before.json') -Force
        [IO.File]::WriteAllBytes($at.Settings, $latin.GetBytes($now))
        [IO.File]::WriteAllText($at.Record, 'switched')
        return $true
    } catch { return $false }                               # everything works with them on, too
}

# As it was before us, when the mod is taken out.
function Restore-Previews([string]$Runner) {
    $at = Get-PreviewPlaces $Runner
    if (-not (Test-Path -LiteralPath $at.Record)) { return }
    try {
        $did = [IO.File]::ReadAllText($at.Record).Trim()
        if ($did -ne 'was off' -and (Test-Path -LiteralPath $at.Settings)) {
            $latin = [Text.Encoding]::GetEncoding(28591)
            $was = $latin.GetString([IO.File]::ReadAllBytes($at.Settings))
            if ($did -eq 'made' -and $was -eq $NewSettings) { Remove-Item -LiteralPath $at.Settings }
            else { [IO.File]::WriteAllBytes($at.Settings, $latin.GetBytes(([regex]'("live_hover_previews"\s*:\s*)false').Replace($was, '${1}true', 1))) }
        }
        Remove-Item -LiteralPath $at.Record
    } catch { }
}

# Takes out the VISE that came with us, unless something else needs it. Returns whether something went wrong.
function Remove-Vise([string]$Runner) {
    if (-not (Test-OurVise $Runner)) {
        if (Test-Vise $Runner) { Say 'VISE stays: you had it before, or changed it since.' }
        return $false
    }
    $others = @(Get-OtherViseMods $Runner)
    if ($others.Count) {
        $names = ($others | Select-Object -First 3) -join ', '
        if ($others.Count -gt 3) { $names += ' and more' }
        Say "VISE stays: other mods need it ($names)."
        return $false
    }
    $vise = Get-IncludedVise
    if (-not $vise) { Say 'VISE stays: its remover is not in this download.'; return $false }
    if (-not $Yes) {
        Say
        Say 'VISE came with this mod, and nothing else in that folder seems to need it.'
        if ("$(Read-Host '  Press Enter to take it out too, or type K to keep it')".Trim()) { Say 'VISE stays.'; return $false }
    }
    $log = Join-Path $Runner 'vise.log'      # goes with VISE, and may say why the game didn't start
    if (Test-Path -LiteralPath $log) { Copy-Item -LiteralPath $log -Destination (Join-Path $Notes 'vise-before-remove.log') -Force -ErrorAction SilentlyContinue }
    $bad = Start-ViseInstaller $vise "/uninstall `"$Runner`""
    if ($bad) { Say "VISE did not come out: $bad" 'Yellow'; return $true }
    Remove-Item -LiteralPath (Get-OurVise $Runner)
    Say 'VISE is out too.' 'Green'
    $false
}

# --- Install ------------------------------------------------------------------------------------------------

function Install-All {
    $new = Get-Version (Join-Path $Here $Id)
    if (-not $new) { Stop-Here "The folder $Id is missing here. Right-click the zip, choose Extract All, and start this from the new folder." }
    Say "GRAND THEFT OXYGEN by The GTO Team, $new" 'White'
    Say
    Assert-GameClosed
    $included = Get-IncludedVise
    $runner = Select-Runner -Clear
    while ($true) {
        # Whoever has characters in the game gets the new ones too, also when they left them out once to save time.
        $chose = -not (Get-CharacterCount $runner) -and (Test-Path -LiteralPath $OnlyMod) -and [IO.File]::ReadAllText($OnlyMod).Trim() -eq $runner
        $withCharacters = -not $ModOnly -and -not $chose
        $vise = Test-Vise $runner
        $viseVersion = Get-ViseVersion $runner
        $oldest = Get-OldestVise $runner
        $tooOld = $viseVersion -and $viseVersion -lt $oldest
        # One that came with us is brought up to date too. One that the player put in stays, unless it is too old.
        $behind = $included -and $viseVersion -and $viseVersion -lt [version]$included.version -and (Test-OurVise $runner)
        $addVise = $included -and (-not $vise -or $tooOld -or $behind)
        $small = $vise -and -not $addVise -and -not (Test-ViseScripts $runner)
        # An older one that the player put in: gto.ps1 keeps it in gto-versions and puts ours over it, since co-op needs the same one everywhere.
        $lift = $included -and $vise -and -not $addVise -and (-not $viseVersion -or $viseVersion -lt [version]$included.version -or ($small -and $viseVersion -eq [version]$included.version))
        if ($lift) { $small = $false }
        Say
        Say "Game folder: $runner" 'White'
        Say "It is $(Show-Runner $runner)."
        if ($addVise -and $behind -and -not $tooOld) { Say "VISE runs the mod. The one that came with it, $viseVersion, becomes $($included.version). Your VISE settings and other mods stay." }
        elseif ($addVise -and $vise) { Say "VISE runs the mod. $viseVersion is too old, so it becomes $($included.version). Your VISE settings and other mods stay." }
        elseif ($addVise) { Say "VISE runs the mod. It is not in there yet, so VISE $($included.version) by letilav0 goes in too." }
        elseif ($lift) { Say "VISE runs the mod. Yours becomes $($included.version). Your VISE settings and other mods stay, and the VISE you have is kept in gto-versions." }
        elseif (-not $vise) {
            Say
            Say 'VISE IS MISSING from that folder. The mod does nothing without it.' 'Yellow'
            Say 'You can go on now and install VISE afterwards, in this same folder. Or type N and check that you picked the right one.' 'Yellow'
        } elseif ($tooOld) {
            Say
            Say "VISE is version $viseVersion. The mod needs $oldest or newer, so update VISE too." 'Yellow'
        } elseif ($small) {
            Say
            Say 'The VISE in that folder is a small one that cannot run mods like this one. Vodka Continued puts it in for its "Quit Game" option.' 'Yellow'
            Say 'You can go on now and put the full VISE over it afterwards. The end of this says how.' 'Yellow'
        }
        $now = Get-Version (At $runner 'packages' $Id)
        $older = Test-Newer $now $new
        if ($older) {
            if ($Yes) { Stop-Here "The game has $now, which is newer than the $new in this download. Nothing was changed." }
            Say
            Say "The game has $now. This download is older: it has $new. Type N, unless you want the older one." 'Yellow'
        }
        if ($Yes) { break }
        Say
        if ((($vise -and -not $small) -or $addVise) -and -not $older -and -not $script:Asked) {
            if ($withCharacters) { Say 'The mod, our characters and the skins go in there. The first time takes about ten minutes, longer on a slow PC.' }
            else { Say 'Only the mod goes in there, as you chose last time.' }
            if (-not (Test-Interrupted 8)) { break }
            if (-not $Folder) { $runner = Select-Runner }
            $script:Asked = $true
            continue
        }
        Say 'Enter   the mod, our characters and the skins (the first time takes about ten minutes, longer on a slow PC)' 'White'
        Say 'M       only the mod (seconds)' 'White'
        Say 'N       stop' 'White'
        while ($true) {
            $answer = "$(Read-Host '  Press Enter, or type M or N')".Trim()
            if ($answer -match '^n') { Stop-Here 'Stopped. Nothing was changed.' }
            if ($answer -match '^m' -or -not $answer) { break }
        }
        $withCharacters = -not $answer
        New-Item -ItemType Directory -Force -Path $Notes | Out-Null
        if ($withCharacters) { if (Test-Path -LiteralPath $OnlyMod) { Remove-Item -LiteralPath $OnlyMod } }
        else { [IO.File]::WriteAllText($OnlyMod, $runner) }
        break
    }
    Assert-GameClosed

    $whyVise = $null
    if ($addVise) {
        Say
        Say 'VISE' 'White'
        Say 'Its own installer puts it in. This takes a few seconds.'
        $whyVise = Add-Vise $included $runner
        if ($whyVise) { Say "VISE did not go in: $whyVise" 'Yellow' } else { Say "VISE $($included.version) is in." }
        $vise = Test-Vise $runner
        $viseVersion = Get-ViseVersion $runner
    }

    Say
    Say 'THE MOD' 'White'
    Start-ModPart $runner
    if ($LASTEXITCODE -ne 0) {
        Note "$new into ${runner}: the mod did not go in"
        Stop-Here 'The mod did not go in, so I stopped there. The reason is above.'
    }

    if ($lift) {
        $viseVersion = Get-ViseVersion $runner
        $small = -not (Test-ViseScripts $runner)
    }

    $quiet = $vise -and (Stop-Previews $runner)

    $why = $null
    if ($withCharacters) {
        Say
        Say 'THE CHARACTERS AND SKINS' 'White'
        Say 'These are made on your computer from your own game. If it asks for a folder, that is your copy of the game.'
        Say 'There are up to four parts: characters, skins, worn clothes, and Lucia and Jason. Each has a bar that keeps moving. Leave this window open.'
        $missing = Get-MissingPart
        if ($missing) {
            $why = "$missing is missing from the download. Extract the zip again. If it is gone again, your antivirus took it. Leave the antivirus on, and report it as the read-me says."
        } else {
            try {
                Save-OtherLoader $runner
                Start-CharacterPart $runner 'add', '--no-test'
                if ($LASTEXITCODE -ne 0) { $why = 'The reason is above.' }
                if (Get-Added $runner) { Save-LoaderRecord $runner }
            } catch { $why = "It could not start: $($_.Exception.Message)" }
            foreach ($name in 'skin-colors.txt', 'worn-clothes.txt', 'player-skins.txt') {
                $report = Join-Path $PSScriptRoot $name
                if (Test-Path -LiteralPath $report) { Copy-Item -LiteralPath $report -Destination $Notes -Force -ErrorAction SilentlyContinue }
            }
        }
    }

    $whyWounds = $null
    $hasWounds = Test-Path -LiteralPath $Wounds
    if ($hasWounds -and $withCharacters) {
        Say
        Say 'The open wounds are made from your own game too. This takes seconds.'
        $whyWounds = Start-WoundPart $runner 'update'
    }

    $count = Get-CharacterCount $runner
    $all = @(Get-ChildItem -LiteralPath (Join-Path $Characters 'characters') -Filter '*.glb' -ErrorAction SilentlyContinue).Count
    Say
    Say '----------------------------------------------------------------'
    Say "Mod:         in, $(Get-Version (At $runner 'packages' $Id))" 'Green'
    if ($why -and $count) { Say "Characters:  $count of $all are in the game, and not all went well. $why" 'Yellow' }
    elseif ($why) {
        Say "Characters:  not in. $why" 'Yellow'
        Say '             The mod works without them. Its special zombies then wear costumes from the game.'
    }
    elseif ($withCharacters) { Say "Characters:  in, $count of $all" $(if ($count -lt $all) { 'Yellow' } else { 'Green' }) }
    elseif ($count) {
        Say "Characters:  $count of $all, from before" $(if ($count -lt $all) { 'Yellow' } else { 'Gray' })
        Say '             New characters, skins and clothes were left out, as you asked. Start this again and let it count down to add them.'
    }
    else { Say 'Characters:  left out, as you asked. To add them, start this again and press a key while it counts down.' }
    if ($whyWounds -and (Test-Wounds $runner)) { Say "Wounds:      the ones from before stay, new ones could not be made. $whyWounds" 'Yellow' }
    elseif ($whyWounds) {
        Say "Wounds:      not in. $whyWounds" 'Yellow'
        Say '             Everything else works without them.'
    }
    elseif ($hasWounds -and (Test-Wounds $runner)) { Say 'Wounds:      in. Our settings turn them on and off.' 'Green' }
    elseif ($hasWounds) { Say 'Wounds:      left out, they come with the characters' }
    if (-not $vise) {
        Say 'VISE:        MISSING. Install it in the folder below, or the mod does nothing.' 'Yellow'
        Say "             Get it only from its official page: $ViseLink" 'Yellow'
    } elseif ($viseVersion -and $viseVersion -lt $oldest) {
        Say "VISE:        update it, $viseVersion is too old" 'Yellow'
        Say "             Get it only from its official page: $ViseLink" 'Yellow'
    } elseif ($small) {
        Say 'VISE:        INCOMPLETE. This small one cannot run the mod. Install the full one over it, in the folder below.' 'Yellow'
        Say "             Get it only from its official page: $ViseLink" 'Yellow'
    } elseif ($addVise -and -not $whyVise) { Say "VISE:        in, version $viseVersion, by letilav0" 'Green' }
    elseif ($whyVise) { Say "VISE:        something went wrong with it. $whyVise" 'Yellow' }
    else { Say 'VISE:        there' 'Green' }
    if ($quiet) {
        Say '             Its "Live hover previews" are off now: they slow the game down until you restart it.'
        Say '             You can switch them on again in the VISE Menu. We will not touch them again.'
    }
    if (Test-ViseHidden $runner) {
        Say '             It is set to draw nothing over the game, so our menus and signs stay hidden. To see them, open vise.ini' 'Yellow'
        Say '             in the folder below with Notepad and change "frame_gen_compat = safe" to auto. Frame generation may go off then.' 'Yellow'
    }
    if ($whyVise) { $script:Result = 2 }
    Say "Folder:      $runner"
    Say '----------------------------------------------------------------'
    if ($why -or $whyWounds) { Say 'You can start this again at any time. It only does what is still missing.' }
    if ($vise -and -not $small) { Say 'Start the game as usual. In story mode, press END for our settings.' }
    Note "$new into ${runner}: mod in; characters asked $withCharacters, in $count of $all$(if ($why) { ", problem: $why" }); wounds $(Test-Wounds $runner)$(if ($whyWounds) { ", problem: $whyWounds" }); VISE $(if (-not $vise) { 'missing' } elseif ($small) { 'without scripts' } elseif ($viseVersion) { $viseVersion } else { 'there' })$(if ($whyVise) { ", problem: $whyVise" } elseif ($addVise) { ', put in now' })"
    if ($why -or $whyWounds) { $script:Result = 2 }
}

# --- Remove -------------------------------------------------------------------------------------------------

# The mod goes to gto-versions, where "Switch version" finds it.
function Remove-Mod([string]$Runner) {
    $live = At $Runner 'packages' $Id
    $store = Join-Path $Runner 'gto-versions'
    $name = Get-Version $live
    if (-not $name) { $name = 'an unknown version' }
    if (Test-Path -LiteralPath (Join-Path $store $name)) { $name = "$name, $(Get-Date -Format 'yyyy-MM-dd-HHmmss')" }
    New-Item -ItemType Directory -Force -Path $store | Out-Null
    try { Move-Item -LiteralPath $live -Destination (Join-Path $store $name) } catch {
        Stop-Here "Windows would not let go of $live. Close the game and any window that shows that folder, and start this again. The mod is still in."
    }
    [IO.File]::WriteAllText((Join-Path $store 'last.txt'), $name)
}

# The changed wound programs, which gto-bodies.asi makes on the player's PC for Tequila's Native. Only our own folder goes.
function Get-MadePrograms([string]$Runner) {
    foreach ($mods in (At $Runner 'mods'), (At $Runner 'native' 'mods')) {
        $made = At $mods 'compat' 'gto-bodies'
        if (Test-Path -LiteralPath $made) { $made }
    }
}

function Remove-All {
    Say 'GRAND THEFT OXYGEN by The GTO Team: take it out' 'White'
    Say
    Assert-GameClosed
    $runner = Select-Runner
    $hasMod = Test-Path -LiteralPath (At $runner 'packages' $Id)
    $count = Get-CharacterCount $runner
    Say
    Say "Game folder: $runner" 'White'
    $hadWounds = Test-Wounds $runner
    if (-not $hasMod -and -not $count -and -not $hadWounds -and -not @(Get-MadePrograms $runner).Count -and -not (Test-OurVise $runner)) { Stop-Here 'Nothing of ours is in that folder.' }

    $pick = '1'
    if (-not $Yes) {
        Say
        Say '1  Everything: the mod, the characters and the skins' 'White'
        if ($count) {
            Say '2  Only the characters and the skins. The mod stays.' 'White'
            Say '3  Only the skins. The mod and the characters stay.' 'White'
        }
        Say 'N  Stop' 'White'
        while ($true) {
            $pick = "$(Read-Host '  Type a number and press Enter')".Trim()
            if (-not $pick -or $pick -match '^n') { Stop-Here 'Stopped. Nothing was changed.' }
            if ($pick -eq '1' -or ($count -and $pick -match '^[23]$')) { break }
        }
    }
    [IO.Directory]::CreateDirectory($Notes) | Out-Null
    [IO.File]::WriteAllText($Remembered, $runner)     # so that "Switch version" looks here

    # Not by the count: also when the player deleted the .character files by hand, the loader files still have to go.
    $bad = $false
    $before = Get-Added $runner
    if ($before) {
        Say
        try {
            if ($pick -eq '3') { Start-CharacterPart $runner 'add', '--no-skin' } else { Start-CharacterPart $runner 'remove' }
            $bad = $LASTEXITCODE -ne 0
            if (-not $bad -and $pick -ne '3') { Restore-OtherLoader $runner; Clear-LoaderNotes $before.Mods }
        } catch { $bad = $true; Say $_.Exception.Message 'Yellow' }
    }
    $badWounds = $null
    if ($pick -eq '1' -and $hadWounds) {       # before VISE, which stays when something else still needs it
        $badWounds = Start-WoundPart $runner 'remove'
        if (-not $badWounds) { Say 'The open wounds are out of the game.' }
    }
    if ($pick -eq '1' -and $hasMod) { Remove-Mod $runner }
    $coop = At $runner 'packages' $Multi
    if ($pick -eq '1' -and (Test-Path -LiteralPath $coop)) {     # every download brings it again
        try { Remove-Item -LiteralPath $coop -Recurse -Force } catch { Say "Windows would not let go of $coop. Delete that folder by hand." 'Yellow'; $bad = $true }
    }
    if ($pick -eq '1') {
        foreach ($made in @(Get-MadePrograms $runner)) {
            try {
                Remove-Item -LiteralPath $made -Recurse -Force
                $compat = Split-Path -Parent $made
                if (-not @(Get-ChildItem -LiteralPath $compat -Force).Count) { Remove-Item -LiteralPath $compat }
            } catch { Say "Windows would not let go of $made. Delete that folder by hand." 'Yellow'; $script:Result = 2 }
        }
    }
    $badVise = $false
    if ($pick -eq '1') { Restore-Previews $runner; $badVise = Remove-Vise $runner }

    Say
    if ($bad) { Say 'The characters or skins did not come out as they should. The reason is above.' 'Yellow'; $script:Result = 2 }
    if ($badWounds) { Say "The open wounds did not come out. $badWounds" 'Yellow'; $script:Result = 2 }
    if ($pick -eq '1') {
        if ($hasMod) { Say 'The mod is out of the game.' 'Green' }
        Say 'Your settings and scores are kept. "Install or update" brings everything back, and "Switch version" only the mod.'
        Say 'To clear those too, delete these by hand:'
        Say "  $(Join-Path $runner 'gto-versions')"
        Say "  $(At $runner 'scripts' '.data' "$Id.json")"
        Say "  $(At $runner 'scripts' '.data' "$Multi.json")   (co-op, with your saved friends)"
        Say "  $Notes   (finished characters, kept to save time)"
    } elseif (-not $bad) { Say 'Done. The mod is still in.' 'Green' }
    if ($badVise) { $script:Result = 2 }
    Note "took out ($pick) from $runner$(if ($bad -or $badWounds) { ', with a problem' })"
}

# ------------------------------------------------------------------------------------------------------------

$Result = 0
Write-Host
try {
    switch ($What) {
        'install' { Install-All }
        'remove' { Remove-All }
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
    Note "stopped at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)"
    exit 1
}
exit $Result
