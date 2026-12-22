Write-Host "Handling multiple owners"

if ($env:IsBuildContainer -eq "true") {
    Write-Host "Running in a build container, skipping."
    return
}

if ($env:owner -eq $null -or $env:owner -eq "") {
    Write-Host "No owners found in env variable, skipping."
    return
}

Import-Module "C:\run\my\AssignPremiumPlanToUser.psm1" -ErrorAction Stop

$navuserpasswordAuth = $true
if ($env:auth -ieq "aad") {
    $navuserpasswordAuth = $false
}

$PermissionSet = "SUPER"

$accounts = @($env:owner.Split(","))
if (-not [string]::IsNullOrEmpty($env:username) -and $env:username -notin $accounts) {
    $accounts += $env:username
}

Wait-NAVTenantReady -ServerInstance $ServerInstance -Tenant $tenantId -Retries 60 -OutputPrefix "  " -ErrorAction Stop


foreach ($account in $accounts) {
    if (-not $navuserpasswordAuth -and $account -notlike "*@*") {
        Write-Host "  Skipping account '$account', not valid for AAD auth."
        continue
    }
    Write-Host "  Processing account: $account"
    $shortenedAccount = $account.Split("@")[0]
    $userNameToSet = $account
    if ($navuserpasswordAuth) {
        $userNameToSet = $shortenedAccount
    }

    $users = @(Get-NAVServerUser -ServerInstance $ServerInstance -tenant $tenantId -ErrorAction Stop)
    if ($navuserpasswordAuth) {
        $matchingUsers = @($users | Where-Object { $_.UserName -ieq $shortenedAccount -or $_.UserName -like "$($shortenedAccount)@*" })
    } else {
        $matchingUsers = @($users | Where-Object { $_.AuthenticationEmail -ieq $account })
    }
    if ($matchingUsers.Count -gt 1) {
        Write-Error "Multiple Business Central users match account '$account'. Resolve the ambiguity before continuing." -ErrorAction Stop
    }
    $BcUser = $matchingUsers | Select-Object -First 1
    $wasAlreadyEnabled = $false
    if ($BcUser) {
        $userNameToSet = $BcUser.UserName
        if ([string]::IsNullOrWhiteSpace($userNameToSet)) {
            Write-Error "The Business Central user matching '$account' has no user name." -ErrorAction Stop
        }
        if ($BcUser.State -eq "Disabled") {
            '  User {0} already exists in the database, but is disabled.' -f $userNameToSet | Write-Host

            $setUserArgs = @{
                ServerInstance = $ServerInstance
                UserName = $userNameToSet
                State = "Enabled"
                Tenant = $tenantId
            }
            if ($navuserpasswordAuth) {
                $setUserArgs.AuthenticationEmail = $account
                $setUserArgs.Password = $securePassword
            }
            Set-NAVServerUser @setUserArgs -ErrorAction Stop
        } else {
            '  User {0} already exists in the database and is enabled.' -f $userNameToSet | Write-Host
            $wasAlreadyEnabled = $true
            if ($navuserpasswordAuth) {
                continue
            }
        }
    } else {
        if (-not $navuserpasswordAuth -and @($users | Where-Object { $_.UserName -ieq $userNameToSet }).Count -gt 0) {
            Write-Error "Business Central user '$userNameToSet' exists with a different authentication email. Resolve the identity conflict before continuing." -ErrorAction Stop
        }
        if ($navuserpasswordAuth) {
            New-NavServerUser `
                -ServerInstance $ServerInstance `
                -UserName $userNameToSet `
                -tenant $tenantId `
                -password $securePassword `
                -ErrorAction Stop
        } else {
            New-NavServerUser `
                -ServerInstance $ServerInstance `
                -UserName $userNameToSet `
                -tenant $tenantId `
                -AuthenticationEmail $account `
                -ErrorAction Stop
        }
    }

    # Set user permission set
    $PermissionSetIDs = (Get-NAVServerUserPermissionSet `
                        -UserName $userNameToSet `
                        -tenant $tenantId `
                        -ServerInstance $ServerInstance `
                        -ErrorAction Stop).PermissionSetID
    if ($PermissionSet -in $PermissionSetIDs) {
        '  User {0} already has the PermissionSet {1}.' -f $userNameToSet, $PermissionSet | Write-Host
    } else {
        New-NavServerUserPermissionSet `
            -ServerInstance  $ServerInstance `
            -UserName $userNameToSet `
            -tenant $tenantId `
            -PermissionSetId $PermissionSet `
            -ErrorAction Stop
    }
    if (-not $wasAlreadyEnabled -and -not [string]::IsNullOrEmpty($env:enablePremium) -and $($env:enablePremium).ToLower() -eq "true") {
        if(-not $BcUser){
            $BcUser = Get-NAVServerUser -ServerInstance $ServerInstance -tenant $tenantId -UserName $userNameToSet -ErrorAction Stop
            if (-not $BcUser) {
                Write-Error "Could not retrieve newly created Business Central user '$userNameToSet'." -ErrorAction Stop
            }
        }
        Invoke-AssignPremiumPlanToUser -Tenant $tenantId -BcUser $BcUser
    }
}