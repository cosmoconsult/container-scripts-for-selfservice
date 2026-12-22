BeforeAll {
    $helperPath = Join-Path $PSScriptRoot '..\artifacts\ArtifactHandling\NAV\Wait-NAVTenantReady.ps1'
    New-Module -Name TenantReadyTest -ScriptBlock {
        param($Path)
        function Get-NAVTenant {
            [CmdletBinding()]
            param($ServerInstance, $Tenant)
            Write-Error 'Connection failed'
        }
        . $Path
    } -ArgumentList $helperPath | Import-Module -Force
}

Describe 'Wait-NAVTenantReady' {
    BeforeEach {
        Mock Start-Sleep {} -ModuleName TenantReadyTest
        Mock Write-Host {} -ModuleName TenantReadyTest
    }

    It 'retries a mounting response and returns when the tenant is ready' {
        $script:attempts = 0
        Mock Get-NAVTenant -ModuleName TenantReadyTest {
            $script:attempts++
            if ($script:attempts -eq 1) {
                throw 'Cannot refresh the tenant state because the tenant is being mounted.'
            } else {
                [pscustomobject]@{ State = 'Operational' }
            }
        }

        { Wait-NAVTenantReady -ServerInstance BC -Retries 3 -RetrySeconds 0 } | Should -Not -Throw
        Should -Invoke Get-NAVTenant -ModuleName TenantReadyTest -Exactly 2
        Should -Invoke Start-Sleep -ModuleName TenantReadyTest -Exactly 1
        Should -Invoke Write-Host -ModuleName TenantReadyTest -ParameterFilter {
            $Object -like '*Tenant is being mounted*'
        } -Exactly 1
    }

    It 'throws the last error after exhausting retries' {
        { Wait-NAVTenantReady -ServerInstance BC -Tenant customer -Retries 2 -RetrySeconds 0 } |
            Should -Throw "*customer*2 attempts*Connection failed*"
        Should -Invoke Start-Sleep -ModuleName TenantReadyTest -Exactly 1
    }

    It 'throws when the tenant never reaches an accepted state' {
        Mock Get-NAVTenant -ModuleName TenantReadyTest { [pscustomobject]@{ State = 'Mounting' } }

        { Wait-NAVTenantReady -ServerInstance BC -Retries 1 -RetrySeconds 0 } |
            Should -Throw '*Tenant state: Mounting*'
        Should -Invoke Start-Sleep -ModuleName TenantReadyTest -Exactly 0
    }

    It 'accepts the mounted state without retrying' {
        Mock Get-NAVTenant -ModuleName TenantReadyTest { [pscustomobject]@{ State = 'Mounted' } }

        { Wait-NAVTenantReady -ServerInstance BC -Retries 1 } | Should -Not -Throw
        Should -Invoke Start-Sleep -ModuleName TenantReadyTest -Exactly 0
    }
}
