BeforeAll {
    $script:asyncExecPath = Join-Path $PSScriptRoot '../base/AsyncExec.ps1'
    $script:readContent = Get-Command Get-Content -CommandType Cmdlet
}

Describe 'AsyncExec status snapshots' {
    BeforeEach {
        $script:jobId = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        Set-Content -LiteralPath "$script:jobId.lock" -Value 'InProgress'
        Set-Content -LiteralPath "$script:jobId.log" -Value 'first stdout'
        Set-Content -LiteralPath "$script:jobId.err.log" -Value ''
        $global:asyncExecSnapshotTest = @{
            ReadContent = $script:readContent
            JobId = $script:jobId
            CompleteAfterRead = $true
        }
    }

    AfterAll {
        Remove-Variable -Name asyncExecSnapshotTest -Scope Global
    }

    It 'keeps the response nonterminal when the job finishes after the <LogSuffix> snapshot' -ForEach @(
        @{ LogSuffix = '.log' }
        @{ LogSuffix = '.err.log' }
    ) {
        $global:asyncExecSnapshotTest.TriggerPath = "$script:jobId$LogSuffix"
        Mock Get-Content {
            param($Path, $Raw)
            $state = $global:asyncExecSnapshotTest
            $snapshot = & $state.ReadContent -Path $Path -Raw:$Raw
            if ($state.CompleteAfterRead -and $Path -eq $state.TriggerPath) {
                $state.CompleteAfterRead = $false
                Add-Content -LiteralPath "$($state.JobId).log" -Value 'remaining stdout'
                Add-Content -LiteralPath "$($state.JobId).err.log" -Value 'final stderr'
                Set-Content -LiteralPath "$($state.JobId).lock" -Value 'CompletedWithError'
            }
            $snapshot
        }

        $first = & $script:asyncExecPath -Id $script:jobId -OnlyGetStatus | ConvertFrom-Json
        $second = & $script:asyncExecPath -Id $script:jobId -OnlyGetStatus | ConvertFrom-Json

        $first.state.Trim() | Should -Be 'InProgress'
        $first.stdOut | Should -Match 'first stdout'
        $first.stdOut | Should -Not -Match 'remaining stdout'
        $second.state.Trim() | Should -Be 'CompletedWithError'
        $second.stdOut | Should -Match 'remaining stdout'
        $second.stdErr | Should -Match 'final stderr'
    }
}
