<#
.SYNOPSIS
    Identifies and removes stale files older than a specified number of days.

.DESCRIPTION
    Entry-level automation boilerplate demonstrating PowerShell best practices:
    - Comment-based help for Get-Help compatibility
    - Advanced function / script parameters with input validation
    - Safe execution using -WhatIf and -Confirm (SupportsShouldProcess)
    - Structured error handling (try/catch/finally) and logging
    - Object-oriented pipeline output and optional CSV reporting

.PARAMETER TargetPath
    The directory to scan for stale files. Must be an existing folder.

.PARAMETER DaysOld
    Minimum age of files (in days) to target for removal. Defaults to 30.

.PARAMETER Filter
    File name pattern to match (e.g., '*.log', '*.tmp', '*'). Defaults to '*.log'.

.PARAMETER ReportPath
    Optional file path to export a CSV report of processed files.

.PARAMETER LogPath
    Optional file path to write execution logs.

.EXAMPLE
    .\powershell_script.ps1 -TargetPath "C:\Temp\Logs" -DaysOld 30 -WhatIf -Verbose
    Previews which .log files older than 30 days would be removed without deleting anything.

.EXAMPLE
    .\powershell_script.ps1 -TargetPath "C:\Temp\Logs" -DaysOld 14 -Filter "*.tmp" -ReportPath "C:\Temp\cleanup_report.csv"
    Removes .tmp files older than 14 days and exports a CSV summary report.
#>

[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param (
    [Parameter(Mandatory = $true, HelpMessage = 'Path to the directory to clean up.')]
    [ValidateScript({
        if (-not (Test-Path -LiteralPath $_ -PathType Container)) {
            throw "Directory '$_' does not exist."
        }
        $true
    })]
    [string]$TargetPath,

    [Parameter()]
    [ValidateRange(1, 3650)]
    [int]$DaysOld = 30,

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$Filter = '*.log',

    [Parameter()]
    [string]$ReportPath,

    [Parameter()]
    [string]$LogPath
)

# Stop on terminating/non-terminating errors inside try/catch blocks
$ErrorActionPreference = 'Stop'

#region Helper Functions

function Write-Log {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Message,

        [Parameter()]
        [ValidateSet('INFO', 'WARNING', 'ERROR')]
        [string]$Level = 'INFO'
    )

    $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $entry = "[$timestamp] [$Level] $Message"

    switch ($Level) {
        'INFO'    { Write-Verbose $entry }
        'WARNING' { Write-Warning $entry }
        'ERROR'   { Write-Error $entry -ErrorAction Continue }
    }

    if ($LogPath) {
        try {
            Add-Content -LiteralPath $LogPath -Value $entry -Encoding UTF8 -WhatIf:$false -Confirm:$false
        }
        catch {
            Write-Warning "Failed to write to log file '$LogPath': $($_.Exception.Message)"
        }
    }
}

#endregion Helper Functions

#region Main Execution

$cutoffDate = (Get-Date).AddDays(-$DaysOld)
$results = New-Object System.Collections.Generic.List[PSObject]
$bytesReclaimed = [int64]0

try {
    Write-Log -Message "Starting cleanup in '$TargetPath' (Filter: '$Filter', Older than: $DaysOld days / $($cutoffDate.ToString('yyyy-MM-dd')))."

    # 1. Discover matching stale files
    $staleFiles = @(
        Get-ChildItem -LiteralPath $TargetPath -Filter $Filter -File -Recurse -ErrorAction Stop |
            Where-Object { $_.LastWriteTime -lt $cutoffDate }
    )

    if ($staleFiles.Count -eq 0) {
        Write-Log -Message 'No matching stale files found.'
        return
    }

    Write-Log -Message "Found $($staleFiles.Count) file(s) matching cleanup criteria."

    # 2. Process each file safely
    foreach ($file in $staleFiles) {
        $status = 'Skipped'
        $errorMessage = $null

        if ($PSCmdlet.ShouldProcess($file.FullName, 'Remove stale file')) {
            try {
                Remove-Item -LiteralPath $file.FullName -Force -Confirm:$false -ErrorAction Stop
                $status = 'Removed'
                $bytesReclaimed += $file.Length
                Write-Log -Message "Removed '$($file.FullName)' ($([math]::Round($file.Length / 1KB, 2)) KB)."
            }
            catch {
                $status = 'Failed'
                $errorMessage = $_.Exception.Message
                Write-Log -Level 'ERROR' -Message "Failed to remove '$($file.FullName)': $errorMessage"
            }
        }
        else {
            Write-Log -Message "Skipped '$($file.FullName)' (WhatIf or user declined)."
        }

        # Build a structured object for pipeline output and CSV export
        $results.Add([PSCustomObject]@{
            FileName      = $file.Name
            FullPath      = $file.FullName
            SizeKB        = [math]::Round($file.Length / 1KB, 2)
            LastWriteTime = $file.LastWriteTime
            Status        = $status
            Error         = $errorMessage
        })
    }

    # 3. Export CSV report if requested
    if ($ReportPath -and $results.Count -gt 0) {
        $results | Export-Csv -LiteralPath $ReportPath -NoTypeInformation -Encoding UTF8
        Write-Log -Message "Exported report to '$ReportPath'."
    }

    # 4. Output structured objects to the pipeline
    $results
}
catch {
    Write-Log -Level 'ERROR' -Message "Fatal error during cleanup: $($_.Exception.Message)"
    throw
}
finally {
    $mbReclaimed = [math]::Round($bytesReclaimed / 1MB, 2)
    Write-Log -Message "Cleanup finished. Matched: $($results.Count), Space reclaimed: $mbReclaimed MB."
}

#endregion Main Execution
