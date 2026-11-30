BeforeAll {
    $script:deploymentPath = Join-Path $PSScriptRoot '../artifacts/Invoke-ArtifactsDeployment.ps1'
    $script:deploymentScript = Get-Content -LiteralPath $script:deploymentPath -Raw
    $script:deploymentScript = $script:deploymentScript.
        Replace('C:\run\prompt.ps1 -silent', 'Test-ArtifactDeploymentPrompt -Silent').
        Replace("Import-Module 'C:\run\PPIArtifactUtils.psd1' -Force -ErrorAction Stop", 'Test-ArtifactDeploymentModuleImport').
        Replace(". 'C:\run\my\ExtendedEnvironment.ps1' # NuGet feeds are configured in the extended environment", 'Test-ArtifactDeploymentExtendedEnvironment').
        Replace('Install-NuGetTools', 'Test-ArtifactDeploymentInstallNuGetTools').
        Replace('Initialize-NuGetFeeds', 'Test-ArtifactDeploymentInitializeNuGetFeeds').
        Replace('Resolve-NuGetArtifactsFromLocalAppFiles', 'Test-ArtifactDeploymentResolveNuGetArtifacts').
        Replace('Invoke-DownloadArtifact', 'Test-ArtifactDeploymentDownload').
        Replace('Import-Artifacts', 'Test-ArtifactDeploymentImport')

    function global:Test-ArtifactDeploymentPrompt {
        param([switch]$Silent)
    }

    function global:Test-ArtifactDeploymentModuleImport {
    }

    function global:Test-ArtifactDeploymentExtendedEnvironment {
        $global:artifactDeploymentEnvironmentCalls++
    }

    function global:Test-ArtifactDeploymentInstallNuGetTools {}
    function global:Test-ArtifactDeploymentInitializeNuGetFeeds {}

    function global:Test-ArtifactDeploymentResolveNuGetArtifacts {
        param($Artifacts, $ServiceTierFolder)
        $global:artifactDeploymentResolvedNames = @($Artifacts | ForEach-Object name)
        return $Artifacts
    }

    function global:Get-NAVServiceTierFolder {
        'C:\service'
    }

    function global:Test-ArtifactDeploymentDownload {
        [CmdletBinding()]
        param (
            [Parameter(ValueFromPipeline)]
            [object]$InputObject,
            [object[]]$AllArtifacts,
            [string]$Destination,
            [switch]$GroupByDependency,
            [string]$ServiceTierFolder,
            [switch]$SkipServiceRestartCheck,
            [switch]$ThrowOnError,
            [switch]$ValidateArtifact
        )
        begin {
            $global:artifactDeploymentDownloadCalls++
            $global:artifactDeploymentDownloadItems = @()
            $global:artifactDeploymentDownloadOptions = @{
                AllArtifacts = $AllArtifacts
                Destination = $Destination
                GroupByDependency = $GroupByDependency
            }
        }
        process {
            $global:artifactDeploymentDownloadItems += $InputObject
        }
    }

    function global:Test-ArtifactDeploymentImport {
        [CmdletBinding()]
        param (
            [string]$Path,
            [string]$NavServiceName,
            [string]$ServerInstance,
            [string]$Scope,
            [string]$SyncMode,
            [bool]$ExcludeApps,
            [bool]$ThrowErrors,
            [switch]$ImportFontsFromPath,
            [switch]$SkipSharedFontImport,
            [switch]$SkipServiceRestartCheck,
            [string]$DevEndpointUrl,
            [string]$DevEndpointUser,
            [string]$DevEndpointPassword
        )
        $global:artifactDeploymentImportCalls++
        $global:artifactDeploymentThrowErrors = $ThrowErrors
        $global:artifactDeploymentErrorAction = $ErrorActionPreference
        $global:artifactDeploymentImportFontsFromPath = $ImportFontsFromPath
        $global:artifactDeploymentSkipSharedFontImport = $SkipSharedFontImport
        if ($global:artifactDeploymentImportError) {
            Write-Error $global:artifactDeploymentImportError
        }
    }

    function Invoke-TestArtifactDeployment {
        param([object[]]$Artifacts)

        $deploymentRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        New-Item -ItemType Directory -Path $deploymentRoot | Out-Null
        $global:artifactDeploymentRoot = $deploymentRoot
        ConvertTo-Json -InputObject $Artifacts -Depth 20 | Set-Content -LiteralPath (Join-Path $deploymentRoot 'manifest.json')
        $ErrorActionPreference = 'Continue'
        & ([scriptblock]::Create($script:deploymentScript)) -DeploymentPath $deploymentRoot
    }
}

