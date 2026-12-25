param([string]$Work, [switch]$Prepare, [switch]$Replace, [switch]$Rollback)
$ErrorActionPreference = 'Stop'
$config = Get-Content -LiteralPath (Join-Path $Work 'config.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$target = $config.target
$new = Join-Path $Work 'new'
$backup = Join-Path $Work 'previous'
if ($Prepare) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory((Join-Path $Work 'package.zip'), $new)
    if (!(Test-Path -LiteralPath (Join-Path $new 'ToonViewer.exe') -PathType Leaf) -or
        !(Test-Path -LiteralPath (Join-Path $new 'data\app.so') -PathType Leaf)) { throw 'Invalid package' }
    exit 0
}
$journal = Join-Path $Work 'journal.json'
function Write-Stage([string]$Stage) {
    ('{0:o} {1}' -f [DateTime]::UtcNow, $Stage) | Add-Content -LiteralPath (Join-Path $Work 'progress.log')
}
function Move-Retry([string]$From, [string]$To) {
    for ($n = 0; ; $n++) {
        try {
            $item = Get-Item -LiteralPath $From -Force
            if ($item.IsReadOnly) {
                [IO.File]::SetAttributes($From, ($item.Attributes -band (-bnot [IO.FileAttributes]::ReadOnly)))
            }
            Move-Item -LiteralPath $From -Destination $To -Force
            return
        }
        catch { if ($n -ge 49) { throw }; Start-Sleep -Milliseconds 100 }
    }
}
function Start-App([string]$UpdateWork) {
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = Join-Path $target 'ToonViewer.exe'
    $start.WorkingDirectory = $target
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.EnvironmentVariables.Remove('MANGAYOMI_UPDATE_WORK') | Out-Null
    if ($UpdateWork) { $start.EnvironmentVariables['MANGAYOMI_UPDATE_WORK'] = $UpdateWork }
    return [Diagnostics.Process]::Start($start)
}
if ($Replace -or $Rollback) {
    $saved = [Collections.Generic.List[string]]::new()
    $installed = [Collections.Generic.List[string]]::new()
    if (Test-Path -LiteralPath $journal) {
        $state = Get-Content -LiteralPath $journal -Raw | ConvertFrom-Json
        foreach ($name in $state.saved) { $saved.Add($name) }
        foreach ($name in $state.installed) { $installed.Add($name) }
    }
    function Save-Journal {
        @{saved=@($saved.ToArray());installed=@($installed.ToArray())} | ConvertTo-Json | Set-Content -LiteralPath $journal
    }
    function Restore-Files {
        foreach ($name in $installed.ToArray()) {
            $staged = Join-Path $new $name
            [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($staged)) | Out-Null
            Move-Retry (Join-Path $target $name) $staged
            $installed.Remove($name) | Out-Null
            Save-Journal
        }
        foreach ($name in $saved.ToArray()) {
            Move-Retry (Join-Path $backup $name) (Join-Path $target $name)
            $saved.Remove($name) | Out-Null
            Save-Journal
        }
    }
    try {
        Restore-Files
        if ($Rollback) { exit 0 }
        [IO.Directory]::CreateDirectory($backup) | Out-Null
        foreach ($item in Get-ChildItem -LiteralPath $new -File -Recurse -Force) {
            $name = $item.FullName.Substring($new.Length + 1)
            $destination = Join-Path $target $name
            $previous = Join-Path $backup $name
            [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination)) | Out-Null
            [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($previous)) | Out-Null
            if (Test-Path -LiteralPath $destination) {
                Move-Retry $destination $previous
                $saved.Add($name)
                Save-Journal
            }
            Move-Retry $item.FullName $destination
            $installed.Add($name)
            Save-Journal
        }
        exit 0
    } catch {
        $_ | Format-List * -Force | Out-String | Set-Content -LiteralPath (Join-Path $Work 'install-error.txt')
        $denied = $_.CategoryInfo.Category -eq 'PermissionDenied'
        for ($cause = $_.Exception; $null -ne $cause; $cause = $cause.InnerException) {
            if ($cause -is [UnauthorizedAccessException] -or ($cause.HResult -band 65535) -eq 5) { $denied = $true }
        }
        if (!$Rollback) {
            if ($denied) { [IO.File]::WriteAllText((Join-Path $Work 'needs-admin'), '') }
            try { Restore-Files }
            catch { $_ | Out-String | Add-Content -LiteralPath (Join-Path $Work 'install-error.txt') }
        }
        exit 1
    }
}
$elevate = $false
function Replace-Files([string]$Action) {
    $parameters = @{
        FilePath = (Join-Path $PSHOME 'powershell.exe')
        ArgumentList = @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $PSCommandPath + '"'), '-Work', ('"' + $Work + '"'), $Action)
        PassThru = $true
        Wait = $true
        WindowStyle = 'Hidden'
    }
    if ($elevate) { $parameters.Verb = 'RunAs' }
    $worker = Start-Process @parameters
    if ($worker.ExitCode -ne 0) { throw 'File replacement failed; see install-error.txt' }
}
$child = $null
$replaced = $false
try {
    Write-Stage 'waiting-parent'
    $parent = Get-Process -Id $config.pid -ErrorAction SilentlyContinue
    New-Item -ItemType File -Path (Join-Path $Work 'helper-ready') | Out-Null
    if ($parent -and !$parent.WaitForExit(120000)) { throw 'App did not exit' }
    $probe = Join-Path $target ('.glitch-write-' + [Guid]::NewGuid().ToString('N'))
    try {
        [IO.File]::WriteAllText($probe, '')
        [IO.File]::Delete($probe)
    } catch [UnauthorizedAccessException] { $elevate = $true }
    Write-Stage 'replace'
    try { Replace-Files '-Replace' }
    catch {
        if ($elevate -or !(Test-Path -LiteralPath (Join-Path $Work 'needs-admin'))) { throw }
        $elevate = $true
        Write-Stage 'replace-elevated'
        Replace-Files '-Replace'
    }
    $replaced = $true
    Write-Stage 'restart'
    $child = Start-App $Work
    Write-Stage ('waiting-ready pid=' + $child.Id)
    $deadline = [DateTime]::UtcNow.AddSeconds(120)
    while (!(Test-Path -LiteralPath (Join-Path $Work 'app-ready'))) {
        if ($child.HasExited) { throw ('New app exited before ready; exit code=' + $child.ExitCode) }
        if ([DateTime]::UtcNow -gt $deadline) { throw 'New app readiness timed out' }
        Start-Sleep -Milliseconds 200
    }
} catch {
    $_ | Out-String | Add-Content -LiteralPath (Join-Path $Work 'install-error.txt')
    if ($child -and !$child.HasExited) { $child.Kill(); $child.WaitForExit() }
    try {
        if ($replaced) { Write-Stage 'rollback'; Replace-Files '-Rollback' }
        Write-Stage 'restart-previous'
        Start-App '' | Out-Null
    } catch {
        $_ | Out-String | Add-Content -LiteralPath (Join-Path $Work 'install-error.txt')
    }
    Write-Stage 'failed'
    exit 1
}
Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue
