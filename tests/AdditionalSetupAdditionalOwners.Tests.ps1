BeforeAll {
    $script:setupScript = Join-Path $PSScriptRoot '..\misc\AdditionalSetupAdditionalOwners.ps1'

    function Wait-NAVTenantReady { [CmdletBinding()] param($ServerInstance, $Tenant, $Retries, $OutputPrefix) }
    function Get-NAVServerUser { [CmdletBinding()] param($ServerInstance, $Tenant, $UserName) }
    function Set-NAVServerUser { [CmdletBinding()] param($ServerInstance, $Tenant, $UserName, $State, $AuthenticationEmail, $Password) }
    function New-NAVServerUser { [CmdletBinding()] param($ServerInstance, $Tenant, $UserName, $AuthenticationEmail, $Password) }
    function Get-NAVServerUserPermissionSet { [CmdletBinding()] param($ServerInstance, $Tenant, $UserName) }
    function New-NAVServerUserPermissionSet { [CmdletBinding()] param($ServerInstance, $Tenant, $UserName, $PermissionSetId) }
    function Invoke-AssignPremiumPlanToUser { [CmdletBinding()] param($Tenant, $BcUser) }
}

Describe 'Additional owner setup' {
    BeforeEach {
        $env:IsBuildContainer = 'false'
        $env:owner = 'person@example.com'
        $env:username = ''
        $env:auth = 'aad'
        $env:enablePremium = 'false'
        $ServerInstance = 'BC'
        $tenantId = 'default'
        $securePassword = ConvertTo-SecureString 'test' -AsPlainText -Force
        $script:bcUsers = @()

        Mock Import-Module {}
        Mock Wait-NAVTenantReady {}
        Mock Get-NAVServerUser { $script:bcUsers }
        Mock Set-NAVServerUser {}
        Mock New-NAVServerUser {}
        Mock Get-NAVServerUserPermissionSet {}
        Mock New-NAVServerUserPermissionSet {}
        Mock Invoke-AssignPremiumPlanToUser {}
    }

    It 'enables the exact email match using its actual BC user name' {
        $script:bcUsers = @(
            [pscustomobject]@{ UserName = 'PERSON'; AuthenticationEmail = 'PERSON@EXAMPLE.COM'; State = 'Disabled' }
        )

        . $script:setupScript

        Should -Invoke Set-NAVServerUser -Exactly 1 -ParameterFilter {
            $UserName -eq 'PERSON' -and $State -eq 'Enabled' -and
            -not $PSBoundParameters.ContainsKey('Password') -and
            -not $PSBoundParameters.ContainsKey('AuthenticationEmail')
        }
        Should -Invoke New-NAVServerUserPermissionSet -Exactly 1 -ParameterFilter {
            $UserName -eq 'PERSON' -and $PermissionSetId -eq 'SUPER'
        }
        Should -Invoke New-NAVServerUser -Exactly 0
    }

    It 'creates a separate user rather than rebind an old tenant user with the same local name' {
        $script:bcUsers = @(
            [pscustomobject]@{ UserName = 'PERSON'; AuthenticationEmail = 'person@old.example'; State = 'Disabled' }
        )

        . $script:setupScript

        Should -Invoke Set-NAVServerUser -Exactly 0
        Should -Invoke New-NAVServerUser -Exactly 1 -ParameterFilter {
            $UserName -eq 'person@example.com' -and $AuthenticationEmail -eq 'person@example.com'
        }
        Should -Invoke New-NAVServerUserPermissionSet -Exactly 1 -ParameterFilter {
            $UserName -eq 'person@example.com'
        }
    }

    It 'checks permissions for an already enabled email match' {
        $script:bcUsers = @(
            [pscustomobject]@{ UserName = 'PERSON'; AuthenticationEmail = 'person@example.com'; State = 'Enabled' }
        )
        Mock Get-NAVServerUserPermissionSet { [pscustomobject]@{ PermissionSetID = 'SUPER' } }

        . $script:setupScript

        Should -Invoke Get-NAVServerUserPermissionSet -Exactly 1 -ParameterFilter { $UserName -eq 'PERSON' }
        Should -Invoke New-NAVServerUserPermissionSet -Exactly 0
        Should -Invoke Set-NAVServerUser -Exactly 0
    }

    It 'rejects duplicate authentication emails before changing users' {
        $script:bcUsers = @(
            [pscustomobject]@{ UserName = 'PERSON1'; AuthenticationEmail = 'person@example.com'; State = 'Disabled' }
            [pscustomobject]@{ UserName = 'PERSON2'; AuthenticationEmail = 'person@example.com'; State = 'Enabled' }
        )

        { . $script:setupScript } | Should -Throw '*Multiple Business Central users*'
        Should -Invoke Set-NAVServerUser -Exactly 0
        Should -Invoke New-NAVServerUserPermissionSet -Exactly 0
    }

    It 'rejects a BC user name collision with a different authentication email' {
        $script:bcUsers = @(
            [pscustomobject]@{ UserName = 'person@example.com'; AuthenticationEmail = 'person@old.example'; State = 'Disabled' }
        )

        { . $script:setupScript } | Should -Throw '*different authentication email*'
        Should -Invoke Set-NAVServerUser -Exactly 0
        Should -Invoke New-NAVServerUser -Exactly 0
    }

    It 'stops before creating a user when the lookup fails' {
        Mock Get-NAVServerUser { Write-Error 'User lookup failed' }

        { . $script:setupScript } | Should -Throw '*User lookup failed*'
        Should -Invoke New-NAVServerUser -Exactly 0
    }

    It 'stops before assigning permissions when enabling fails' {
        $script:bcUsers = @(
            [pscustomobject]@{ UserName = 'PERSON'; AuthenticationEmail = 'person@example.com'; State = 'Disabled' }
        )
        Mock Set-NAVServerUser { Write-Error 'Enable failed' }

        { . $script:setupScript } | Should -Throw '*Enable failed*'
        Should -Invoke Get-NAVServerUserPermissionSet -Exactly 0
        Should -Invoke New-NAVServerUserPermissionSet -Exactly 0
    }

    It 'stops before assigning permissions when the permission lookup fails' {
        $script:bcUsers = @(
            [pscustomobject]@{ UserName = 'PERSON'; AuthenticationEmail = 'person@example.com'; State = 'Enabled' }
        )
        Mock Get-NAVServerUserPermissionSet { Write-Error 'Permission lookup failed' }

        { . $script:setupScript } | Should -Throw '*Permission lookup failed*'
        Should -Invoke New-NAVServerUserPermissionSet -Exactly 0
    }

    It 'assigns the premium plan to the newly created user, not the old tenant user' {
        $env:enablePremium = 'true'
        $script:bcUsers = @(
            [pscustomobject]@{ UserName = 'PERSON'; AuthenticationEmail = 'person@old.example'; State = 'Disabled' }
        )
        Mock Get-NAVServerUser {
            if ($UserName) {
                [pscustomobject]@{ UserName = 'person@example.com'; UserSecurityId = 'new-user' }
            } else {
                $script:bcUsers
            }
        }

        . $script:setupScript

        Should -Invoke Invoke-AssignPremiumPlanToUser -Exactly 1 -ParameterFilter {
            $BcUser.UserSecurityId -eq 'new-user'
        }
    }

    It 'preserves password authentication for a disabled existing user' {
        $env:auth = 'NavUserPassword'
        $script:bcUsers = @(
            [pscustomobject]@{ UserName = 'PERSON'; AuthenticationEmail = ''; State = 'Disabled' }
        )

        . $script:setupScript

        Should -Invoke Set-NAVServerUser -Exactly 1 -ParameterFilter {
            $UserName -eq 'PERSON' -and $null -ne $Password -and $AuthenticationEmail -eq 'person@example.com'
        }
        Should -Invoke New-NAVServerUserPermissionSet -Exactly 1 -ParameterFilter { $UserName -eq 'PERSON' }
    }
}