Describe 'Invoke-ArtifactsDeployment' {
    BeforeEach {
        $global:artifactDeploymentEnvironmentCalls = 0
        $global:artifactDeploymentDownloadCalls = 0
        $global:artifactDeploymentImportCalls = 0
        $global:artifactDeploymentThrowErrors = $false
        $global:artifactDeploymentImportFontsFromPath = $false
        $global:artifactDeploymentSkipSharedFontImport = $false
        $global:artifactDeploymentErrorAction = $null
        $global:artifactDeploymentImportError = $null
        $global:artifactDeploymentDownloadItems = @()
        $global:artifactDeploymentDownloadOptions = $null
        $global:artifactDeploymentResolvedNames = @()
    }

    It 'downloads the manifest artifacts in one pipeline with NuGet last and the shared general-folder layout' {
        $artifacts = @(
            @{ name = 'first-app'; type = 'url'; target = 'app'; url = 'https://example.test/first.app' }
            @{ name = 'first-nuget'; type = 'nuget'; target = 'app' }
            @{ name = 'font'; type = 'url'; target = 'fonts'; url = 'https://example.test/font.zip' }
            @{ name = 'second-nuget'; type = 'nuget'; target = 'app' }
        )

        Invoke-TestArtifactDeployment -Artifacts $artifacts | Out-Null

        $global:artifactDeploymentDownloadCalls | Should -Be 1
        (Get-Content -LiteralPath (Join-Path $global:artifactDeploymentRoot 'manifest.json') -Raw).TrimStart().StartsWith('[') |
            Should -BeTrue
        @($global:artifactDeploymentDownloadItems | ForEach-Object name) | Should -Be @(
            'first-app', 'font', 'first-nuget', 'second-nuget'
        )
        @($global:artifactDeploymentDownloadOptions.AllArtifacts | ForEach-Object name) | Should -Be @(
            'first-app', 'font', 'first-nuget', 'second-nuget'
        )
        $global:artifactDeploymentDownloadOptions.GroupByDependency | Should -BeTrue
        $global:artifactDeploymentResolvedNames | Should -Be @(
            'first-app', 'font', 'first-nuget', 'second-nuget'
        )
        $global:artifactDeploymentImportCalls | Should -Be 1
        $global:artifactDeploymentImportFontsFromPath | Should -BeTrue
    }

    It 'enables artifact-path font discovery for a mixed ZIP without a font target' {
        $artifacts = @(
            @{ name = 'mixed-archive'; type = 'url'; target = 'app'; url = 'https://example.test/mixed.zip' }
        )

        Invoke-TestArtifactDeployment -Artifacts $artifacts | Out-Null

        $global:artifactDeploymentImportCalls | Should -Be 1
        $global:artifactDeploymentImportFontsFromPath | Should -BeTrue
        $global:artifactDeploymentSkipSharedFontImport | Should -BeTrue
        $manifestPath = Join-Path $global:artifactDeploymentRoot 'manifest.json'
        Test-Path -LiteralPath $manifestPath | Should -BeTrue
        (Get-Content -LiteralPath $manifestPath -Raw).TrimStart().StartsWith('[') | Should -BeTrue
    }

    It 'uses ErrorAction Stop alone to fail deployment on import errors' {
        $global:artifactDeploymentImportError = 'App import failed'
        $artifacts = @(
            @{ name = 'first-app'; type = 'url'; target = 'app'; url = 'https://example.test/first.app' }
        )

        { Invoke-TestArtifactDeployment -Artifacts $artifacts } | Should -Throw '*App import failed*'
        $global:artifactDeploymentImportCalls | Should -Be 1
        $global:artifactDeploymentThrowErrors | Should -BeFalse
        $global:artifactDeploymentErrorAction | Should -Be ([System.Management.Automation.ActionPreference]::Stop)
    }

    It 'handles an empty JSON array without collapsing the empty result' {
        $artifacts = @()

        { Invoke-TestArtifactDeployment -Artifacts $artifacts } | Should -Throw '*at least one artifact*'
        $global:artifactDeploymentDownloadCalls | Should -Be 0
        $manifestPath = Join-Path $global:artifactDeploymentRoot 'manifest.json'
        Test-Path -LiteralPath $manifestPath | Should -BeTrue
        (Get-Content -LiteralPath $manifestPath -Raw).Trim() | Should -Be '[]'
    }

    It 'rejects backup and demo-data targets before downloading' {
        $artifacts = @(
            @{ name = 'backup'; type = 'url'; target = 'bak'; url = 'https://example.test/backup.zip' }
            @{ name = 'saas-backup'; type = 'url'; target = 'saasbak'; url = 'https://example.test/saas-backup.zip' }
            @{ name = 'demo-data'; type = 'url'; target = 'demodata'; url = 'https://example.test/demo.zip' }
        )

        { Invoke-TestArtifactDeployment -Artifacts $artifacts } |
            Should -Throw "*targets 'bak', 'saasbak', or 'demodata'*handled during container creation/setup*backup*saas-backup*demo-data*"
        $global:artifactDeploymentDownloadCalls | Should -Be 0
    }

    It 'continues to reject the ipartifact type before downloading' {
        $artifacts = @(
            @{ name = 'ip-artifact'; type = 'ipartifact'; target = 'app'; url = 'https://example.test/ipartifact.zip' }
        )

        { Invoke-TestArtifactDeployment -Artifacts $artifacts } |
            Should -Throw "*IP artifacts (type 'ipartifact')*handled during container creation/setup*ip-artifact*"
        $global:artifactDeploymentDownloadCalls | Should -Be 0
    }

    It 'does not reject the ipartifact target by itself' {
        $artifacts = @(
            @{ name = 'custom-target'; type = 'url'; target = 'ipartifact'; url = 'https://example.test/custom.zip' }
        )

        Invoke-TestArtifactDeployment -Artifacts $artifacts | Out-Null

        $global:artifactDeploymentDownloadCalls | Should -Be 1
        $global:artifactDeploymentImportCalls | Should -Be 1
    }
}
