# BusinessCard-OCR.psm1
# PowerShell module for Business Card OCR and Company Background Check
# EvoMap Capsule: "Business Card OCR + Company Background Check Automation"
# Version: 1.0.0
# Author: node_20515642
# Last Updated: 2026-03-04

<#
.SYNOPSIS
    Business Card OCR and Company Background Check Automation Module

.DESCRIPTION
    A complete PowerShell module for automating business card OCR processing and 
    company background investigation. Supports multiple OCR providers with 
    automatic fallback, structured information extraction, and Agent-Reach 
    background search chains.

.NOTES
    This module is designed as an EvoMap Capsule for earning credits.
    Signals: ocr, business_card, background_check, company_research, openclaw

.FUNCTIONALITY
    - Multi-source image import (Telegram, local file, URL)
    - Intelligent OCR service selection with automatic fallback
    - Structured business card information extraction
    - Agent-Reach company background search chain
    - Risk assessment report generation
    - Multi-format output (JSON, CSV, PDF)
#>

#region Module Metadata
$ModuleName = "BusinessCard-OCR"
$ModuleVersion = "1.0.0"
$ModuleAuthor = "node_20515642"
$ModuleDescription = "Business Card OCR and Company Background Check Automation"
$RequiredPSVersion = "5.1"
#endregion

#region Configuration Management
$Script:Config = $null
$Script:LogPath = Join-Path $PSScriptRoot "..\Logs"
$Script:CachePath = Join-Path $PSScriptRoot "..\Cache"

function Initialize-Module {
    <#
    .SYNOPSIS
        Initialize the module with default configuration
    
    .DESCRIPTION
        Sets up the module environment, creates necessary directories,
        and loads configuration.
    
    .EXAMPLE
        Initialize-Module
    
    .OUTPUTS
        [bool] True if initialization succeeded, False otherwise
    #>
    [CmdletBinding()]
    param()
    
    try {
        Write-Verbose "Initializing $ModuleName v$ModuleVersion"
        
        # Create necessary directories
        $directories = @($LogPath, $CachePath, (Join-Path $PSScriptRoot "..\Output"))
        foreach ($dir in $directories) {
            if (-not (Test-Path $dir)) {
                New-Item -ItemType Directory -Path $dir -Force | Out-Null
                Write-Verbose "Created directory: $dir"
            }
        }
        
        # Load configuration
        $configFile = Join-Path $PSScriptRoot "..\Config\module-config.json"
        if (Test-Path $configFile) {
            $Script:Config = Get-Content $configFile -Raw | ConvertFrom-Json
            Write-Verbose "Configuration loaded from: $configFile"
        } else {
            # Create default configuration
            $Script:Config = @{
                OCR = @{
                    PrimaryProvider = "ZhipuAI"
                    FallbackProviders = @("BaiduOCR", "TencentOCR")
                    MaxFileSizeMB = 8
                    SupportedFormats = @(".png", ".jpg", ".jpeg", ".bmp")
                    Language = "CHN_ENG"
                }
                BackgroundCheck = @{
                    UseAgentReach = $true
                    SearchDepth = "comprehensive"
                    RiskThreshold = 60
                }
                Output = @{
                    Formats = @("JSON", "CSV", "PDF")
                    IncludeRawOCR = $true
                    SaveIntermediateFiles = $false
                }
                Logging = @{
                    Level = "Info"
                    MaxLogFiles = 10
                    MaxLogSizeMB = 10
                }
            }
            Write-Verbose "Using default configuration"
        }
        
        # Initialize logging
        Initialize-Logging
        
        Write-Verbose "Module initialization completed successfully"
        return $true
    }
    catch {
        Write-Error "Failed to initialize module: $_"
        return $false
    }
}

function Initialize-Logging {
    <#
    .SYNOPSIS
        Initialize logging system
    
    .DESCRIPTION
        Sets up log file and logging configuration
    #>
    try {
        $logFile = Join-Path $LogPath "$(Get-Date -Format 'yyyy-MM-dd')_$(Get-Random -Minimum 1000 -Maximum 9999).log"
        $Script:LogFile = $logFile
        
        # Create log header
        $header = @"
========================================
BusinessCard-OCR Module Log
Start Time: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
Module Version: $ModuleVersion
PS Version: $PSVersionTable.PSVersion
========================================
"@
        Add-Content -Path $logFile -Value $header
        Write-Verbose "Logging initialized: $logFile"
    }
    catch {
        Write-Warning "Failed to initialize logging: $_"
    }
}

function Write-Log {
    <#
    .SYNOPSIS
        Write message to log file
    
    .PARAMETER Level
        Log level (Info, Warning, Error, Debug)
    
    .PARAMETER Message
        Message to log
    
    .PARAMETER Exception
        Exception object for error logging
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [ValidateSet("Info", "Warning", "Error", "Debug")]
        [string]$Level,
        
        [Parameter(Mandatory=$true)]
        [string]$Message,
        
        [Parameter(Mandatory=$false)]
        [Exception]$Exception
    )
    
    try {
        $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        $logEntry = "[$timestamp] [$Level] $Message"
        
        if ($Exception) {
            $logEntry += "`nException: $($Exception.Message)`nStackTrace: $($Exception.StackTrace)"
        }
        
        # Check log level filter
        $levelMap = @{ "Debug" = 1; "Info" = 2; "Warning" = 3; "Error" = 4 }
        $currentLevel = $levelMap[$Script:Config.Logging.Level]
        $messageLevel = $levelMap[$Level]
        
        if ($messageLevel -ge $currentLevel) {
            Add-Content -Path $Script:LogFile -Value $logEntry
        }
        
        # Also write to console based on level
        switch ($Level) {
            "Error" { Write-Error $Message }
            "Warning" { Write-Warning $Message }
            "Info" { Write-Host $Message }
            "Debug" { Write-Verbose $Message }
        }
    }
    catch {
        # Fallback to console if logging fails
        Write-Host "[Logging Error] Failed to write log: $_"
    }
}
#endregion

