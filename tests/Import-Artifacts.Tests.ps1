BeforeAll {
    . (Join-Path $PSScriptRoot '../artifacts/ArtifactHandling/Get-FontFileExtensions.ps1')
    $script:importArtifactsPath = Join-Path $PSScriptRoot '../artifacts/ArtifactHandling/Import-Artifacts.ps1'
    $script:importArtifactsScript = Get-Content -LiteralPath $script:importArtifactsPath -Raw
    $script:importArtifactsScript = $script:importArtifactsScript -replace '(?m)^Export-ModuleMember -Function Import-Artifacts\s*$', ''
    . ([scriptblock]::Create($script:importArtifactsScript))

    function global:Get-TelemetryClient { $null }
    function global:Add-ArtifactsLog {}
    function global:Get-ArtifactJson { $null }
    function global:Invoke-LogOperation {}

    function global:Get-AppFilesSortedByDependencies {
        [CmdletBinding()]
        param([string]$Path, [int]$Depth, [string]$Filter, [string]$ExcludeExpr)
        $global:importArtifactsAppSearch = @{ Path = $Path; Depth = $Depth }
        $global:importArtifactsApps
    }

    function global:Import-AppArtifact {
        [CmdletBinding()]
        param(
            [Parameter(ValueFromPipeline)][object]$App,
            [string]$ServerInstance,
            [string]$Tenant,
            [string]$DatabaseServer,
            [string]$Scope,
            [string]$SyncMode,
            [object]$telemetryClient,
            [bool]$IsModifiedBaseApp,
            [string]$DevEndpointUrl,
            [string]$DevEndpointUser,
            [string]$DevEndpointPassword,
            [switch]$SkipServiceRestartCheck
        )
        process {
            $global:importArtifactsAppPaths += $App.Path
            if ($global:importArtifactsAppFailure) {
                Write-Error $global:importArtifactsAppFailure
            }
        }
    }

    function global:Import-FobArtifact {
        [CmdletBinding()]
        param(
            [Parameter(ValueFromPipeline)][object]$InputObject,
            [string]$NavServiceName,
            [string]$ServerInstance,
            [string]$Tenant,
            [string]$DatabaseServer,
            [object]$telemetryClient,
            [switch]$SkipServiceRestartCheck
        )
        process { $global:importArtifactsFobPaths += $InputObject.FullName }
    }

    function global:Import-RIMArtifact {
        [CmdletBinding()]
        param(
            [Parameter(ValueFromPipeline)][object]$InputObject,
            [string]$ServerInstance,
            [string]$Tenant,
            [object]$telemetryClient,
            [switch]$SkipServiceRestartCheck
        )
        process { $global:importArtifactsRimPaths += $InputObject.FullName }
    }

    function global:Import-Fonts {
        [CmdletBinding()]
        param(
            [string[]]$Path,
            [string]$NavServiceName,
            [string]$ServerInstance,
            [string]$Tenant,
            [object]$telemetryClient
        )
        $global:importArtifactsFontPaths += $Path
        $global:importArtifactsFontImportCalls++
    }

    function New-ImportArtifactsFixture {
        $path = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        New-Item -ItemType Directory -Path $path | Out-Null
        $appPath = Join-Path $path 'app.app'
        Set-Content -LiteralPath $appPath -Value 'app'
        Set-Content -LiteralPath (Join-Path $path 'font.ttf') -Value 'font'
        $global:importArtifactsApps = @(
            [PSCustomObject]@{
                AppId = [guid]::NewGuid()
                Version = [version]'1.0.0.0'
                Name = 'Test App'
                Publisher = 'Test Publisher'
                ProcessOrder = 0
                Dependencies = @()
                Path = $appPath
            }
        )
        $path
    }
}

