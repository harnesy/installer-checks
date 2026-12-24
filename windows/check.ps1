# Installs harnsy with its Windows setup file on a clean Windows, step by step,
# with no window (/S). The public log says PASS or FAIL for each step, all the
# rest goes to the report (*> in check.yml).
#   chain:    a fresh install, the next version over it, the same again, a
#             version whose harnsy does not start (it goes back), remove,
#             install again on the kept data
#   released: the public release installed by harnsy.dev's install.ps1; a setup
#             file of a test build, signed by another key, is refused over it
#   update:   an earlier public release updates itself to the latest one
#             (harnsy update), and stays the build of this processor
#   repair:   a first install whose harnsy does not start is no success; a
#             harnsy that is stopped or lost its service is repaired
# Files of somebody else in harnsy's folder stay all the way.
param([Parameter(Mandatory)][string]$Dir, [ValidateSet('chain', 'released', 'repair', 'update')][string]$Case = 'chain')
$ErrorActionPreference = 'Stop'
$Dir = (Resolve-Path $Dir).Path
$root = Join-Path $env:LOCALAPPDATA 'harnsy'
$exe = Join-Path $root 'bin\harnsy.exe'
$log = Join-Path $root 'installer.log'
$lnk = Join-Path ([Environment]::GetFolderPath('Programs')) 'harnsy.lnk'
$apps = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\harnsy'
$data = Join-Path $env:USERPROFILE '.harnsy'
$here = 'http://127.0.0.1:7788'

$title = ''
function Passed { if ($title) { [Console]::Out.WriteLine("PASS  $title") } }
function Step($t) { Passed; $script:title = $t; Write-Host "`n== $t" }
function Say { process { Write-Host $_ } } # Out-Host would go past the report
function Need($ok, $why) { if (-not $ok) { throw $why } }
function Version { try { (Invoke-RestMethod "$here/api/cluster" -TimeoutSec 3).version } catch { '' } }
function WaitVersion($want) {
    for ($i = 0; $i -lt 45; $i++) { if ((Version) -eq $want) { return }; Start-Sleep 2 }
    throw "harnsy does not answer with $want (got '$(Version)')"
}
function Setup($n) {
    $f = Join-Path $Dir "setup-$n.exe"
    $said = Join-Path $env:TEMP 'harnsy-setup-said.txt'
    $p = Start-Process $f -ArgumentList '/S' -PassThru -RedirectStandardOutput $said
    $null = $p.Handle # or the exit code is lost
    # An update gives a harnsy that does not answer at all 5 minutes, then goes back.
    if (-not $p.WaitForExit(720000)) { $p.Kill(); throw "$f did not end in 12 minutes" }
    Write-Host "-- $(Split-Path $f -Leaf): exit $($p.ExitCode); its log:"
    Get-Content $log -Encoding utf8 -ErrorAction SilentlyContinue | Say
    $script:told = "$(Get-Content $said -Raw -Encoding utf8)".Trim()
    Write-Host "-- told: $told"
    # whoever runs /S gets the reason, not only the code.
    if ($p.ExitCode -ne 0) { Need ($told -match 'harnsy v99' -and $told.Contains($log)) 'the failure was not told on the standard output' }
    else { Need ($told -eq '') 'a success said something' }
    $p.ExitCode
}
function Processor {
    $b = [IO.File]::ReadAllBytes($exe); $m = [BitConverter]::ToUInt16($b, [BitConverter]::ToInt32($b, 60) + 4)
    @{ 0x8664 = 'amd64'; 0xAA64 = 'arm64' }[[int]$m]
}
function Installed($v) {
    WaitVersion $v
    Need ((& $exe version | Select-Object -First 1) -match [regex]::Escape($v)) "the installed harnsy.exe is not $v"
    Write-Host "the installed harnsy.exe is $(Processor)"
    Need ((Invoke-WebRequest "$here/" -UseBasicParsing).StatusCode -eq 200) 'the dashboard does not answer 200'
    Need ((Get-ItemProperty $apps).DisplayVersion -eq $v) "Apps & features says $((Get-ItemProperty $apps).DisplayVersion), not $v"
    $s = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
    Need ($s.TargetPath -eq $exe -and $s.Arguments -eq 'open') "the shortcut runs $($s.TargetPath) $($s.Arguments)"
    Clean
}
# The installer leaves nothing of its own behind and touches nothing else.
$foreign = @()
function Foreign {
    $script:foreign = 'setup\mine.txt', 'setup\old\harnsy.exe', 'bin\harnsy.exe.bak', 'bin\harnsy.exe.prev', 'bin\harnsy.exe.old-mine', 'nsMine.tmp\notes.txt' | ForEach-Object { Join-Path $root $_ }
    foreach ($f in $foreign) { New-Item -ItemType Directory -Force (Split-Path $f) | Out-Null; Set-Content $f 'mine' }
}
function Clean {
    foreach ($f in $foreign) { Need ((Get-Content $f -ErrorAction SilentlyContinue) -eq 'mine') "a file that is not harnsy's is gone: $f" }
    $left = Get-ChildItem $root -Directory -Filter 'ns*.tmp' -ErrorAction SilentlyContinue | Where-Object Name -ne 'nsMine.tmp'
    Need (-not $left) "the unpacked release was left behind: $($left.Name -join ', ')"
}
# The data is the same: the person's file, and the database made at the first install.
function Kept {
    Need (Test-Path (Join-Path $data 'a-file-of-mine')) 'the data folder lost its file'
    Need ((Get-Item (Join-Path $data 'harnsy.db')).CreationTimeUtc -eq $script:made) 'the database is not the one of the first install'
}
function StopHarnsy {
    schtasks /End /TN harnsy | Out-Null
    Get-NetTCPConnection -LocalPort 7788 -State Listen -ErrorAction SilentlyContinue | ForEach-Object { Stop-Process -Id $_.OwningProcess -Force -ErrorAction SilentlyContinue }
    Start-Sleep 3
    Need ((Version) -eq '') 'the check could not stop harnsy'
}
function Uninstall {
    Start-Process (Get-ItemProperty $apps).UninstallString.Trim('"') -ArgumentList '/S' -Wait
    for ($i = 0; (Test-Path $apps) -and $i -lt 60; $i++) { Start-Sleep 2 } # the uninstaller works from its own copy
    Start-Sleep 3
    Need (-not (Test-Path $apps)) 'the Apps & features entry is still there'
    Need (-not (Test-Path $lnk)) 'the shortcut is still there'
    Clean
    $left = Get-ChildItem (Join-Path $root 'bin') -Force -ErrorAction SilentlyContinue | Where-Object { $foreign -notcontains $_.FullName }
    Need (-not $left) "the program is still there: $($left.Name -join ', ')"
    if (-not $foreign) { Need (-not (Test-Path (Join-Path $root 'bin'))) 'the empty bin folder is still there' }
    Need (-not (Test-Path $log)) 'the installer log is still there'
    Need ((Version) -eq '') 'harnsy still answers'
    Need (-not (Get-ScheduledTask harnsy -ErrorAction SilentlyContinue)) 'the logon task is still there'
}
function Mark {
    Set-Content (Join-Path $data 'a-file-of-mine') 'kept'
    $script:made = (Get-Item (Join-Path $data 'harnsy.db')).CreationTimeUtc
}