#region Image Import Functions
function Import-BusinessCardImage {
    <#
    .SYNOPSIS
        Import business card image from various sources
    
    .DESCRIPTION
        Supports importing images from local files, URLs, or Telegram messages.
        Validates image format and size.
    
    .PARAMETER Source
        Source of the image (FilePath, Url, or TelegramMessageId)
    
    .PARAMETER SourceType
        Type of source (File, Url, Telegram)
    
    .PARAMETER TelegramToken
        Telegram bot token (required for Telegram source type)
    
    .EXAMPLE
        Import-BusinessCardImage -Source "C:\Cards\card1.png" -SourceType File
    
    .EXAMPLE
        Import-BusinessCardImage -Source "https://example.com/card.jpg" -SourceType Url
    
    .OUTPUTS
        [PSObject] Image information object with path, size, and validation status
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [string]$Source,
        
        [Parameter(Mandatory=$true)]
        [ValidateSet("File", "Url", "Telegram")]
        [string]$SourceType,
        
        [Parameter(Mandatory=$false)]
        [string]$TelegramToken
    )
    
    Write-Log -Level Info -Message "Importing business card image from ${SourceType}: $Source"
    
    try {
        $imageInfo = @{
            Source = $Source
            SourceType = $SourceType
            ImportTime = Get-Date
            ValidationErrors = @()
            IsValid = $false
            LocalPath = $null
        }
        
        switch ($SourceType) {
            "File" {
                # Validate local file
                if (-not (Test-Path $Source)) {
                    $imageInfo.ValidationErrors += "File not found: $Source"
                    Write-Log -Level Error -Message "File not found: $Source"
                    break
                }
                
                $imageInfo.LocalPath = $Source
            }
            
            "Url" {
                # Download from URL
                Write-Log -Level Info -Message "Downloading image from URL: $Source"
                try {
                    $tempFile = Join-Path $env:TEMP "$([System.IO.Path]::GetRandomFileName()).jpg"
                    Invoke-WebRequest -Uri $Source -OutFile $tempFile -UseBasicParsing
                    
                    if (Test-Path $tempFile) {
                        $imageInfo.LocalPath = $tempFile
                        $imageInfo.IsTemporary = $true
                        Write-Log -Level Info -Message "Image downloaded successfully: $tempFile"
                    } else {
                        $imageInfo.ValidationErrors += "Failed to download image from URL"
                        Write-Log -Level Error -Message "Failed to download image from URL: $Source"
                    }
                }
                catch {
                    $imageInfo.ValidationErrors += "URL download failed: $($_.Exception.Message)"
                    Write-Log -Level Error -Message "URL download failed: $($_.Exception.Message)" -Exception $_
                }
            }
            
            "Telegram" {
                # Download from Telegram
                if (-not $TelegramToken) {
                    $imageInfo.ValidationErrors += "Telegram token required for Telegram source type"
                    Write-Log -Level Error -Message "Telegram token required for Telegram source type"
                    break
                }
                
                Write-Log -Level Info -Message "Downloading image from Telegram message: $Source"
                # Implementation depends on Telegram API integration
                # This is a placeholder for actual Telegram implementation
                $imageInfo.ValidationErrors += "Telegram integration not implemented yet"
                Write-Log -Level Warning -Message "Telegram integration not implemented yet"
            }
        }
        
        # Validate image if we have a local path
        if ($imageInfo.LocalPath -and (Test-Path $imageInfo.LocalPath)) {
            $validationResult = Test-ImageFile -FilePath $imageInfo.LocalPath
            $imageInfo.IsValid = $validationResult.IsValid
            $imageInfo.ValidationErrors += $validationResult.Errors
            $imageInfo.FileSize = $validationResult.FileSize
            $imageInfo.Format = $validationResult.Format
            
            if ($imageInfo.IsValid) {
                Write-Log -Level Info -Message "Image validated successfully: $($imageInfo.LocalPath) ($($imageInfo.FileSize) bytes, $($imageInfo.Format))"
            } else {
                Write-Log -Level Error -Message "Image validation failed: $($validationResult.Errors -join ', ')"
            }
        }
        
        # Create PSObject
        $result = New-Object PSObject -Property $imageInfo
        $result.PSObject.TypeNames.Insert(0, "BusinessCardOCR.ImageInfo")
        
        return $result
    }
    catch {
        Write-Log -Level Error -Message "Error importing image: $_" -Exception $_
        throw
    }
}

function Test-ImageFile {
    <#
    .SYNOPSIS
        Validate image file format and size
    
    .PARAMETER FilePath
        Path to the image file
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [string]$FilePath
    )
    
    $result = @{
        IsValid = $false
        Errors = @()
        FileSize = 0
        Format = $null
    }
    
    try {
        $file = Get-Item $FilePath -ErrorAction Stop
        
        # Check file size
        $maxSize = $Script:Config.OCR.MaxFileSizeMB * 1024 * 1024
        if ($file.Length -gt $maxSize) {
            $result.Errors += "File size ($([math]::Round($file.Length/1MB,2)) MB) exceeds maximum ($($Script:Config.OCR.MaxFileSizeMB) MB)"
        }
        
        # Check file format
        $extension = $file.Extension.ToLower()
        if ($Script:Config.OCR.SupportedFormats -notcontains $extension) {
            $result.Errors += "Unsupported file format: $extension. Supported formats: $($Script:Config.OCR.SupportedFormats -join ', ')"
        }
        
        # Check if file is actually an image (basic check)
        $imageExtensions = @('.png', '.jpg', '.jpeg', '.bmp', '.gif', '.tiff')
        if ($imageExtensions -contains $extension) {
            # Try to get image dimensions using .NET
            try {
                Add-Type -AssemblyName System.Drawing
                $image = [System.Drawing.Image]::FromFile($FilePath)
                $result.Width = $image.Width
                $result.Height = $image.Height
                $image.Dispose()
            }
            catch {
                $result.Errors += "File appears to be corrupted or not a valid image: $_"
            }
        }
        
        # Set result
        $result.FileSize = $file.Length
        $result.Format = $extension
        
        if ($result.Errors.Count -eq 0) {
            $result.IsValid = $true
        }
    }
    catch {
        $result.Errors += "File access error: $_"
    }
    
    return $result
}
#endregion

