
function Wait-NAVTenantReady {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$ServerInstance,
        [string]$Tenant = "default",
        [ValidateRange(1, [int]::MaxValue)]
        [int]$Retries = 30,
        [ValidateRange(0, [int]::MaxValue)]
        [int]$RetrySeconds = 10,
        [string]$OutputPrefix = ""
    )

    Write-Host "${OutputPrefix}Wait for Tenant to be operational"
    $lastObservation = "No tenant state received"
    for ($i = 1; $i -le $Retries; $i++) {
        try {
            $TenantState = (Get-NavTenant -ServerInstance $ServerInstance -Tenant $Tenant -ErrorAction Stop).State
            if (($TenantState -eq "Mounted") -or ($TenantState -eq "Operational")) {
                return
            }
            $lastObservation = "Tenant state: $TenantState"
            $message = "Tenant not operational yet ($lastObservation)"
        } catch {
            $lastObservation = $_.Exception.Message
            if ($lastObservation -like '*Cannot refresh the tenant state because the tenant is being mounted*') {
                $message = "Tenant is being mounted"
            } else {
                $message = "Error checking tenant state: $lastObservation"
            }
        }
        if ($i -lt $Retries) {
            Write-Host "${OutputPrefix}- $message (try ${i}/${Retries}), sleeping ${RetrySeconds}s"
            Start-Sleep -Seconds $RetrySeconds
        }
    }
    throw "Tenant '$Tenant' on server instance '$ServerInstance' was not ready after $Retries attempts. Last observation: $lastObservation"
}
Export-ModuleMember -Function Wait-NAVTenantReady