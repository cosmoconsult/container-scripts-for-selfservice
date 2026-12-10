BeforeAll {
    $script:convertFromJsonCommand = Get-Command ConvertFrom-Json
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

    function global:Get-NAVAppInfo {
        [CmdletBinding()]
        param (
            [string]$ServerInstance,
            [string]$Tenant,
            [switch]$TenantSpecificProperties
        )
        $global:artifactDeploymentNavAppInfoCalls++
        return $global:artifactDeploymentNavAppInfos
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
            [switch]$ValidateArtifact,
            [object[]]$InstalledAppInfos
        )
        begin {
            $global:artifactDeploymentDownloadCalls++
            $global:artifactDeploymentDownloadItems = @()
            $global:artifactDeploymentDownloadOptions = @{
                AllArtifacts = $AllArtifacts
                Destination = $Destination
                GroupByDependency = $GroupByDependency
                InstalledAppInfos = $InstalledAppInfos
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
            [int]$MaxDepth,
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
        $global:artifactDeploymentImportPath = $Path
        $global:artifactDeploymentImportMaxDepth = $MaxDepth
        $global:artifactDeploymentThrowErrors = $ThrowErrors
        $global:artifactDeploymentErrorAction = $ErrorActionPreference
        $global:artifactDeploymentImportFontsFromPath = $ImportFontsFromPath
        $global:artifactDeploymentSkipSharedFontImport = $SkipSharedFontImport
        if ($global:artifactDeploymentImportError) {
            Write-Error $global:artifactDeploymentImportError
        }
    }

    function Invoke-TestArtifactDeployment {
        param(
            [object[]]$Artifacts,
            [switch]$ConsiderInstalledApps
        )

        $deploymentRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        New-Item -ItemType Directory -Path $deploymentRoot | Out-Null
        $global:artifactDeploymentRoot = $deploymentRoot
        ConvertTo-Json -InputObject $Artifacts -Depth 20 | Set-Content -LiteralPath (Join-Path $deploymentRoot 'artifacts.json')
        $ErrorActionPreference = 'Continue'
        & ([scriptblock]::Create($script:deploymentScript)) -DeploymentPath $deploymentRoot -ConsiderInstalledApps:$ConsiderInstalledApps
    }
}

Describe 'Invoke-ArtifactsDeployment' {
    BeforeEach {
        $global:artifactDeploymentEnvironmentCalls = 0
        $global:artifactDeploymentDownloadCalls = 0
        $global:artifactDeploymentImportCalls = 0
        $global:artifactDeploymentImportPath = $null
        $global:artifactDeploymentImportMaxDepth = 0
        $global:artifactDeploymentThrowErrors = $false
        $global:artifactDeploymentImportFontsFromPath = $false
        $global:artifactDeploymentSkipSharedFontImport = $false
        $global:artifactDeploymentErrorAction = $null
        $global:artifactDeploymentImportError = $null
        $global:artifactDeploymentDownloadItems = @()
        $global:artifactDeploymentDownloadOptions = $null
        $global:artifactDeploymentResolvedNames = @()
        $global:artifactDeploymentNavAppInfoCalls = 0
        $global:artifactDeploymentNavAppInfos = @()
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
        (Get-Content -LiteralPath (Join-Path $global:artifactDeploymentRoot 'artifacts.json') -Raw).TrimStart().StartsWith('[') |
            Should -BeTrue
        @($global:artifactDeploymentDownloadItems | ForEach-Object name) | Should -Be @(
            'first-app', 'font', 'first-nuget', 'second-nuget'
        )
        @($global:artifactDeploymentDownloadOptions.AllArtifacts | ForEach-Object name) | Should -Be @(
            'first-app', 'font', 'first-nuget', 'second-nuget'
        )
        $global:artifactDeploymentDownloadOptions.GroupByDependency | Should -BeTrue
        $global:artifactDeploymentResolvedNames | Should -Be @(
            'first-app', 'first-nuget', 'font', 'second-nuget'
        )
        $global:artifactDeploymentImportCalls | Should -Be 1
        $global:artifactDeploymentImportPath | Should -Be (Join-Path $global:artifactDeploymentRoot 'apps')
        $global:artifactDeploymentImportMaxDepth | Should -Be 5
        $global:artifactDeploymentImportFontsFromPath | Should -BeTrue
        $global:artifactDeploymentNavAppInfoCalls | Should -Be 0
        $global:artifactDeploymentDownloadOptions.InstalledAppInfos | Should -BeNullOrEmpty
    }

    It 'enumerates a manifest array when ConvertFrom-Json returns it as a single pipeline object' {
        Mock ConvertFrom-Json {
            param($InputObject)
            ,@(& $script:convertFromJsonCommand -InputObject $InputObject)
        }
        $artifacts = @(
            @{ name = 'first-nuget'; type = 'nuget'; target = 'app' }
            @{ name = 'first-app'; type = 'url'; target = 'app'; url = 'https://example.test/first.app' }
            @{ name = 'second-nuget'; type = 'nuget'; target = 'app' }
            @{ name = 'second-app'; type = 'url'; target = 'app'; url = 'https://example.test/second.app' }
        )

        Invoke-TestArtifactDeployment -Artifacts $artifacts | Out-Null

        @($global:artifactDeploymentDownloadItems | ForEach-Object name) | Should -Be @(
            'first-app', 'second-app', 'first-nuget', 'second-nuget'
        )
        @($global:artifactDeploymentDownloadOptions.AllArtifacts).Count | Should -Be 4
        $global:artifactDeploymentImportCalls | Should -Be 1
    }

    It 'enables artifact-path font discovery for a mixed ZIP without a font target' {
        $artifacts = @(
            @{ name = 'mixed-archive'; type = 'url'; target = 'app'; url = 'https://example.test/mixed.zip' }
        )

        Invoke-TestArtifactDeployment -Artifacts $artifacts | Out-Null

        $global:artifactDeploymentImportCalls | Should -Be 1
        $global:artifactDeploymentImportFontsFromPath | Should -BeTrue
        $global:artifactDeploymentSkipSharedFontImport | Should -BeTrue
        $manifestPath = Join-Path $global:artifactDeploymentRoot 'artifacts.json'
        Test-Path -LiteralPath $manifestPath | Should -BeTrue
        (Get-Content -LiteralPath $manifestPath -Raw).TrimStart().StartsWith('[') | Should -BeTrue
    }

    It 'imports font-only deployments once from the apps root and still scans shared fonts' {
        $artifacts = @(
            @{ name = 'font'; type = 'url'; target = 'fonts'; url = 'https://example.test/font.zip' }
        )

        Invoke-TestArtifactDeployment -Artifacts $artifacts | Out-Null

        $global:artifactDeploymentImportCalls | Should -Be 1
        $global:artifactDeploymentImportPath | Should -Be (Join-Path $global:artifactDeploymentRoot 'apps')
        Test-Path -LiteralPath $global:artifactDeploymentImportPath | Should -BeTrue
        $global:artifactDeploymentImportMaxDepth | Should -Be 5
        $global:artifactDeploymentImportFontsFromPath | Should -BeTrue
        $global:artifactDeploymentSkipSharedFontImport | Should -BeFalse
    }

    It 'uses ThrowErrors and ErrorAction Stop to fail deployment on import errors' {
        Mock Write-Host {}
        $global:artifactDeploymentImportError = 'App import failed'
        $artifacts = @(
            @{ name = 'first-app'; type = 'url'; target = 'app'; url = 'https://example.test/first.app' }
        )

        { Invoke-TestArtifactDeployment -Artifacts $artifacts } | Should -Throw '*App import failed*'
        $global:artifactDeploymentImportCalls | Should -Be 1
        $global:artifactDeploymentThrowErrors | Should -BeTrue
        $global:artifactDeploymentErrorAction | Should -Be ([System.Management.Automation.ActionPreference]::Stop)
        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter { $Object -like '*Artifact deployment failed: App import failed*' }
    }

    It 'handles an empty JSON array without collapsing the empty result' {
        $artifacts = @()

        { Invoke-TestArtifactDeployment -Artifacts $artifacts } | Should -Throw '*at least one artifact*'
        $global:artifactDeploymentDownloadCalls | Should -Be 0
        $manifestPath = Join-Path $global:artifactDeploymentRoot 'artifacts.json'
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

    It 'passes only installed native NAV AppInfos when ConsiderInstalledApps is enabled' {
        $installedApp = [pscustomobject]@{
            Name      = 'Contoso App'
            Publisher = 'Contoso'
            AppId     = [guid]'9b14d0b1-9e97-4ca7-9c71-cc4ce5135531'
            Version   = [version]'1.2.3.4'
            IsInstalled = $true
        }
        $notInstalledApp = [pscustomobject]@{
            Name      = 'Uninstalled App'
            Publisher = 'Contoso'
            AppId     = [guid]'cd44bb17-d512-43c8-9136-a6b8bd04c64f'
            Version   = [version]'1.0.0.0'
            IsInstalled = $false
        }
        $global:artifactDeploymentNavAppInfos = @($installedApp, $notInstalledApp)
        $artifacts = @(
            @{ name = 'package'; type = 'nuget'; target = 'app'; version = 'Any' }
        )

        Invoke-TestArtifactDeployment -Artifacts $artifacts -ConsiderInstalledApps | Out-Null

        $global:artifactDeploymentNavAppInfoCalls | Should -Be 1
        @($global:artifactDeploymentDownloadOptions.InstalledAppInfos).Count | Should -Be 1
        [object]::ReferenceEquals($global:artifactDeploymentDownloadOptions.InstalledAppInfos[0], $installedApp) |
            Should -BeTrue
        $global:artifactDeploymentDownloadOptions.InstalledAppInfos[0].PSObject.Properties['Package'] |
            Should -BeNullOrEmpty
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

Describe 'Test-ArtifactArchive' {
    BeforeAll {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $scriptPath = Join-Path $PSScriptRoot '../artifacts/ArtifactHandling/Invoke-DownloadArtifactCore.ps1'
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$parseErrors)
        if ($parseErrors.Count) {
            throw "Could not parse $scriptPath`: $parseErrors"
        }
        $validator = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Test-ArtifactArchive'
        }, $true)
        if (-not $validator) {
            throw 'Test-ArtifactArchive not found'
        }
        . ([scriptblock]::Create($validator.Extent.Text))

        function New-ArtifactArchiveFixture {
            param ([string[]]$Entries)

            $path = Join-Path $TestDrive "$([guid]::NewGuid()).zip"
            $archive = [System.IO.Compression.ZipFile]::Open($path, [System.IO.Compression.ZipArchiveMode]::Create)
            try {
                foreach ($entry in $Entries) {
                    $null = $archive.CreateEntry($entry)
                }
            }
            finally {
                $archive.Dispose()
            }
            $path
        }
    }

    BeforeEach {
        $destination = Join-Path $TestDrive 'destination'
        $null = New-Item -ItemType Directory -Path $destination -Force
    }

    It 'accepts entries within the destination' {
        $archive = New-ArtifactArchiveFixture -Entries @('folder/file.txt', 'folder/../other.txt')
        { Test-ArtifactArchive -Path $archive -DestinationPath $destination } | Should -Not -Throw
    }

    It 'rejects relative traversal outside the destination' {
        $archive = New-ArtifactArchiveFixture -Entries @('safe.txt', '../outside.txt')
        { Test-ArtifactArchive -Path $archive -DestinationPath $destination } | Should -Throw '*outside the destination directory*'
    }

    It 'rejects paths that only share the destination prefix' {
        $archive = New-ArtifactArchiveFixture -Entries '../destination-other/file.txt'
        { Test-ArtifactArchive -Path $archive -DestinationPath $destination } | Should -Throw '*outside the destination directory*'
    }

    It 'rejects rooted paths outside the destination' {
        $archive = New-ArtifactArchiveFixture -Entries (Join-Path $TestDrive 'outside.txt')
        { Test-ArtifactArchive -Path $archive -DestinationPath $destination } | Should -Throw '*outside the destination directory*'
    }

    It 'accepts a rooted path inside the destination' {
        $archive = New-ArtifactArchiveFixture -Entries (Join-Path $destination 'inside.txt')
        { Test-ArtifactArchive -Path $archive -DestinationPath $destination } | Should -Not -Throw
    }

    It 'rejects Windows backslash traversal' -Skip:([System.IO.Path]::DirectorySeparatorChar -ne '\') {
        $archive = New-ArtifactArchiveFixture -Entries '..\outside.txt'
        { Test-ArtifactArchive -Path $archive -DestinationPath $destination } | Should -Throw '*outside the destination directory*'
    }

    It 'rejects a Windows drive-rooted path outside the destination' -Skip:([System.IO.Path]::DirectorySeparatorChar -ne '\') {
        $outside = Join-Path ([System.IO.Path]::GetPathRoot($destination)) 'artifact-archive-outside.txt'
        $archive = New-ArtifactArchiveFixture -Entries $outside
        { Test-ArtifactArchive -Path $archive -DestinationPath $destination } | Should -Throw '*outside the destination directory*'
    }

    It 'rejects a Windows root-relative path outside the destination' -Skip:([System.IO.Path]::DirectorySeparatorChar -ne '\') {
        $archive = New-ArtifactArchiveFixture -Entries '\artifact-archive-outside.txt'
        { Test-ArtifactArchive -Path $archive -DestinationPath $destination } | Should -Throw '*outside the destination directory*'
    }

    It 'rejects Windows UNC paths outside the destination' -Skip:([System.IO.Path]::DirectorySeparatorChar -ne '\') {
        $archive = New-ArtifactArchiveFixture -Entries '\\server\share\outside.txt'
        { Test-ArtifactArchive -Path $archive -DestinationPath $destination } | Should -Throw '*outside the destination directory*'
    }

    It 'compares Windows paths without regard to case' -Skip:([System.IO.Path]::DirectorySeparatorChar -ne '\') {
        $archive = New-ArtifactArchiveFixture -Entries (Join-Path $destination.ToUpperInvariant() 'inside.txt')
        { Test-ArtifactArchive -Path $archive -DestinationPath $destination } | Should -Not -Throw
    }

    It 'compares non-Windows paths with regard to case' -Skip:([System.IO.Path]::DirectorySeparatorChar -eq '\') {
        $archive = New-ArtifactArchiveFixture -Entries '../DESTINATION/outside.txt'
        { Test-ArtifactArchive -Path $archive -DestinationPath $destination } | Should -Throw '*outside the destination directory*'
    }
}