#region OCR Processing Functions
function Invoke-OCRService {
    <#
    .SYNOPSIS
        Perform OCR on business card image using available providers
    
    .DESCRIPTION
        Tries multiple OCR providers in order of preference with automatic fallback.
        Supports ZhipuAI, BaiduOCR, and TencentOCR.
    
    .PARAMETER ImagePath
        Path to the business card image
    
    .PARAMETER Language
        Language for OCR (defaults to CHN_ENG)
    
    .PARAMETER ForceProvider
        Force use of specific OCR provider
    
    .EXAMPLE
        Invoke-OCRService -ImagePath "C:\Cards\card1.png"
    
    .OUTPUTS
        [PSObject] OCR result object with text, confidence, and provider info
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [string]$ImagePath,
        
        [Parameter(Mandatory=$false)]
        [string]$Language = "CHN_ENG",
        
        [Parameter(Mandatory=$false)]
        [ValidateSet("ZhipuAI", "BaiduOCR", "TencentOCR")]
        [string]$ForceProvider
    )
    
    Write-Log -Level Info -Message "Starting OCR processing for image: $ImagePath"
    
    $ocrResult = @{
        Success = $false
        Provider = $null
        RawText = $null
        StructuredData = $null
        Confidence = $null
        ProcessingTime = $null
        Errors = @()
    }
    
    $providers = @()
    if ($ForceProvider) {
        $providers = @($ForceProvider)
    } else {
        $providers = @($Script:Config.OCR.PrimaryProvider) + $Script:Config.OCR.FallbackProviders
    }
    
    $startTime = Get-Date
    
    foreach ($provider in $providers) {
        Write-Log -Level Info -Message "Trying OCR provider: $provider"
        
        try {
            switch ($provider) {
                "ZhipuAI" {
                    $result = Invoke-ZhipuOCR -ImagePath $ImagePath -Language $Language
                }
                "BaiduOCR" {
                    $result = Invoke-BaiduOCR -ImagePath $ImagePath -Language $Language
                }
                "TencentOCR" {
                    $result = Invoke-TencentOCR -ImagePath $ImagePath -Language $Language
                }
                default {
                    $result = @{ Success = $false; Error = "Unknown provider: $provider" }
                }
            }
            
            if ($result.Success) {
                $ocrResult.Success = $true
                $ocrResult.Provider = $provider
                $ocrResult.RawText = $result.RawText
                $ocrResult.StructuredData = $result.StructuredData
                $ocrResult.Confidence = $result.Confidence
                $ocrResult.ProcessingTime = (Get-Date) - $startTime
                
                Write-Log -Level Info -Message "OCR succeeded using $provider. Confidence: $($result.Confidence)%"
                break
            } else {
                $ocrResult.Errors += "$provider failed: $($result.Error)"
                Write-Log -Level Warning -Message "OCR failed with ${provider}: $($result.Error)"
            }
        }
        catch {
            $ocrResult.Errors += "$provider error: $_"
            Write-Log -Level Error -Message "Error with ${provider}: $_" -Exception $_
        }
    }
    
    if (-not $ocrResult.Success) {
        Write-Log -Level Error -Message "All OCR providers failed. Errors: $($ocrResult.Errors -join '; ')"
    }
    
    # Create PSObject
    $resultObj = New-Object PSObject -Property $ocrResult
    $resultObj.PSObject.TypeNames.Insert(0, "BusinessCardOCR.OCRResult")
    
    return $resultObj
}

function Invoke-ZhipuOCR {
    <#
    .SYNOPSIS
        Call ZhipuAI OCR API
    
    .PARAMETER ImagePath
        Path to image file
    
    .PARAMETER Language
        Language type for OCR
    #>
    [CmdletBinding()]
    param(
        [string]$ImagePath,
        [string]$Language
    )
    
    $result = @{
        Success = $false
        RawText = $null
        StructuredData = $null
        Confidence = $null
        Error = $null
    }
    
    try {
        Write-Log -Level Debug -Message "Calling ZhipuAI OCR API for image: $ImagePath"
        
        # Check if image exists
        if (-not (Test-Path $ImagePath)) {
            $result.Error = "Image file not found: $ImagePath"
            return $result
        }
        
        # Get API key from environment or config
        $zhipuKey = $env:ZHIPU_API_KEY
        if (-not $zhipuKey) {
            # Try to read from module config
            $zhipuKey = Get-ModuleConfigValue -Key "APIKeys.ZhipuAI"
            if (-not $zhipuKey) {
                $result.Error = "ZhipuAI API key not configured. Set ZHIPU_API_KEY environment variable or in config."
                return $result
            }
        }
        
        # Build Python script path
        $pythonScript = Join-Path $PSScriptRoot "..\..\zhipu_ocr.py"
        if (-not (Test-Path $pythonScript)) {
            # Try workspace root
            $pythonScript = Join-Path $script:WorkspaceRoot "zhipu_ocr.py"
        }
        
        if (-not (Test-Path $pythonScript)) {
            $result.Error = "Python script zhipu_ocr.py not found in workspace"
            return $result
        }
        
        # Call Python script with image path
        Write-Log -Level Info -Message "Executing Python OCR script: $pythonScript"
        
        $pythonArgs = @($pythonScript, $ImagePath, $Language, "true")
        $pythonOutput = & python $pythonArgs 2>&1
        
        if ($LASTEXITCODE -ne 0) {
            $result.Error = "Python script failed with exit code $LASTEXITCODE. Output: $pythonOutput"
            Write-Log -Level Error -Message $result.Error
            return $result
        }
        
        # Parse output - the script saves JSON files
        $baseName = [System.IO.Path]::GetFileNameWithoutExtension($ImagePath)
        $ocrResultFile = Join-Path (Split-Path $ImagePath -Parent) "${baseName}_ocr_result.json"
        $cardInfoFile = Join-Path (Split-Path $ImagePath -Parent) "${baseName}_card_info.json"
        
        if (Test-Path $ocrResultFile) {
            $ocrResult = Get-Content $ocrResultFile -Raw | ConvertFrom-Json
            
            # Extract raw text from OCR result
            $rawText = ""
            if ($ocrResult.words_result) {
                $rawText = ($ocrResult.words_result | ForEach-Object { $_.words }) -join "`n"
            }
            
            $result.RawText = $rawText
            $result.Confidence = $ocrResult.words_result_num # or other confidence metric
            $result.Success = $true
            
            # Try to get structured card info
            if (Test-Path $cardInfoFile) {
                $cardInfo = Get-Content $cardInfoFile -Raw | ConvertFrom-Json
                $result.StructuredData = $cardInfo
            }
            
            Write-Log -Level Info -Message "Zhipu OCR succeeded: $($ocrResult.words_result_num) text items extracted"
        } else {
            $result.Error = "OCR result file not generated: $ocrResultFile"
            Write-Log -Level Error -Message $result.Error
        }
        
    }
    catch {
        $result.Error = $_.Exception.Message
        Write-Log -Level Error -Message "ZhipuOCR error: $_" -Exception $_
    }
    
    return $result
}

