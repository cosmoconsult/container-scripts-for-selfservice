<#
    .SYNOPSIS
    Deploys artifacts into a running container from a manifest with the same shape as the container creation artifacts.

    .DESCRIPTION
    DeploymentPath must contain artifacts.json as a JSON array of artifacts:
        [ <Artifact>, ... ]
    The API converts incoming DevOpsArtifacts to local URL artifacts before writing this manifest.
    The manifest remains in the deployment folder after reading; deployment status and output remain available
    through AsyncExec.
    Azure DevOps feeds use the container's AZURE_DEVOPS_EXT_PAT, NuGet packages are resolved from the container's
    configured NuGet feeds, and other files are staged in the deployment folder (e.g. uploads\) and referenced by
    local path.
    Invalid JSON and demo/IP artifacts are rejected.
    Artifacts are processed in manifest order with NuGet packages last and imported with Import-Artifacts without
    applying the startup app exclusion filter. The deployment folder is kept for traceability:
        uploads\         uploaded artifacts
        apps\            downloaded artifacts (general\)
#>
[CmdletBinding()]
param (
    [Parameter(Mandatory = $true)]
    [string]$DeploymentPath,
    [ValidateSet('Global', 'Tenant', 'Dev')]
    [string]$DeployScope = 'Tenant',
    [ValidateSet('Add', 'ForceSync')]
    [string]$SyncMode = 'Add',
    [ValidateSet('Earliest', 'EarliestMatching', 'Latest', 'LatestMatching', 'Exact', 'Any')]
    [string]$NuGetSelectMode = '',
    [switch]$ConsiderInstalledApps,
    [string]$DevEndpointUrl = '',
    [string]$DevEndpointUser = '',
    [string]$DevEndpointPassword = ''
)

$ErrorActionPreference = 'Stop'
$artifactsJsonPath = Join-Path $DeploymentPath 'artifacts.json'
$appsPath = Join-Path $DeploymentPath 'apps'

try {
    $artifactsJson = Get-Content -LiteralPath $artifactsJsonPath -Raw
    try {
        $artifacts = @((ConvertFrom-Json -InputObject $artifactsJson -ErrorAction Stop) | Where-Object { $_ })
    }
    catch {
        throw 'Manifest is invalid JSON'
    }

    C:\run\prompt.ps1 -silent
    Import-Module 'C:\run\PPIArtifactUtils.psd1' -Force -ErrorAction Stop

    if (-not $artifacts) {
        throw 'Manifest must contain at least one artifact'
    }
    $unsupported = @($artifacts | Where-Object { $_.target -in @('bak', 'saasbak', 'demodata') -or $_.type -eq 'ipartifact' })
    if ($unsupported) {
        throw "Artifacts with targets 'bak', 'saasbak', or 'demodata', and IP artifacts (type 'ipartifact') are handled during container creation/setup, not deployment into a running container: $($unsupported.name -join ', ')"
    }

    $serviceTierFolder = Get-NAVServiceTierFolder
    $downloadParameters = @{
        Destination             = $appsPath
        GroupByDependency       = $true
        ServiceTierFolder       = $serviceTierFolder
        SkipServiceRestartCheck = $true
        ThrowOnError            = $true
        ValidateArtifact        = $true
    }
    if ($artifacts | Where-Object { $_.type -eq 'nuget' }) {
        if ($NuGetSelectMode) {
            $env:nuGetFeedSelectMode = $NuGetSelectMode
        }
        . 'C:\run\my\ExtendedEnvironment.ps1' # NuGet feeds are configured in the extended environment
        Install-NuGetTools
        Initialize-NuGetFeeds
        $artifacts = @(Resolve-NuGetArtifactsFromLocalAppFiles -Artifacts $artifacts -ServiceTierFolder $serviceTierFolder)
        if ($ConsiderInstalledApps) {
            $downloadParameters.InstalledAppInfos = @(Get-NAVAppInfo -ServerInstance BC -Tenant default -TenantSpecificProperties -ErrorAction Stop |
                Where-Object { $_.IsInstalled })
        }
    }
    # Sort NuGet packages last after resolving local app files.
    $artifacts = @($artifacts |
        Group-Object { [int]($_.type -eq 'nuget') } | Sort-Object { [int]$_.Name } | ForEach-Object { $_.Group })
    $downloadParameters.AllArtifacts = $artifacts
    $artifacts | Invoke-DownloadArtifact @downloadParameters

    New-Item -Path $appsPath -ItemType Directory -Force | Out-Null
    $importFonts = [bool]($artifacts | Where-Object { $_.target -in @('font', 'fonts') })
    # Include the general folder in the artifact search depth.
    Import-Artifacts `
        -Path $appsPath `
        -NavServiceName 'MicrosoftDynamicsNavServer$BC' `
        -ServerInstance BC `
        -Scope $DeployScope `
        -SyncMode $SyncMode `
        -ExcludeApps $false `
        -ImportFontsFromPath `
        -ThrowErrors $true `
        -SkipSharedFontImport:(-not $importFonts) `
        -MaxDepth 5 `
        -ErrorAction Stop `
        -SkipServiceRestartCheck `
        -DevEndpointUrl $DevEndpointUrl `
        -DevEndpointUser $DevEndpointUser `
        -DevEndpointPassword $DevEndpointPassword

    Write-Host 'Artifact import finished'
}
catch {
    Write-Host "Artifact deployment failed: $($_.Exception.Message)"
    throw
}
