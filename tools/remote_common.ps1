# (dev) Shared by remote_build.ps1 and remote_test.ps1: working from another PC (no SDK there).
# The results are pushed to the "results" branch, without touching the working tree nor the current branch:
# the commit is built with a temporary index (git plumbing).

$RepoRoot = Split-Path $PSScriptRoot -Parent
$ResultsBranch = "results"
$LastBuildFile = Join-Path $RepoRoot ".git\ur_last_build"   # commit of the last build, local only

function Invoke-Git {
    & git -C $RepoRoot @args
    if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed ($LASTEXITCODE)" }
}

# Brings the branch up to date (the one given, else the current one).
function Update-Branch([string]$Branch) {
    Invoke-Git fetch --quiet origin | Out-Null
    if ($Branch -ne "") { Invoke-Git switch --quiet $Branch | Out-Null }
    Invoke-Git pull --quiet --ff-only | Out-Null
    return (& git -C $RepoRoot rev-parse --short HEAD)
}

function Get-CurrentBranch { return (& git -C $RepoRoot rev-parse --abbrev-ref HEAD) }

# Runs a command line through cmd, all its output (stdout and stderr) in the file. Returns the exit code.
function Invoke-Logged([string]$CommandLine, [string]$LogFile) {
    & cmd /c "$CommandLine > `"$LogFile`" 2>&1"
    return $LASTEXITCODE
}

# Pushes the files of $SourceDir to the results branch, in the folder $TargetFolder (replaced as a whole).
function Publish-Results([string]$SourceDir, [string]$TargetFolder, [string]$Message) {
    $index = Join-Path $env:TEMP ("ur_results_index_" + [guid]::NewGuid())
    $env:GIT_INDEX_FILE = $index
    try {
        for ($try = 1; $try -le 3; $try++) {
            # (no 2>$null on git: in Windows PowerShell, a redirected stderr becomes an error, which stops the script)
            $parent = $null
            if (& git -C $RepoRoot ls-remote --heads origin $ResultsBranch) {
                Invoke-Git fetch --quiet origin "+refs/heads/${ResultsBranch}:refs/remotes/origin/$ResultsBranch" | Out-Null
                $parent = & git -C $RepoRoot rev-parse --verify --quiet "refs/remotes/origin/$ResultsBranch"
            }
            if ($parent) { Invoke-Git read-tree $parent } else { Invoke-Git read-tree --empty }
            & git -C $RepoRoot rm --cached -r -q --ignore-unmatch "$TargetFolder" | Out-Null
            foreach ($file in Get-ChildItem $SourceDir -File) {
                $blob = & git -C $RepoRoot hash-object -w --no-filters $file.FullName
                Invoke-Git update-index --add --cacheinfo "100644,$blob,$TargetFolder/$($file.Name)"
            }
            $tree = & git -C $RepoRoot write-tree
            if ($parent) { $commit = & git -C $RepoRoot commit-tree $tree -p $parent -m $Message }
            else { $commit = & git -C $RepoRoot commit-tree $tree -m $Message }
            & git -C $RepoRoot push --quiet origin "${commit}:refs/heads/$ResultsBranch"
            if ($LASTEXITCODE -eq 0) {
                Write-Host "Results pushed to the '$ResultsBranch' branch ($TargetFolder)."
                return
            }
            Write-Host "Push refused (someone pushed meanwhile?), retrying..."
        }
        throw "Could not push the results."
    }
    finally {
        Remove-Item Env:\GIT_INDEX_FILE
        Remove-Item $index -Force -ErrorAction SilentlyContinue
    }
}

# Builds the current commit, log in $OutDir\build.log. Returns the exit code of build.cmd.
function Invoke-Build([string]$OutDir, [string]$Config) {
    $log = Join-Path $OutDir "build.log"
    $commit = & git -C $RepoRoot rev-parse --short HEAD
    Write-Host "Building $(Get-CurrentBranch) @ $commit ($Config), about 30 s to 2 min..."
    $start = Get-Date
    $code = Invoke-Logged "`"$RepoRoot\build.cmd`" $Config" $log
    @(
        "branch=$(Get-CurrentBranch)",
        "commit=$commit",
        "config=$Config",
        "start=$($start.ToString('yyyy-MM-dd HH:mm:ss'))",
        "seconds=$([int]((Get-Date) - $start).TotalSeconds)",
        "exitcode=$code"
    ) | Set-Content -Encoding ASCII (Join-Path $OutDir "build_info.txt")
    if ($code -eq 0) { Set-Content -Encoding ASCII $LastBuildFile $commit }
    Get-Content $log -Tail 15 | ForEach-Object { Write-Host $_ } # (Write-Host: the function returns only the code)
    Write-Host "Build exit code: $code"
    return $code
}

function New-OutDir([string]$Name) {
    $dir = Join-Path $env:TEMP ("ur_" + $Name + "_" + (Get-Date -Format "yyyyMMdd_HHmmss"))
    New-Item -ItemType Directory -Force $dir | Out-Null
    return $dir
}