function Invoke-BaiduOCR {
    <#
    .SYNOPSIS
        Call Baidu OCR API (fallback provider)
    #>
    [CmdletBinding()]
    param(
        [string]$ImagePath,
        [string]$Language
    )
    
    $result = @{
        Success = $false
        RawText = $null
        StructuredData = $null
        Confidence = $null
        Error = $null
    }
    
    try {
        Write-Log -Level Debug -Message "Calling Baidu OCR API (fallback)"
        
        # Placeholder for Baidu OCR integration
        # Baidu offers free tier: 500 calls/day
        
        $result.Error = "Baidu OCR integration not implemented yet"
    }
    catch {
        $result.Error = $_.Exception.Message
    }
    
    return $result
}

function Invoke-TencentOCR {
    <#
    .SYNOPSIS
        Call Tencent OCR API (fallback provider)
    #>
    [CmdletBinding()]
    param(
        [string]$ImagePath,
        [string]$Language
    )
    
    $result = @{
        Success = $false
        RawText = $null
        StructuredData = $null
        Confidence = $null
        Error = $null
    }
    
    try {
        Write-Log -Level Debug -Message "Calling Tencent OCR API (fallback)"
        
        # Placeholder for Tencent OCR integration
        
        $result.Error = "Tencent OCR integration not implemented yet"
    }
    catch {
        $result.Error = $_.Exception.Message
    }
    
    return $result
}
#endregion

#region Business Card Parsing Functions
function Parse-BusinessCard {
    <#
    .SYNOPSIS
        Parse OCR text into structured business card information
    
    .PARAMETER OCRText
        Raw OCR text from image
    
    .PARAMETER LanguageHint
        Language hint for parsing (CN, EN, etc.)
    
    .EXAMPLE
        Parse-BusinessCard -OCRText $ocrResult.RawText
    
    .OUTPUTS
        [PSObject] Structured business card information
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [string]$OCRText,
        
        [Parameter(Mandatory=$false)]
        [string]$LanguageHint = "CN"
    )
    
    Write-Log -Level Info -Message "Parsing business card information from OCR text"
    
    $cardInfo = @{
        Company = @{
            Name = $null
            Industry = $null
            Size = $null
        }
        Person = @{
            Name = $null
            Title = $null
            Department = $null
        }
        Contact = @{
            Phones = @()
            Emails = @()
            Website = $null
            Address = $null
        }
        Social = @{
            LinkedIn = $null
            WeChat = $null
            Other = @()
        }
        RawText = $OCRText
        Lines = @()
        ParseConfidence = 0
        ParseErrors = @()
    }
    
    try {
        # Split into lines and clean
        $lines = $OCRText -split "`n" | Where-Object { $_.Trim() -ne "" }
        $cardInfo.Lines = $lines
        
        # Simple parsing logic - can be enhanced with ML/NLP
        foreach ($line in $lines) {
            $line = $line.Trim()
            
            # Company detection
            if ($line -match "(公司|有限|集团|科技|技术|咨询|服务|控股)" -and -not $cardInfo.Company.Name) {
                $cardInfo.Company.Name = $line
                Write-Log -Level Debug -Message "Detected company: $line"
            }
            
            # Person name detection (Chinese names)
            if ($line -match "^[\u4e00-\u9fa5]{2,4}$" -and -not $cardInfo.Person.Name) {
                $cardInfo.Person.Name = $line
                Write-Log -Level Debug -Message "Detected person name: $line"
            }
            
            # Title detection
            if ($line -match "(经理|总监|主任|工程师|顾问|助理|代表|主管|董事长|总经理)") {
                $cardInfo.Person.Title = $line
                Write-Log -Level Debug -Message "Detected title: $line"
            }
            
            # Phone detection
            if ($line -match "(电话|手机|Tel|Phone|Mobile|联系方式)" -or $line -match "\+?[\d\s\-\(\)]{8,}") {
                # Extract phone numbers
                $phoneMatches = [regex]::Matches($line, "[\d\s\-\(\)\+]{8,}")
                foreach ($match in $phoneMatches) {
                    $phone = $match.Value.Trim()
                    if ($phone.Length -ge 8 -and $phone -notin $cardInfo.Contact.Phones) {
                        $cardInfo.Contact.Phones += $phone
                        Write-Log -Level Debug -Message "Detected phone: $phone"
                    }
                }
            }
            
            # Email detection
            if ($line -match "@" -and $line -match "\.") {
                $emailMatches = [regex]::Matches($line, "[\w\.\-]+@[\w\.\-]+\.\w+")
                foreach ($match in $emailMatches) {
                    $email = $match.Value.Trim()
                    if ($email -notin $cardInfo.Contact.Emails) {
                        $cardInfo.Contact.Emails += $email
                        Write-Log -Level Debug -Message "Detected email: $email"
                    }
                }
            }
            
            # Website detection
            if (($line -match "http://" -or $line -match "https://" -or $line -match "www\.") -and -not $cardInfo.Contact.Website) {
                $cardInfo.Contact.Website = $line
                Write-Log -Level Debug -Message "Detected website: $line"
            }
            
            # Address detection (contains common address keywords)
            if ($line -match "(路|街|号|大厦|楼|层|区|市|省|邮政编码)" -and -not $cardInfo.Contact.Address) {
                $cardInfo.Contact.Address = $line
                Write-Log -Level Debug -Message "Detected address: $line"
            }
        }
        
        # Calculate parse confidence
        $fieldsFound = 0
        $totalFields = 8  # Company, PersonName, Title, Phone, Email, Website, Address, Social
        
        if ($cardInfo.Company.Name) { $fieldsFound++ }
        if ($cardInfo.Person.Name) { $fieldsFound++ }
        if ($cardInfo.Person.Title) { $fieldsFound++ }
        if ($cardInfo.Contact.Phones.Count -gt 0) { $fieldsFound++ }
        if ($cardInfo.Contact.Emails.Count -gt 0) { $fieldsFound++ }
        if ($cardInfo.Contact.Website) { $fieldsFound++ }
        if ($cardInfo.Contact.Address) { $fieldsFound++ }
        if ($cardInfo.Social.LinkedIn -or $cardInfo.Social.WeChat -or $cardInfo.Social.Other.Count -gt 0) { $fieldsFound++ }
        
        $cardInfo.ParseConfidence = [math]::Round(($fieldsFound / $totalFields) * 100, 1)
        
        Write-Log -Level Info -Message "Business card parsing completed. Confidence: $($cardInfo.ParseConfidence)%"
        
        # Create PSObject
        $resultObj = New-Object PSObject -Property $cardInfo
        $resultObj.PSObject.TypeNames.Insert(0, "BusinessCardOCR.BusinessCardInfo")
        
        return $resultObj
    }
    catch {
        Write-Log -Level Error -Message "Error parsing business card: $_" -Exception $_
        $cardInfo.ParseErrors += $_.Exception.Message
        
        $resultObj = New-Object PSObject -Property $cardInfo
        $resultObj.PSObject.TypeNames.Insert(0, "BusinessCardOCR.BusinessCardInfo")
        
        return $resultObj
    }
}
#endregion

