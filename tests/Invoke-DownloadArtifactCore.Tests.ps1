BeforeAll {
    . (Join-Path $PSScriptRoot '../artifacts/ArtifactHandling/Invoke-DownloadArtifactCore.ps1')
    . (Join-Path $PSScriptRoot '../artifacts/ArtifactHandling/Get-FontFileExtensions.ps1')

    function Get-SafeArtifactUri { param ([string]$Uri) $Uri }
    function New-ArtifactsLogEntry { param ([string]$Message, [string]$Severity, [string]$Success) }
    function New-RequestTelemetry { param ([string]$Name, [datetime]$StartTime, [hashtable]$Properties, [bool]$Success) }
    function New-ExceptionTelemetry { param ($Exception, [hashtable]$Properties) }
}

Describe 'Invoke-DownloadArtifactCore local wildcard artifacts' {
    BeforeEach {
        $share = Join-Path $TestDrive "share-$([guid]::NewGuid())"
        $destination = Join-Path $TestDrive "apps-$([guid]::NewGuid())"
        $null = New-Item -ItemType Directory -Path $share, $destination -Force
    }

    It 'copies every file matched by a wildcard source path' {
        Set-Content -LiteralPath (Join-Path $share 'First App.app') -Value 'first'
        Set-Content -LiteralPath (Join-Path $share 'Second App.app') -Value 'second'
        Set-Content -LiteralPath (Join-Path $share 'readme.txt') -Value 'ignored'

        [PSCustomObject]@{ name = 'Local'; url = (Join-Path $share '*.app'); target = 'app' } |
            Invoke-DownloadArtifactCore -destination $destination -SkipServiceRestartCheck -ThrowOnError

        @(Get-ChildItem -LiteralPath $destination -Recurse -File | ForEach-Object Name | Sort-Object) |
            Should -Be @('First App.app', 'Second App.app')
    }

    It 'expands a local archive given by a wildcard source path' {
        $content = Join-Path $TestDrive "zip-content-$([guid]::NewGuid())"
        $null = New-Item -ItemType Directory -Path $content
        Set-Content -LiteralPath (Join-Path $content 'Zipped App.app') -Value 'zipped'
        Compress-Archive -Path (Join-Path $content '*') -DestinationPath (Join-Path $share 'artifact.zip')

        [PSCustomObject]@{ name = 'Local'; url = (Join-Path $share '*.zip'); target = 'app' } |
            Invoke-DownloadArtifactCore -destination $destination -SkipServiceRestartCheck -ThrowOnError

        @(Get-ChildItem -LiteralPath $destination -Recurse -File | ForEach-Object Name) |
            Should -Be @('Zipped App.app')
    }
}
