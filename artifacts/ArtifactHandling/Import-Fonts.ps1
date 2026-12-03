function Import-Fonts {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $false)]
        [string[]]$Path = @("c:/fonts"),
        [Parameter(Mandatory = $true)]
        [string]$NavServiceName,
        [string]$ServerInstance = "NAV",
        [Parameter(Mandatory = $false)]
        [string]$Tenant = "default",
        [Parameter(Mandatory = $false)]
        [System.Object]$telemetryClient = $null
    )
    
    begin {
        if (! $telemetryClient) {
            $telemetryClient = Get-TelemetryClient -ErrorAction SilentlyContinue
        }

        $importFiles = $false
        $started = Get-Date -Format "o"
    }
    
    process {

        function Import-Font {
            [CmdletBinding()]
            param ([string]$Path)
            #*******************************************************************
            #  Load C# code
            #*******************************************************************
            $fontCSharpCode = @'
using System;
using System.Collections.Generic;
using System.Text;
using System.IO;
using System.Runtime.InteropServices;
namespace FontResource
{
    public class AddRemoveFonts
    {
        [DllImport("gdi32.dll")]
        static extern int AddFontResource(string lpFilename);
        public static int AddFont(string fontFilePath) {
            try 
            {
                return AddFontResource(fontFilePath);
            }
            catch
            {
                return 0;
            }
        }
    }
}
'@

            Add-Type $fontCSharpCode
                    
            # Create hashtable containing valid font file extensions and text to append to Registry entry name.
            $hashFontFileTypes = @{}
            $hashFontFileTypes.Add(".fon", "")
            $hashFontFileTypes.Add(".fnt", "")
            $hashFontFileTypes.Add(".ttf", " (TrueType)")
            $hashFontFileTypes.Add(".ttc", " (TrueType)")
            $hashFontFileTypes.Add(".otf", " (OpenType)")
            $fontRegistryPath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts"
        
            $fileDir = split-path $Path
            $fileName = split-path $Path -leaf
            $fileExt = (Get-Item $Path).extension
            $fileBaseName = $fileName -replace ($fileExt , "")
            
            $shell = new-object -com shell.application
            $myFolder = $shell.Namespace($fileDir)
            $fileobj = $myFolder.Items().Item($fileName)
            $fontName = $myFolder.GetDetailsOf($fileobj, 21)
            
            if ($fontName -eq "") { $fontName = $fileBaseName }
            
            $retVal = [FontResource.AddRemoveFonts]::AddFont($Path)
            
            if ($retVal -eq 0) {
                throw "Font '$Path' installation failed"
            }
            else {
                Write-Host -ForegroundColor Green "Font `'$($Path)`' installed successfully"
                Set-ItemProperty -path "$($fontRegistryPath)" -name "$($fontName)$($hashFontFileTypes.item($fileExt))" -value "$($fileName)" -type STRING
            }
        }

        # Initialize, if files / folder are/is present
        $fontFileExtensions = Get-FontFileExtensions
        $fontFiles = @(Get-ChildItem -LiteralPath $Path -Recurse -File -ErrorAction $ErrorActionPreference |
            Where-Object { $_.Extension -in $fontFileExtensions })
        if (-not $fontFiles) { return }
        if (! $importFiles) {
            $importFiles = $true
            Add-ArtifactsLog -message "Import Object Files"
        }

        $fontsFolderPath = "C:\Windows\Fonts"
        $ExistingFonts = @(Get-ChildItem -LiteralPath $fontsFolderPath | % { $_.Name })
        
        $fontFiles | % {
            if (! $ExistingFonts.Contains($_.Name)) {
                
                $properties = @{"path" = $Path; "Font" = $_.Name; "FontPath" = $_.FullName; }

                try {
                    $WindowsFontPath = Join-Path "c:\Windows\Fonts" $_.Name
                    $fullName = $_.FullName
                
                    # Copy font to destination
                    Copy-item -LiteralPath $fullName -Destination $WindowsFontPath -ErrorAction Stop
    
                    # Import the font
                    Import-Font $WindowsFontPath -ErrorAction SilentlyContinue -ErrorVariable err -WarningVariable warn -InformationVariable info

                    $err = @($err | Remove-PowerShellFlowControlErrors)
                    $info | foreach { Add-ArtifactsLog -kind Font -message "$_" -severity Info  -data $properties }
                    $warn | foreach { Add-ArtifactsLog -kind Font -message "$_" -severity Warn  -data $properties }
                    $err  | foreach { Add-ArtifactsLog -kind Font -message "$_" -severity Error -data $properties }
                    $success = ! $err
                    if ($err) { throw $err[0] }
                    if ($success) { Add-ArtifactsLog -kind Font -message "Import Font ... successful" -data $properties -success success }
                }
                catch {
                    Add-ArtifactsLog -kind Font -message "Import FONT FAILED:$([System.Environment]::NewLine)  $($_.Exception.Message)" -data $properties -severity Error -success fail
                    Invoke-LogError -exception $_.Exception -telemetryClient $telemetryClient -properties $properties -operation "Import Font Artifact"
                    $PSCmdlet.WriteError($_)
                }
                Invoke-LogOperation -name "Import Font" -started $started -properties $properties -telemetryClient $telemetryClient -success $success
                Add-ArtifactsLog -message " "
            }
        }

    }
    
    end {
        if ($importFiles) {
            Write-Host "Restart NAV service"
            Restart-Service -Name $NavServiceName
            Wait-NAVTenantReady -ServerInstance $ServerInstance -Tenant $Tenant -OutputPrefix " - "
            Add-ArtifactsLog "Import Fonts done. (Duration: $(New-TimeSpan -start $started -end (Get-Date)))"
        }
    }
}
Export-ModuleMember -Function Import-Fonts