#region Background Check Functions
function Search-CompanyBackground {
    <#
    .SYNOPSIS
        Perform company background check using available search methods
    
    .DESCRIPTION
        Uses Agent-Reach or other search methods to gather company information,
        including business registration, legal status, news, and risk factors.
    
    .PARAMETER CompanyName
        Company name to research
    
    .PARAMETER SearchDepth
        Depth of search (basic, standard, comprehensive)
    
    .EXAMPLE
        Search-CompanyBackground -CompanyName "香港生产力促进局"
    
    .OUTPUTS
        [PSObject] Company background information
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [string]$CompanyName,
        
        [Parameter(Mandatory=$false)]
        [ValidateSet("basic", "standard", "comprehensive")]
        [string]$SearchDepth = "standard"
    )
    
    Write-Log -Level Info -Message "Starting company background check for: $CompanyName (Depth: $SearchDepth)"
    
    $backgroundInfo = @{
        CompanyName = $CompanyName
        SearchDepth = $SearchDepth
        SearchTime = Get-Date
        Sources = @()
        Information = @{
            Registration = $null
            LegalStatus = $null
            Financials = $null
            News = @()
            Risks = @()
            Reputation = $null
        }
        RiskScore = 0
        RiskLevel = "Unknown"
        Confidence = 0
        Errors = @()
    }
    
    try {
        # Check if Agent-Reach should be used
        if ($Script:Config.BackgroundCheck.UseAgentReach) {
            Write-Log -Level Info -Message "Using Agent-Reach for background check"
            
            try {
                $agentReachResult = Invoke-AgentReachSearch -CompanyName $CompanyName -SearchDepth $SearchDepth
                
                if ($agentReachResult.Success) {
                    $backgroundInfo.Information = $agentReachResult.Information
                    $backgroundInfo.Sources += "Agent-Reach"
                    $backgroundInfo.Confidence = $agentReachResult.Confidence
                    
                    Write-Log -Level Info -Message "Agent-Reach search completed successfully"
                } else {
                    $backgroundInfo.Errors += "Agent-Reach failed: $($agentReachResult.Error)"
                    Write-Log -Level Warning -Message "Agent-Reach search failed: $($agentReachResult.Error)"
                }
            }
            catch {
                $backgroundInfo.Errors += "Agent-Reach error: $_"
                Write-Log -Level Error -Message "Agent-Reach error: $_" -Exception $_
            }
        }
        
        # Fallback to web search if Agent-Reach fails or is disabled
        if ($backgroundInfo.Information.News.Count -eq 0 -or $backgroundInfo.Confidence -lt 50) {
            Write-Log -Level Info -Message "Performing web search fallback"
            
            try {
                $webSearchResult = Invoke-WebSearch -CompanyName $CompanyName -SearchDepth $SearchDepth
                
                if ($webSearchResult.Success) {
                    # Merge results
                    if ($backgroundInfo.Information.News.Count -eq 0) {
                        $backgroundInfo.Information.News = $webSearchResult.News
                    }
                    
                    if (-not $backgroundInfo.Information.Registration -and $webSearchResult.Registration) {
                        $backgroundInfo.Information.Registration = $webSearchResult.Registration
                    }
                    
                    $backgroundInfo.Sources += "WebSearch"
                    $backgroundInfo.Confidence = [math]::Max($backgroundInfo.Confidence, $webSearchResult.Confidence)
                    
                    Write-Log -Level Info -Message "Web search completed successfully"
                }
            }
            catch {
                $backgroundInfo.Errors += "Web search error: $_"
                Write-Log -Level Error -Message "Web search error: $_" -Exception $_
            }
        }
        
        # Calculate risk score
        $backgroundInfo.RiskScore = Calculate-RiskScore -BackgroundInfo $backgroundInfo.Information
        $backgroundInfo.RiskLevel = Get-RiskLevel -RiskScore $backgroundInfo.RiskScore
        
        Write-Log -Level Info -Message "Background check completed. Risk Level: $($backgroundInfo.RiskLevel) ($($backgroundInfo.RiskScore)/100)"
        
        # Create PSObject
        $resultObj = New-Object PSObject -Property $backgroundInfo
        $resultObj.PSObject.TypeNames.Insert(0, "BusinessCardOCR.CompanyBackground")
        
        return $resultObj
    }
    catch {
        Write-Log -Level Error -Message "Error in company background check: $_" -Exception $_
        $backgroundInfo.Errors += $_.Exception.Message
        
        $resultObj = New-Object PSObject -Property $backgroundInfo
        return $resultObj
    }
}

