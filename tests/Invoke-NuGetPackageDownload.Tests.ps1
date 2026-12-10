BeforeAll {
    $script:nuGetDownloadScript = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../artifacts/ArtifactHandling/NuGet/Invoke-NuGetPackageDownload.ps1') -Raw
    $script:nuGetDownloadScript = $script:nuGetDownloadScript.Replace('Export-ModuleMember -Function Invoke-NuGetPackageDownload', '')
    . ([scriptblock]::Create($script:nuGetDownloadScript))

    $script:nuGetDownloadTestModule = [PSCustomObject]@{}
    $script:nuGetDownloadTestModule | Add-Member -MemberType ScriptMethod -Name NewBoundScriptBlock -Value {
        param([scriptblock]$ScriptBlock)
        $ScriptBlock
    }

    function Import-NuGetTools {}

    function Get-Module {
        [CmdletBinding()]
        param([string]$Name)

        if ($Name -eq 'BcContainerHelper') {
            return $script:nuGetDownloadTestModule
        }
    }

    function Get-NuGetAppInfos {
        [CmdletBinding()]
        param(
            [string]$AppFilesPath,
            [string]$ServiceTierFolder,
            [string[]]$AppIds
        )

        return $script:nuGetDownloadPlatformAppInfos
    }

    function Download-BcNuGetPackageToFolder {
        [CmdletBinding()]
        param(
            [string]$packageName,
            [string]$folder,
            [object[]]$installedApps,
            [string]$select,
            [bool]$allowPrerelease,
            [string]$downloadDependencies,
            [version]$installedPlatform,
            [string]$version
        )

        $global:nuGetDownloadArguments = $PSBoundParameters
    }
}

Describe 'Invoke-NuGetPackageDownload' {
    BeforeEach {
        Remove-Variable -Name applicationPlatformAppInfos -Scope Script -Force -ErrorAction SilentlyContinue
        $global:nuGetDownloadArguments = $null
        $script:nuGetDownloadPlatformAppInfos = @(
            [PSCustomObject]@{
                Id        = '63ca2fa4-4f03-4f2b-a480-172fef340d3f'
                Package   = 'Microsoft.System Application.63ca2fa4-4f03-4f2b-a480-172fef340d3f'
                Name      = 'System Application'
                Publisher = 'Microsoft'
                Version   = '25.0.0.0'
            }
            [PSCustomObject]@{
                Id        = 'c1335042-3002-4257-bf8a-75c898ccb1b8'
                Package   = 'Microsoft.Application.c1335042-3002-4257-bf8a-75c898ccb1b8'
                Name      = 'Application'
                Publisher = 'Microsoft'
                Version   = '25.0.0.0'
            }
        )
    }

    It 'converts native AppInfos, selects the highest version per AppId, and preserves Microsoft entries' {
        $appId = [guid]'9b14d0b1-9e97-4ca7-9c71-cc4ce5135531'
        $microsoftApplicationId = [guid]'c1335042-3002-4257-bf8a-75c898ccb1b8'
        $nativeAppInfos = @(
            [PSCustomObject]@{
                Name      = 'Contoso App'
                Publisher = 'Contoso'
                AppId     = $appId
                Version   = [version]'1.0.0.0'
            }
            [PSCustomObject]@{
                Name      = 'Contoso App'
                Publisher = 'Contoso'
                AppId     = $appId
                Version   = [version]'2.0.0.0'
            }
            [PSCustomObject]@{
                Name      = 'Application'
                Publisher = 'Microsoft'
                AppId     = $microsoftApplicationId
                Version   = [version]'24.0.0.0'
            }
        )
        Invoke-NuGetPackageDownload `
            -Destination (Join-Path $TestDrive 'package') `
            -Package 'Contoso.Requested.9b14d0b1-9e97-4ca7-9c71-cc4ce5135531' `
            -ServiceTierFolder 'C:\service' `
            -InstalledAppInfos $nativeAppInfos `
            -Select Latest `
            -AllowPrerelease $false

        $installedApps = @($global:nuGetDownloadArguments.installedApps)
        $contosoApps = @($installedApps | Where-Object { $_.Id -eq $appId.ToString() })
        $contosoApps.Count | Should -Be 1
        $contosoApps[0].Package | Should -Be "Contoso.ContosoApp.$appId" -Because 'spaces are removed from the existing package format'
        $contosoApps[0].Id | Should -Be $appId.ToString()
        $contosoApps[0].Version | Should -Be '2.0.0.0'
        $contosoApps[0].Version | Should -BeOfType ([string])
        @($installedApps | Where-Object { $_.Id -eq $microsoftApplicationId.ToString() })[0].Version |
            Should -Be '25.0.0.0'
        $global:nuGetDownloadArguments.installedPlatform | Should -Be ([version]'25.0.0.0')
    }
}