Describe 'Import-Artifacts error contract' {
    BeforeEach {
        $global:importArtifactsAppFailure = 'App import failed'
        $global:importArtifactsAppSearch = $null
        $global:importArtifactsAppPaths = @()
        $global:importArtifactsFobPaths = @()
        $global:importArtifactsRimPaths = @()
        $global:importArtifactsFontImportCalls = 0
        $global:importArtifactsFontPaths = @()
        Mock Get-ChildItem -ParameterFilter { $Path -eq 'C:\run\my\apps' } {}
    }

    It 'returns the shared supported font extensions' {
        @(Get-FontFileExtensions) | Should -Be @('.fon', '.fnt', '.ttf', '.ttc', '.otf')
    }

    It 'continues after a nested non-terminating error when ThrowErrors is disabled' {
        $path = New-ImportArtifactsFixture

        {
            Import-Artifacts -Path $path -NavServiceName 'BC' -ThrowErrors $false -SkipSharedFontImport
        } | Should -Not -Throw

        $global:importArtifactsAppPaths.Count | Should -Be 1
        $global:importArtifactsFontImportCalls | Should -Be 0
    }

    It 'makes a nested non-terminating import error terminating when ThrowErrors is enabled' {
        $path = New-ImportArtifactsFixture

        {
            Import-Artifacts -Path $path -NavServiceName 'BC' -ThrowErrors $true -ErrorAction Stop
        } | Should -Throw '*App import failed*'

        $global:importArtifactsFontImportCalls | Should -Be 0
    }

    It 'preserves startup continuation and does not import fonts from the artifact path by default' {
        $path = New-ImportArtifactsFixture

        Import-Artifacts -Path $path -NavServiceName 'BC' -ErrorAction SilentlyContinue -SkipSharedFontImport

        $global:importArtifactsFontImportCalls | Should -Be 0
    }

    It 'imports fonts from the artifact path when explicitly enabled' {
        $path = New-ImportArtifactsFixture
        $global:importArtifactsAppFailure = $null

        Import-Artifacts -Path $path -NavServiceName 'BC' -ErrorAction SilentlyContinue -SkipSharedFontImport -ImportFontsFromPath

        $global:importArtifactsFontImportCalls | Should -Be 1
        $global:importArtifactsFontPaths | Should -Contain (Join-Path $path 'font.ttf')
        $global:importArtifactsAppSearch.Depth | Should -Be 4
    }

    It 'keeps SkipFontImport as the overall font-import switch' {
        $path = New-ImportArtifactsFixture
        $global:importArtifactsAppFailure = $null

        Import-Artifacts -Path $path -NavServiceName 'BC' -ErrorAction SilentlyContinue -SkipFontImport $true -ImportFontsFromPath

        $global:importArtifactsFontImportCalls | Should -Be 0
    }

    It 'finds grouped nested app, FOB, RapidStart, and font files within the configured maximum depth' {
        $path = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        $nestedPath = Join-Path $path 'general/001/nested/one/two'
        New-Item -ItemType Directory -Path $nestedPath -Force | Out-Null
        $appPath = Join-Path $nestedPath 'app.app'
        $fobPath = Join-Path $nestedPath 'data.fob'
        $rimPath = Join-Path $nestedPath 'data.rapidstart'
        $fontPath = Join-Path $nestedPath 'font.ttf'
        Set-Content -LiteralPath $appPath -Value 'app'
        Set-Content -LiteralPath $fobPath -Value 'fob'
        Set-Content -LiteralPath $rimPath -Value 'rapidstart'
        Set-Content -LiteralPath $fontPath -Value 'font'
        $global:importArtifactsAppFailure = $null
        $global:importArtifactsApps = @(
            [PSCustomObject]@{
                AppId = [guid]::NewGuid()
                Version = [version]'1.0.0.0'
                Name = 'Test App'
                Publisher = 'Test Publisher'
                ProcessOrder = 0
                Dependencies = @()
                Path = $appPath
            }
        )

        Import-Artifacts -Path $path -NavServiceName 'BC' -MaxDepth 5 -ImportFontsFromPath -SkipSharedFontImport -ErrorAction Stop

        $global:importArtifactsAppSearch.Path | Should -Be $path
        $global:importArtifactsAppSearch.Depth | Should -Be 5
        $global:importArtifactsAppPaths | Should -Contain $appPath
        $global:importArtifactsFobPaths | Should -Contain $fobPath
        $global:importArtifactsRimPaths | Should -Contain $rimPath
        $global:importArtifactsFontPaths | Should -Contain $fontPath
    }
}