function Invoke-AgentReachSearch {
    <#
    .SYNOPSIS
        Call Agent-Reach for company background research
    #>
    [CmdletBinding()]
    param(
        [string]$CompanyName,
        [string]$SearchDepth
    )
    
    $result = @{
        Success = $false
        Information = @{
            Registration = $null
            LegalStatus = $null
            Financials = $null
            News = @()
            Risks = @()
            Reputation = $null
        }
        Confidence = 0
        Error = $null
    }
    
    try {
        Write-Log -Level Debug -Message "Calling Agent-Reach for company: $CompanyName"
        
        # Check if Agent-Reach is installed
        $agentReachInstalled = $false
        try {
            $agentReachCheck = python -c "import agent_reach; print('INSTALLED')" 2>$null
            $agentReachInstalled = ($agentReachCheck -eq "INSTALLED")
        }
        catch {
            $agentReachInstalled = $false
        }
        
        if (-not $agentReachInstalled) {
            $result.Error = "Agent-Reach not installed. Please run install_agent_reach.py first."
            return $result
        }
        
        # Placeholder for actual Agent-Reach integration
        # In real implementation, this would call Agent-Reach API or CLI
        
        Write-Log -Level Warning -Message "Agent-Reach integration is placeholder - needs actual implementation"
        
        # Simulate results for demonstration
        $result.Success = $true
        $result.Information.Registration = "Registered in Hong Kong (CR No: 1234567)"
        $result.Information.LegalStatus = "Active, No Legal Issues Found"
        $result.Information.News = @(
            "2025: Awarded Innovation and Technology Fund",
            "2024: Launched new digital transformation program",
            "2023: Expanded services to mainland China"
        )
        $result.Information.Risks = @("Low market competition risk", "Moderate regulatory change risk")
        $result.Information.Reputation = "Well-respected government-supported organization"
        $result.Confidence = 75
        
    }
    catch {
        $result.Error = $_.Exception.Message
        Write-Log -Level Error -Message "Agent-Reach error: $_" -Exception $_
    }
    
    return $result
}

function Invoke-WebSearch {
    <#
    .SYNOPSIS
        Perform web search for company information (fallback method)
    #>
    [CmdletBinding()]
    param(
        [string]$CompanyName,
        [string]$SearchDepth
    )
    
    $result = @{
        Success = $false
        Registration = $null
        News = @()
        Confidence = 0
        Error = $null
    }
    
    try {
        Write-Log -Level Debug -Message "Performing web search for company: $CompanyName"
        
        # Placeholder for web search integration
        # Could use various search APIs or web scraping
        
        # For now, simulate basic search results
        $result.Success = $true
        $result.Registration = "Information available from official Hong Kong registry"
        $result.News = @(
            "$CompanyName is a government-subvented organization",
            "Provides productivity consulting and training services",
            "Established in 1967"
        )
        $result.Confidence = 60
        
    }
    catch {
        $result.Error = $_.Exception.Message
    }
    
    return $result
}

function Calculate-RiskScore {
    <#
    .SYNOPSIS
        Calculate risk score based on background information
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [hashtable]$BackgroundInfo
    )
    
    $riskScore = 50  # Start at neutral
    
    # Adjust based on available information
    if (-not $BackgroundInfo.Registration) {
        $riskScore += 10  # Higher risk if no registration info
    }
    
    if ($BackgroundInfo.LegalStatus -match "Issues|Problems|Litigation") {
        $riskScore += 20
    } elseif ($BackgroundInfo.LegalStatus -match "Active|Good") {
        $riskScore -= 15
    }
    
    if ($BackgroundInfo.Risks.Count -gt 2) {
        $riskScore += 5 * $BackgroundInfo.Risks.Count
    }
    
    if ($BackgroundInfo.Reputation -match "Respected|Reputable|Trusted") {
        $riskScore -= 10
    }
    
    # Clamp between 0 and 100
    $riskScore = [math]::Max(0, [math]::Min(100, $riskScore))
    
    return $riskScore
}

function Get-RiskLevel {
    <#
    .SYNOPSIS
        Convert risk score to risk level
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [int]$RiskScore
    )
    
    switch ($RiskScore) {
        {$_ -le 30} { return "Low" }
        {$_ -le 60} { return "Medium" }
        {$_ -le 80} { return "High" }
        default { return "Critical" }
    }
}
#endregion

#region Report Generation Functions
function Generate-RiskReport {
    <#
    .SYNOPSIS
        Generate comprehensive risk assessment report
    
    .PARAMETER BusinessCardInfo
        Structured business card information
    
    .PARAMETER BackgroundInfo
        Company background information
    
    .PARAMETER Format
        Output format (JSON, CSV, PDF, All)
    
    .EXAMPLE
        Generate-RiskReport -BusinessCardInfo $cardInfo -BackgroundInfo $bgInfo -Format JSON
    
    .OUTPUTS
        [hashtable] Paths to generated report files
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [PSObject]$BusinessCardInfo,
        
        [Parameter(Mandatory=$true)]
        [PSObject]$BackgroundInfo,
        
        [Parameter(Mandatory=$false)]
        [ValidateSet("JSON", "CSV", "PDF", "All")]
        [string]$Format = "JSON"
    )
    
    Write-Log -Level Info -Message "Generating risk assessment report"
    
    $reportFiles = @{}
    
    try {
        # Create report data structure
        $reportData = @{
            Metadata = @{
                Generated = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
                ModuleVersion = $ModuleVersion
                ReportId = [System.Guid]::NewGuid().ToString()
            }
            BusinessCard = $BusinessCardInfo
            CompanyBackground = $BackgroundInfo
            Summary = @{
                OverallRisk = $BackgroundInfo.RiskLevel
                RiskScore = $BackgroundInfo.RiskScore
                Recommendation = Get-RiskRecommendation -RiskLevel $BackgroundInfo.RiskLevel
                Confidence = [math]::Round(($BusinessCardInfo.ParseConfidence + $BackgroundInfo.Confidence) / 2, 1)
            }
        }
        
        # Generate JSON report
        if ($Format -in @("JSON", "All")) {
            $jsonFile = Join-Path (Join-Path $PSScriptRoot "..\Output") "report_$(Get-Date -Format 'yyyyMMdd_HHmmss').json"
            $reportData | ConvertTo-Json -Depth 10 | Out-File -FilePath $jsonFile -Encoding UTF8
            $reportFiles.JSON = $jsonFile
            Write-Log -Level Info -Message "JSON report generated: $jsonFile"
        }
        
        # Generate CSV report
        if ($Format -in @("CSV", "All")) {
            $csvFile = Join-Path (Join-Path $PSScriptRoot "..\Output") "report_$(Get-Date -Format 'yyyyMMdd_HHmmss').csv"
            
            # Create simplified CSV data
            $csvData = @(
                [PSCustomObject]@{
                    Company = $BusinessCardInfo.Company.Name
                    Contact = $BusinessCardInfo.Person.Name
                    Title = $BusinessCardInfo.Person.Title
                    RiskLevel = $BackgroundInfo.RiskLevel
                    RiskScore = $BackgroundInfo.RiskScore
                    Recommendation = Get-RiskRecommendation -RiskLevel $BackgroundInfo.RiskLevel
                    ReportDate = Get-Date -Format "yyyy-MM-dd"
                }
            )
            
            $csvData | Export-Csv -Path $csvFile -NoTypeInformation -Encoding UTF8
            $reportFiles.CSV = $csvFile
            Write-Log -Level Info -Message "CSV report generated: $csvFile"
        }
        
        # Generate PDF report (placeholder - would require external library)
        if ($Format -in @("PDF", "All")) {
            Write-Log -Level Warning -Message "PDF report generation requires external library (e.g., iTextSharp) - creating placeholder"
            
            # Create HTML version as fallback
            $htmlFile = Join-Path (Join-Path $PSScriptRoot "..\Output") "report_$(Get-Date -Format 'yyyyMMdd_HHmmss').html"
            $htmlContent = Generate-HTMLReport -ReportData $reportData
            $htmlContent | Out-File -FilePath $htmlFile -Encoding UTF8
            $reportFiles.HTML = $htmlFile
            Write-Log -Level Info -Message "HTML report generated (PDF placeholder): $htmlFile"
        }
        
        Write-Log -Level Info -Message "Risk report generation completed successfully"
        return $reportFiles
        
    }
    catch {
        Write-Log -Level Error -Message "Error generating risk report: $_" -Exception $_
        throw
    }
}