try {
    $os = Get-CimInstance Win32_OperatingSystem
    Write-Host "$($os.Caption), $($os.OSArchitecture)"
    Need (-not (Test-Path $root) -and -not (Test-Path $data)) 'harnsy was here already'
    if ($Case -eq 'released') {
        Step 'the public release, by install.ps1'
        $env:HARNSY_INSTALL_ARGS = '--first-run'
        Invoke-RestMethod -UserAgent harnsy-check https://harnsy.dev/install.ps1 -OutFile "$env:TEMP\install.ps1"
        & "$env:TEMP\install.ps1" *>&1 | Say
        $old = Version
        for ($i = 0; -not $old -and $i -lt 30; $i++) { Start-Sleep 2; $old = Version }
        Need $old 'the public release does not answer'
        Write-Host "running: $old"
        Mark
        Foreign
        Step 'a setup file of a test build is refused, the public release stays'
        $was = (Get-FileHash $exe).Hash
        Need ((Setup 1) -ne 0) 'a test build was taken over a public release'
        Need ((Get-Content $log -Raw -Encoding utf8) -match 'signature does not verify') 'refused, but not for its signature'
        Need ((Get-FileHash $exe).Hash -eq $was) 'harnsy.exe was changed'
        WaitVersion $old
        Clean; Kept
        Passed
        exit 0
    }
    if ($Case -eq 'update') {
        Step 'an earlier public release, by install.ps1'
        $env:HARNSY_VERSION = 'v0.11.0'
        $env:HARNSY_INSTALL_ARGS = '--first-run --allow-older'
        Invoke-RestMethod -UserAgent harnsy-check https://harnsy.dev/install.ps1 -OutFile "$env:TEMP\install.ps1"
        & "$env:TEMP\install.ps1" *>&1 | Say
        Remove-Item Env:HARNSY_VERSION, Env:HARNSY_INSTALL_ARGS, Env:HARNSY_ALLOW_OLDER -ErrorAction SilentlyContinue
        WaitVersion 'v0.11.0'
        $was = Processor
        Step 'it updates itself to the latest one'
        & $exe update --yes | Say
        Need ($LASTEXITCODE -eq 0) "harnsy update ended with $LASTEXITCODE"
        $latest = (Invoke-RestMethod https://api.github.com/repos/harnesy/app/releases/latest).tag_name
        WaitVersion $latest
        Step 'and stays the build of this processor'
        $want = if ($os.OSArchitecture -match 'ARM') { 'arm64' } else { 'amd64' }
        Write-Host "before $was, after $(Processor), this Windows wants $want"
        Need ($was -eq $want -and (Processor) -eq $want) 'the build is of another processor'
        Passed
        exit 0
    }
    if ($Case -eq 'repair') {
        Step 'a first install whose harnsy does not start is no success'
        Need ((Setup 3) -ne 0) 'it said done'
        Need (Test-Path $apps) 'nothing in Apps & features to remove it by'
        Step 'and it can be removed'
        Uninstall
        Step 'the next one installs'
        Need ((Setup 1) -eq 0) 'the installer failed'
        Installed 'v99.0.1-check'; Mark
        Step 'the same version repairs a stopped harnsy'
        StopHarnsy
        Need ((Setup 1) -eq 0) 'the repair failed'
        Installed 'v99.0.1-check'; Kept
        Step 'the same version repairs a harnsy with no service'
        StopHarnsy
        Unregister-ScheduledTask harnsy -Confirm:$false
        Need ((Setup 1) -eq 0) 'the repair failed'
        Installed 'v99.0.1-check'; Kept
        Need (Get-ScheduledTask harnsy -ErrorAction SilentlyContinue) 'no logon task after the repair'
        Step 'the next version over a harnsy with no service'
        StopHarnsy
        Unregister-ScheduledTask harnsy -Confirm:$false
        Need ((Setup 2) -eq 0) 'the installer failed'
        Installed 'v99.0.2-check'; Kept
        Need (Get-ScheduledTask harnsy -ErrorAction SilentlyContinue) 'no logon task after the install'
        Passed
        exit 0
    }
    Foreign
    Step 'a fresh install, beside files that are not harnsy''s'
    Need ((Setup 1) -eq 0) 'the installer failed'
    Installed 'v99.0.1-check'
    schtasks /Query /TN harnsy | Say
    Need ($LASTEXITCODE -eq 0) 'no logon task'
    Mark
    Step 'the next version over it, data kept'
    Need ((Setup 2) -eq 0) 'the update failed'
    Need ((Get-Content $log -Raw -Encoding utf8) -match 'Signature OK') 'the signature was not checked first'
    Installed 'v99.0.2-check'; Kept
    Need (Test-Path (Join-Path $data 'update\prev\harnsy.exe')) 'the old build is not kept for a rollback'
    Step 'the same version again'
    $was = (Get-FileHash $exe).Hash
    $serve = (Get-NetTCPConnection -LocalPort 7788 -State Listen).OwningProcess
    Need ((Setup 2) -eq 0) 'the same version failed'
    Installed 'v99.0.2-check'; Kept
    Need ((Get-FileHash $exe).Hash -eq $was -and (Get-NetTCPConnection -LocalPort 7788 -State Listen).OwningProcess -eq $serve) 'the same version changed the file or restarted harnsy'
    Step 'harnsy goes back a version, and forward again'
    Remove-ItemProperty $apps DisplayVersion
    & $exe update --rollback --yes | Say
    Need ($LASTEXITCODE -eq 0) 'the rollback failed'
    Installed 'v99.0.1-check'; Kept
    Need ((Setup 2) -eq 0) 'the update failed'
    Installed 'v99.0.2-check'; Kept
    Step 'a version whose harnsy does not start: it goes back'
    Need ((Setup 3) -ne 0) 'it was taken as installed'
    Installed 'v99.0.2-check'; Kept
    Step 'remove, the data stays'
    Uninstall
    Need (Test-Path (Join-Path $data 'a-file-of-mine')) 'the data was removed'
    Step 'install again on the kept data'
    Need ((Setup 2) -eq 0) 'the installer failed'
    Installed 'v99.0.2-check'; Kept
    Passed
    exit 0
} catch {
    [Console]::Out.WriteLine("FAIL  $title"); Write-Host "`nFAIL: $_"
    Write-Host "== $root"; Get-ChildItem $root -Recurse -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName | Say
    Write-Host '== installer.log'; Get-Content $log -Encoding utf8 -ErrorAction SilentlyContinue | Say
    Write-Host '== harnsy log'; Get-ChildItem $data -Recurse -Filter '*serve*.log' -ErrorAction SilentlyContinue | ForEach-Object { Get-Content $_.FullName -Tail 40 } | Say
    exit 1
}