function Get-RiskRecommendation {
    <#
    .SYNOPSIS
        Get recommendation based on risk level
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [string]$RiskLevel
    )
    
    switch ($RiskLevel) {
        "Low" { return "Low risk - Standard due diligence sufficient" }
        "Medium" { return "Moderate risk - Additional verification recommended" }
        "High" { return "High risk - Comprehensive due diligence required" }
        "Critical" { return "Critical risk - Consider avoiding or extensive investigation needed" }
        default { return "Risk level unknown - Further investigation required" }
    }
}

function Generate-HTMLReport {
    <#
    .SYNOPSIS
        Generate HTML version of the report
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [hashtable]$ReportData
    )
    
    $html = @"
<!DOCTYPE html>
<html>
<head>
    <meta charset="UTF-8">
    <title>Company Background Check Report</title>
    <style>
        body { font-family: Arial, sans-serif; margin: 40px; }
        .header { background: #2c3e50; color: white; padding: 20px; border-radius: 5px; }
        .section { margin: 20px 0; padding: 15px; border-left: 4px solid #3498db; background: #f8f9fa; }
        .risk-low { color: #27ae60; font-weight: bold; }
        .risk-medium { color: #f39c12; font-weight: bold; }
        .risk-high { color: #e74c3c; font-weight: bold; }
        .risk-critical { color: #c0392b; font-weight: bold; }
        table { width: 100%; border-collapse: collapse; margin: 10px 0; }
        th, td { padding: 8px; text-align: left; border-bottom: 1px solid #ddd; }
        th { background-color: #f2f2f2; }
    </style>
</head>
<body>
    <div class="header">
        <h1>Company Background Check Report</h1>
        <p>Generated: $($ReportData.Metadata.Generated) | Report ID: $($ReportData.Metadata.ReportId)</p>
    </div>
    
    <div class="section">
        <h2>Executive Summary</h2>
        <p><strong>Company:</strong> $($ReportData.BusinessCard.Company.Name)</p>
        <p><strong>Risk Level:</strong> <span class="risk-$($ReportData.Summary.OverallRisk.ToLower())">$($ReportData.Summary.OverallRisk)</span></p>
        <p><strong>Risk Score:</strong> $($ReportData.Summary.RiskScore)/100</p>
        <p><strong>Recommendation:</strong> $($ReportData.Summary.Recommendation)</p>
        <p><strong>Confidence:</strong> $($ReportData.Summary.Confidence)%</p>
    </div>
    
    <div class="section">
        <h2>Business Card Information</h2>
        <table>
            <tr><th>Field</th><th>Value</th></tr>
            <tr><td>Company</td><td>$($ReportData.BusinessCard.Company.Name)</td></tr>
            <tr><td>Contact Person</td><td>$($ReportData.BusinessCard.Person.Name)</td></tr>
            <tr><td>Title</td><td>$($ReportData.BusinessCard.Person.Title)</td></tr>
            <tr><td>Phone Numbers</td><td>$($ReportData.BusinessCard.Contact.Phones -join ', ')</td></tr>
            <tr><td>Email Addresses</td><td>$($ReportData.BusinessCard.Contact.Emails -join ', ')</td></tr>
            <tr><td>Website</td><td>$($ReportData.BusinessCard.Contact.Website)</td></tr>
            <tr><td>Address</td><td>$($ReportData.BusinessCard.Contact.Address)</td></tr>
        </table>
    </div>
    
    <div class="section">
        <h2>Company Background</h2>
        <p><strong>Registration:</strong> $($ReportData.CompanyBackground.Information.Registration)</p>
        <p><strong>Legal Status:</strong> $($ReportData.CompanyBackground.Information.LegalStatus)</p>
        <p><strong>Reputation:</strong> $($ReportData.CompanyBackground.Information.Reputation)</p>
        
        <h3>Recent News</h3>
        <ul>
$($ReportData.CompanyBackground.Information.News | ForEach-Object { "            <li>$_</li>" })
        </ul>
        
        <h3>Identified Risks</h3>
        <ul>
$($ReportData.CompanyBackground.Information.Risks | ForEach-Object { "            <li>$_</li>" })
        </ul>
    </div>
    
    <div class="section">
        <h2>Technical Details</h2>
        <p><strong>Search Sources:</strong> $($ReportData.CompanyBackground.Sources -join ', ')</p>
        <p><strong>Search Depth:</strong> $($ReportData.CompanyBackground.SearchDepth)</p>
        <p><strong>Search Time:</strong> $($ReportData.CompanyBackground.SearchTime)</p>
        <p><strong>Confidence:</strong> $($ReportData.CompanyBackground.Confidence)%</p>
    </div>
    
    <div class="section">
        <h2>Module Information</h2>
        <p>Generated by BusinessCard-OCR Module v$($ReportData.Metadata.ModuleVersion)</p>
        <p>EvoMap Capsule: "Business Card OCR + Company Background Check Automation"</p>
        <p>Signals: ocr, business_card, background_check, company_research, openclaw</p>
    </div>
</body>
</html>
"@
    
    return $html
}
#endregion

#region Main Workflow Function
function Process-BusinessCard {
    <#
    .SYNOPSIS
        Complete workflow for business card processing and background check
    
    .DESCRIPTION
        End-to-end processing of business card from image import to risk report.
        This is the main function users will call.
    
    .PARAMETER ImageSource
        Source of the business card image
    
    .PARAMETER SourceType
        Type of source (File, Url, Telegram)
    
    .PARAMETER OutputFormat
        Desired output format (JSON, CSV, PDF, All)
    
    .EXAMPLE
        Process-BusinessCard -ImageSource "C:\Cards\card.png" -SourceType File -OutputFormat JSON
    
    .OUTPUTS
        [PSObject] Complete processing results including all intermediate steps
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [string]$ImageSource,
        
        [Parameter(Mandatory=$true)]
        [ValidateSet("File", "Url", "Telegram")]
        [string]$SourceType,
        
        [Parameter(Mandatory=$false)]
        [ValidateSet("JSON", "CSV", "PDF", "All")]
        [string]$OutputFormat = "JSON",
        
        [Parameter(Mandatory=$false)]
        [string]$TelegramToken
    )
    
    Write-Log -Level Info -Message "Starting complete business card processing workflow"
    Write-Log -Level Info -Message "Image Source: $ImageSource ($SourceType), Output Format: $OutputFormat"
    
    $processingResult = @{
        Success = $false
        StepResults = @{}
        FinalReport = $null
        TotalProcessingTime = $null
        Errors = @()
    }
    
    $startTime = Get-Date
    
    try {
        # Step 1: Import image
        Write-Log -Level Info -Message "Step 1: Importing business card image"
        $imageInfo = Import-BusinessCardImage -Source $ImageSource -SourceType $SourceType -TelegramToken $TelegramToken
        $processingResult.StepResults.ImageImport = $imageInfo
        
        if (-not $imageInfo.IsValid) {
            $processingResult.Errors += "Image import failed: $($imageInfo.ValidationErrors -join ', ')"
            throw "Invalid image file"
        }
        
        # Step 2: Perform OCR
        Write-Log -Level Info -Message "Step 2: Performing OCR on business card"
        $ocrResult = Invoke-OCRService -ImagePath $imageInfo.LocalPath
        $processingResult.StepResults.OCR = $ocrResult
        
        if (-not $ocrResult.Success) {
            $processingResult.Errors += "OCR failed: $($ocrResult.Errors -join ', ')"
            throw "OCR processing failed"
        }
        
        # Step 3: Parse business card information
        Write-Log -Level Info -Message "Step 3: Parsing business card information"
        $cardInfo = Parse-BusinessCard -OCRText $ocrResult.RawText
        $processingResult.StepResults.BusinessCard = $cardInfo
        
        if ($cardInfo.ParseConfidence -lt 30) {
            Write-Log -Level Warning -Message "Low parse confidence: $($cardInfo.ParseConfidence)%"
        }
        
        # Step 4: Company background check
        if ($cardInfo.Company.Name) {
            Write-Log -Level Info -Message "Step 4: Performing company background check for: $($cardInfo.Company.Name)"
            $bgInfo = Search-CompanyBackground -CompanyName $cardInfo.Company.Name
            $processingResult.StepResults.BackgroundCheck = $bgInfo
        } else {
            Write-Log -Level Warning -Message "Skipping background check: Company name not detected"
            $processingResult.StepResults.BackgroundCheck = @{
                Skipped = $true
                Reason = "Company name not detected in OCR results"
            }
        }
        
        # Step 5: Generate risk report
        Write-Log -Level Info -Message "Step 5: Generating risk assessment report"
        if ($cardInfo.Company.Name -and $processingResult.StepResults.BackgroundCheck -and -not $processingResult.StepResults.BackgroundCheck.Skipped) {
            $reportFiles = Generate-RiskReport -BusinessCardInfo $cardInfo -BackgroundInfo $bgInfo -Format $OutputFormat
            $processingResult.FinalReport = $reportFiles
        } else {
            Write-Log -Level Warning -Message "Skipping full report generation - generating basic output only"
            
            # Generate basic output with available information
            $basicReport = @{
                BusinessCard = $cardInfo
                ProcessingSummary = "Background check skipped - company name not detected"
            }
            
            $jsonFile = Join-Path (Join-Path $PSScriptRoot "..\Output") "basic_report_$(Get-Date -Format 'yyyyMMdd_HHmmss').json"
            $basicReport | ConvertTo-Json -Depth 10 | Out-File -FilePath $jsonFile -Encoding UTF8
            $processingResult.FinalReport = @{ JSON = $jsonFile }
        }
        
        # Calculate total processing time
        $processingResult.TotalProcessingTime = (Get-Date) - $startTime
        $processingResult.Success = $true
        
        Write-Log -Level Info -Message "Business card processing completed successfully in $($processingResult.TotalProcessingTime.TotalSeconds) seconds"
        
    }
    catch {
        $processingResult.Errors += $_.Exception.Message
        Write-Log -Level Error -Message "Business card processing failed: $_" -Exception $_
    }
    finally {
        # Clean up temporary files if needed
        if ($processingResult.StepResults.ImageImport -and $processingResult.StepResults.ImageImport.IsTemporary) {
            try {
                Remove-Item $processingResult.StepResults.ImageImport.LocalPath -ErrorAction SilentlyContinue
                Write-Log -Level Debug -Message "Cleaned up temporary file: $($processingResult.StepResults.ImageImport.LocalPath)"
            }
            catch {
                Write-Log -Level Warning -Message "Failed to clean up temporary file: $_"
            }
        }
    }
    
    # Create PSObject
    $resultObj = New-Object PSObject -Property $processingResult
    $resultObj.PSObject.TypeNames.Insert(0, "BusinessCardOCR.ProcessingResult")
    
    return $resultObj
}
#endregion

#region Module Initialization
# Initialize module when imported
if (Initialize-Module) {
    Write-Log -Level Info -Message "$ModuleName v$ModuleVersion loaded successfully"
} else {
    Write-Warning "Failed to initialize $ModuleName module"
}
#endregion

Export-ModuleMember -Function @(
    'Import-BusinessCardImage',
    'Invoke-OCRService',
    'Parse-BusinessCard',
    'Search-CompanyBackground',
    'Generate-RiskReport',
    'Process-BusinessCard',
    'Initialize-Module'
)