#Requires -Version 7.2

[CmdletBinding()]
param(
    [string] $TransferFile,
    [string] $InFile,
    [string] $AccessToken,

    # Accepted for backward compatibility; transfers always use the public WorkIQ origin.
    [ValidateSet('Production')]
    [string] $Environment = 'Production',

    [ValidateLength(1, 256)]
    [ValidatePattern('^[\x21-\x7e]+$')]
    [string] $TargetPartition,

    [switch] $NonInteractive,
    [switch] $DeviceCode,
    [switch] $Logout
)

. (Join-Path $PSScriptRoot 'workiq-file-common.ps1') -Capability Act

function Test-UploadInteger {
    param($Value, [long] $Minimum, [long] $Maximum = [long]::MaxValue)
    return ($Value -is [int] -or $Value -is [long]) -and $Value -ge $Minimum -and $Value -le $Maximum
}

function Read-UploadTransfer {
    param([string] $Path)

    $metadataPath = Resolve-TransferFileSystemPath $Path -ErrorCode INVALID_METADATA
    $text = [IO.File]::ReadAllText($metadataPath)
    try { $body = ConvertFrom-Json -InputObject $text -AsHashtable -ErrorAction Stop }
    catch [ArgumentException] {
        Throw-TransferError 'INVALID_METADATA' 'The transfer file must contain the exact JSON response body from getUploadFileDetails.'
    }
    $action = $body._meta.'com.microsoft.workiq/clientAction'
    $limits = $action.constraints
    if ($body -isnot [Collections.IDictionary] -or
        $body._meta -isnot [Collections.IDictionary] -or
        $body.file -isnot [Collections.IDictionary] -or
        $body.transfer -isnot [Collections.IDictionary] -or
        $action -isnot [Collections.IDictionary] -or
        $limits -isnot [Collections.IDictionary] -or
        $action.contractVersion -cne '1.0' -or
        $action.kind -cne 'file-transfer' -or
        $action.direction -cne 'upload' -or
        $action.transferMode -cne 'upload-session' -or
        $action.requiresFollowUp -isnot [bool] -or -not $action.requiresFollowUp -or
        $action.nextActor -cne 'client' -or
        $limits.sequentialRangesRequired -isnot [bool] -or -not $limits.sequentialRangesRequired -or
        $limits.supportsRanges -isnot [bool] -or -not $limits.supportsRanges -or
        -not (Test-UploadInteger $limits.expectedSize 1) -or
        -not (Test-UploadInteger $limits.recommendedChunkSize 1 62914559) -or
        -not (Test-UploadInteger $limits.chunkSizeMultiple 1 62914559) -or
        -not (Test-UploadInteger $limits.maximumChunkSizeExclusive 2 62914560) -or
        $limits.recommendedChunkSize -ge $limits.maximumChunkSizeExclusive -or
        $limits.recommendedChunkSize % $limits.chunkSizeMultiple -ne 0 -or
        -not (Test-UploadInteger $body.file.size 1) -or
        $body.file.size -ne $limits.expectedSize -or
        $body.file.name -isnot [string] -or
        [string]::IsNullOrWhiteSpace($body.file.name) -or
        $body.transfer.method -isnot [string] -or
        $body.transfer.method -cne 'PUT' -or
        $body.transfer.preAuthenticated -isnot [bool] -or $body.transfer.preAuthenticated) {
        Throw-TransferError 'INVALID_METADATA' 'A prepared sequential WorkIQ upload ticket with valid size and chunk constraints is required.'
    }
    foreach ($key in @('contractVersion', 'kind', 'direction', 'transferMode', 'nextActor')) {
        if ($action[$key] -isnot [string]) {
            Throw-TransferError 'INVALID_METADATA' 'The upload contract identifiers must be scalar strings.'
        }
    }

    foreach ($value in @($action.contentUrl, $action.statusUrl, $action.fileId, $body.transfer.url)) {
        if ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value)) {
            Throw-TransferError 'INVALID_METADATA' 'The prepared upload ticket is missing its WorkIQ transfer references.'
        }
    }
    $content = Resolve-ContentUrl $action.contentUrl
    $status = Resolve-StatusUrl $action.statusUrl
    $transfer = Resolve-ContentUrl $body.transfer.url
    if ($content.AbsoluteUri -cne $status.AbsoluteUri + '/content' -or
        $content.AbsoluteUri -cne $transfer.AbsoluteUri -or
        $action.fileId -cne $status.Segments[-1]) {
        Throw-TransferError 'INVALID_METADATA' 'The upload content, status, and file references must identify the same WorkIQ ticket.'
    }
    return @{
        Content = $content
        Status = $status
        Size = [long] $limits.expectedSize
        ChunkSize = [int] $limits.recommendedChunkSize
    }
}

function Assert-UploadStatus {
    param($Status, [long] $Size, [long] $NextOffset, [switch] $Initial)

    if ($Status -isnot [Collections.IDictionary] -or
        $Status.direction -isnot [string] -or
        $Status.direction -cne 'upload' -or
        $Status.state -isnot [string] -or
        -not (Test-UploadInteger $Status.totalBytes 1) -or
        $Status.totalBytes -ne $Size -or
        $Status.nextExpectedRanges -isnot [array] -or
        -not [string]::IsNullOrEmpty($Status.recoveryReason)) {
        Throw-TransferError 'INVALID_STATUS' 'The upload status does not confirm this transfer. Do not resend bytes.'
    }
    if ($Initial) {
        if ($Status.state -cnotin @('prepared', 'active') -or
            $Status.nextExpectedRanges.Count -ne 1 -or $Status.nextExpectedRanges[0] -cne '0-') {
            Throw-TransferError 'INVALID_STATUS' 'The ticket is not at a confirmed initial offset. This script cannot resume or replay an earlier upload.'
        }
    }
    elseif ($NextOffset -eq $Size) {
        if ($Status.state -cne 'completed' -or $Status.nextExpectedRanges.Count -ne 0) {
            Throw-TransferError 'INVALID_STATUS' 'The service did not confirm upload completion. Do not resend bytes.'
        }
    }
    elseif ($Status.state -cne 'active' -or
        $Status.nextExpectedRanges.Count -ne 1 -or $Status.nextExpectedRanges[0] -cne "$NextOffset-") {
        Throw-TransferError 'INVALID_STATUS' 'The service did not acknowledge the exact uploaded range. Do not resend bytes.'
    }
}

function Invoke-UploadRequest {
    param(
        [Net.Http.HttpClient] $Client,
        [Net.Http.HttpRequestMessage] $Request,
        [string] $Token,
        [int] $ExpectedStatus,
        [switch] $Write
    )

    $Request.Headers.Authorization = [Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer', $Token)
    if (-not [string]::IsNullOrEmpty($TargetPartition)) {
        $Request.Headers.Add('targetpartition', $TargetPartition)
    }
    $code = if ($Write) { 'UPLOAD_OUTCOME_UNKNOWN' } else { 'UPLOAD_FAILED' }
    $message = if ($Write) {
        'The last fragment may have been accepted. No retry was attempted. Inspect the WorkIQ status URL; do not rerun the upload or prepare a replacement ticket until the outcome is resolved.'
    }
    else { 'The initial WorkIQ status could not be verified. No file bytes were sent.' }
    $deadline = [Threading.CancellationTokenSource]::new([TimeSpan]::FromMinutes(5))
    try {
        $response = $Client.SendAsync(
            $Request, [Net.Http.HttpCompletionOption]::ResponseHeadersRead, $deadline.Token
        ).GetAwaiter().GetResult()
        try {
            if ([int] $response.StatusCode -ne $ExpectedStatus -or
                $response.Content.Headers.ContentEncoding.Count -ne 0) {
                Throw-TransferError $code $message
            }
            # Bound the status body; never expose backend response text in errors.
            $stream = $response.Content.ReadAsStreamAsync($deadline.Token).GetAwaiter().GetResult()
            $body = [IO.MemoryStream]::new()
            try {
                $buffer = [byte[]]::new(8192)
                do {
                    $count = $stream.ReadAsync([Memory[byte]]::new($buffer), $deadline.Token).AsTask().GetAwaiter().GetResult()
                    if ($body.Length + $count -gt 65536) {
                        Throw-TransferError $code $message
                    }
                    $body.Write($buffer, 0, $count)
                } while ($count -ne 0)
                $json = [Text.UTF8Encoding]::new($false, $true).GetString($body.ToArray())
            }
            finally {
                $body.Dispose()
                $stream.Dispose()
            }
            try { return ConvertFrom-Json -InputObject $json -AsHashtable -ErrorAction Stop }
            catch [ArgumentException] { Throw-TransferError $code $message }
        }
        finally { $response.Dispose() }
    }
    catch [Net.Http.HttpRequestException], [IO.IOException], [OperationCanceledException], [Text.DecoderFallbackException] {
        Throw-TransferError $code $message
    }
    finally { $deadline.Dispose() }
}

function Invoke-FileUpload {
    param(
        [Net.Http.HttpClient] $Client,
        [Collections.IDictionary] $Transfer,
        [IO.FileStream] $Source,
        [string] $Token
    )

    if ($Source.Length -ne $Transfer.Size -or $Source.Position -ne 0) {
        Throw-TransferError 'INVALID_SOURCE' 'The local file must match the prepared byte count and start at offset zero.'
    }
    $request = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get, $Transfer.Status)
    try { $status = Invoke-UploadRequest $Client $request $Token 200 }
    finally { $request.Dispose() }
    Assert-UploadStatus $status $Transfer.Size 0 -Initial

    $buffer = [byte[]]::new([int] [Math]::Min($Transfer.ChunkSize, $Transfer.Size))
    [long] $offset = 0
    while ($offset -lt $Transfer.Size) {
        $count = [int] [Math]::Min($buffer.Length, $Transfer.Size - $offset)
        $read = 0
        while ($read -lt $count) {
            $received = $Source.Read($buffer, $read, $count - $read)
            if ($received -eq 0) {
                Throw-TransferError 'UPLOAD_INCOMPLETE' 'The local file ended unexpectedly. Earlier fragments may already be uploaded; do not replay them.'
            }
            $read += $received
        }
        $request = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Put, $Transfer.Content)
        $request.Content = [Net.Http.ByteArrayContent]::new($buffer, 0, $count)
        $request.Content.Headers.ContentType = [Net.Http.Headers.MediaTypeHeaderValue]::new('application/octet-stream')
        $request.Content.Headers.ContentLength = $count
        $request.Content.Headers.ContentRange = [Net.Http.Headers.ContentRangeHeaderValue]::new(
            $offset, $offset + $count - 1, $Transfer.Size)
        $next = $offset + $count
        $expected = if ($next -eq $Transfer.Size) { 200 } else { 202 }
        try { $status = Invoke-UploadRequest $Client $request $Token $expected -Write }
        finally { $request.Dispose() }
        Assert-UploadStatus $status $Transfer.Size $next
        $offset = $next
    }
    [ordered] @{
        state = 'completed'
        path = $Source.Name
        bytesUploaded = $offset
    } | ConvertTo-Json -Compress
}

if ($Logout) {
    if (-not [string]::IsNullOrWhiteSpace($TransferFile) -or -not [string]::IsNullOrWhiteSpace($InFile) -or
        -not [string]::IsNullOrWhiteSpace($AccessToken) -or
        -not [string]::IsNullOrEmpty($TargetPartition) -or
        $NonInteractive -or $DeviceCode) {
        Throw-TransferError 'INVALID_ARGUMENT' 'Use -Logout without upload or authentication parameters.'
    }
    Remove-AuthCache
    [ordered] @{ state = 'logged_out'; credentialStore = Get-CacheBackend } | ConvertTo-Json -Compress
    return
}
if ([string]::IsNullOrWhiteSpace($TransferFile) -or [string]::IsNullOrWhiteSpace($InFile) -or
    ($NonInteractive -and $DeviceCode)) {
    Throw-TransferError 'INVALID_ARGUMENT' 'TransferFile and InFile are required. Device-code sign-in cannot be combined with -NonInteractive.'
}

$transfer = Read-UploadTransfer $TransferFile
$item = Get-Item -LiteralPath $InFile -Force -ErrorAction Stop
if ($item -isnot [IO.FileInfo] -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
    Throw-TransferError 'INVALID_SOURCE' 'Select a regular local file, not a directory or symbolic link.'
}
$source = [IO.File]::Open($item.FullName, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
try {
    if ($source.Length -ne $transfer.Size) {
        Throw-TransferError 'INVALID_SOURCE' 'The local file size does not match the prepared upload. No file bytes were sent.'
    }
    $token = Get-WorkIqToken $AccessToken
    $handler = [Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect = $false
    $handler.UseCookies = $false
    $handler.AutomaticDecompression = [Net.DecompressionMethods]::None
    $client = [Net.Http.HttpClient]::new($handler)
    $client.Timeout = [TimeSpan]::FromMinutes(5)
    try { Invoke-FileUpload -Client $client -Transfer $transfer -Source $source -Token $token }
    finally {
        $client.Dispose()
        $handler.Dispose()
    }
}
finally { $source.Dispose() }

# SIG # Begin signature block
# MIIncQYJKoZIhvcNAQcCoIInYjCCJ14CAQExDzANBglghkgBZQMEAgEFADB5Bgor
# BgEEAYI3AgEEoGswaTA0BgorBgEEAYI3AgEeMCYCAwEAAAQQH8w7YFlLCE63JNLG
# KX7zUQIBAAIBAAIBAAIBAAIBADAxMA0GCWCGSAFlAwQCAQUABCDzo+aCrvpq0CsV
# inafntgMnWkSyv9wcbdL4Bm4QMZvXqCCDMkwggYEMIID7KADAgECAhMzAAACHPrN
# xZvoL37EAAAAAAIcMA0GCSqGSIb3DQEBCwUAMFcxCzAJBgNVBAYTAlVTMR4wHAYD
# VQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xKDAmBgNVBAMTH01pY3Jvc29mdCBD
# b2RlIFNpZ25pbmcgUENBIDIwMjQwHhcNMjYwNDE2MTg1OTQxWhcNMjcwNDE1MTg1
# OTQxWjB0MQswCQYDVQQGEwJVUzETMBEGA1UECBMKV2FzaGluZ3RvbjEQMA4GA1UE
# BxMHUmVkbW9uZDEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0aW9uMR4wHAYD
# VQQDExVNaWNyb3NvZnQgQ29ycG9yYXRpb24wggEiMA0GCSqGSIb3DQEBAQUAA4IB
# DwAwggEKAoIBAQDVsZfgOKmM31HPfoWOoNEiw0SlCiIxUMC0I9NMWbucKOw/e9lP
# oAoehQVu6SG65V4EPzrYsnBnFPNoi4/HoOdjhz1qkrEt4I6tEcxXU6oOeY9zGveC
# /3iBeuhLYxM3M/PkcUoebF+Nednm8OkdSPoDu8imViHPQq/8CQUu0WRR4rE+dMRf
# rpVqfmNi2qWCX94T4MsepijGVkwE//tJg0ryAiYdHT34LSnlG/RSBZmQRGWZ5g8j
# qnKjRParSqMft1gvjuUTVgtWNZfgcLFSK5Wa0myrq8OPcgTGGsRgun+tnSS+IxDT
# xVsAPH1OzvPjwomguByhUe/OcvUN0D5Wmp7xAgMBAAGjggGqMIIBpjAOBgNVHQ8B
# Af8EBAMCB4AwHwYDVR0lBBgwFgYKKwYBBAGCN0wIAQYIKwYBBQUHAwMwHQYDVR0O
# BBYEFNoH7a2YDjOSwpkp6DHcmUS7J+0yMFQGA1UdEQRNMEukSTBHMS0wKwYDVQQL
# EyRNaWNyb3NvZnQgSXJlbGFuZCBPcGVyYXRpb25zIExpbWl0ZWQxFjAUBgNVBAUT
# DTIzMDAxMis1MDc1NjkwHwYDVR0jBBgwFoAUf1k/VCHarU/vBeXmo9ctBpQSCDEw
# YAYDVR0fBFkwVzBVoFOgUYZPaHR0cDovL3d3dy5taWNyb3NvZnQuY29tL3BraW9w
# cy9jcmwvTWljcm9zb2Z0JTIwQ29kZSUyMFNpZ25pbmclMjBQQ0ElMjAyMDI0LmNy
# bDBtBggrBgEFBQcBAQRhMF8wXQYIKwYBBQUHMAKGUWh0dHA6Ly93d3cubWljcm9z
# b2Z0LmNvbS9wa2lvcHMvY2VydHMvTWljcm9zb2Z0JTIwQ29kZSUyMFNpZ25pbmcl
# MjBQQ0ElMjAyMDI0LmNydDAMBgNVHRMBAf8EAjAAMA0GCSqGSIb3DQEBCwUAA4IC
# AQAUnEqhaRXe0T3hIJjvdQErEkrA/7bByjn6t5IArODkkRjzkYwtKMc2yYj2quaN
# rLutWw2YZcngKPy1b71YyDJQTy4NDRwaSh9Tw5thrk3NmcPrAHia5vtcBJ1CgtKK
# 7mQbIcQ22d/N3813ayCDDFewu1+jsZmX+r/aTEqaOM4TVxVtRSkuCy8nAXKuChOK
# Li/zA4XuH8iEYqIsj2YoNaeSxVmeGiERXpKdo3dDmYi0kO5w2D8VS4c3+9h6gElY
# BaAAg/dYErBg27qT3vv0zRDJhJufvCNylA8S7/+8H5E/PV5cng6na9VV/w9OV3qu
# uND6zdGa2EX38Glp50F9AIQk3p2xXmcvorDeM4XJ7UlWYBi6g80J1SSOQnInCYFE
# msfUNn3+1AaTJKSJL83quKArTac2pKhu0Yzzzrzo6HrsRiQKzpnRBb1/dMa6P3hz
# 75XbMRBctNsFhZC07WCmjExdLg2eHW5uV0TY8D5+6wozJf7vF3+WHkYPO85Z+BC6
# U4FkNbYNycZ9cE4j1tXRdyDCfml6c0HWPHjNVDObrv9lKt3qUqFpX38VCqVCyNOO
# 1UcXfQiVjJw32U2WUKZjt/neJKHEBsm9kFsLuWzkQ53+qcaSaytmsCnk2gOglrlD
# 5d3kKyvvAw+rzm0lT8K38P6PLxfZQHhu4W8dV7Av8N2ZmDCCBr0wggSloAMCAQIC
# EzMAAAA5O7Y3Gb8GHWcAAAAAADkwDQYJKoZIhvcNAQEMBQAwgYgxCzAJBgNVBAYT
# AlVTMRMwEQYDVQQIEwpXYXNoaW5ndG9uMRAwDgYDVQQHEwdSZWRtb25kMR4wHAYD
# VQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xMjAwBgNVBAMTKU1pY3Jvc29mdCBS
# b290IENlcnRpZmljYXRlIEF1dGhvcml0eSAyMDExMB4XDTI0MDgwODIwNTQxOFoX
# DTM2MDMyMjIyMTMwNFowVzELMAkGA1UEBhMCVVMxHjAcBgNVBAoTFU1pY3Jvc29m
# dCBDb3Jwb3JhdGlvbjEoMCYGA1UEAxMfTWljcm9zb2Z0IENvZGUgU2lnbmluZyBQ
# Q0EgMjAyNDCCAiIwDQYJKoZIhvcNAQEBBQADggIPADCCAgoCggIBANgBnB7jOMeq
# lRYHNa265v4IY9fH8TKhemHfPINe1gpLaV3dhg324WwH06LcHbpnsBukCDNitryo
# 0dtS/EW6I/yEL/bLSY8hKpbfQuWusBPr9qazYcDxCW/qnjb5JsI1s8bNOg3bVATv
# QVL4tcf03aTycsz8QeCdM0l/yHRObJ9QqazM1r6VPEOJ7LL+uEEb73w6QCuhs89a
# 1uv1zerOYMnsneRRwCbpyW11IcggU0cRKDDq1pjVJzIbIF6+oiXXbReOsgeI8zu1
# FyQfK0fVkaya8SmVHQ/tOf23mZ4W9k0Ri22QW9p3UgSC5OUDktKxxcCmGL6tXLfO
# GSWHIIV4YrTJTT6PNty5REojHJuZHArkF9VnHTERWoTjAzfI3kP+5b4alUdhgAZ7
# ttOu1bVnXfHaqPYl2rPs20ji03LOVWsh/radgE17es5hL+t6lV0eVHrVhsssROWJ
# uz2MXMCt7iw7lFPG9LXKGjsmonn2gotGdHIuEg5JnJMJVmixd5LRlkmgYRZKzhxS
# CwyoGIq0PhaA7Y+VPct5pCHkijcIIDm0nlkK+0KyepolcqGm0T/GYQRMhHJlGOOm
# VQop36wUVUYklUy++vDWeEgEo4s7hxN6mIbf2MSIQ/iIfMZgJxC69oukMUXCrOC3
# SkE/xIkgpfl22MM1itkZ35nNXkMolU1lAgMBAAGjggFOMIIBSjAOBgNVHQ8BAf8E
# BAMCAYYwEAYJKwYBBAGCNxUBBAMCAQAwHQYDVR0OBBYEFH9ZP1Qh2q1P7wXl5qPX
# LQaUEggxMBkGCSsGAQQBgjcUAgQMHgoAUwB1AGIAQwBBMA8GA1UdEwEB/wQFMAMB
# Af8wHwYDVR0jBBgwFoAUci06AjGQQ7kUBU7h6qfHMdEjiTQwWgYDVR0fBFMwUTBP
# oE2gS4ZJaHR0cDovL2NybC5taWNyb3NvZnQuY29tL3BraS9jcmwvcHJvZHVjdHMv
# TWljUm9vQ2VyQXV0MjAxMV8yMDExXzAzXzIyLmNybDBeBggrBgEFBQcBAQRSMFAw
# TgYIKwYBBQUHMAKGQmh0dHA6Ly93d3cubWljcm9zb2Z0LmNvbS9wa2kvY2VydHMv
# TWljUm9vQ2VyQXV0MjAxMV8yMDExXzAzXzIyLmNydDANBgkqhkiG9w0BAQwFAAOC
# AgEAFJQfOChP7onn6fLIMKrSlN1WYKwDFgAddymOUO3FrM8d7B/W/iQ6DxXsDn7D
# 5W4wMwYeLystcEqfkjz4NURRgazyMu5yRzQh4LqjA4tStTcJh1opExo7nn5PuPBY
# nbu0+THSuVHTe0VTTPVhily/piFrDo3axQ9P4C+Ol5yet+2gTfekICS5xS+cYfSI
# vgn0JksVBVMYVI5QFu/qhnLhsEFEUzG8fvv0hjgkO+lkpV9ty6GkN4vdnd7ya6Q6
# aR9y34aiM1qmxaxBi6OUnyNl6fkuun/diTFnYDLTppOkr/mg5WSfCiDVMNCxtj4w
# PKC5OmHm1DQIt/MNokbbH3UGsFP1QbzsLocuSqLCvH09Io3fDPTmscR9Y75G4qX7
# RTX8AdBPo0I6OEojf39zuFZt0qOHm65YWQE69cZM2ueE1MB05dNNgHK9gTE7zKvK
# /fg8B2qjW88MT/WF5V5uvZGtqa9FSL2RazArA+rDPuf6JGYz4HpgMZHB4S6szWSK
# YBv0VisCzfxgeU+dquXW9bd0auYlOB58DPcOYKdc3Se94g+xL4pcEhbB54JOgAkw
# YTu/9dLeH2pDqeJZAABVDWRQCaXfO5LgyKwKCLYXpigrZYCjUSBcr+Ve8PFWMhVT
# Ql0v4q8J/AUmQN5W4n101cY2L4A7GTQG1h32HHAvfQESWP0xghn+MIIZ+gIBATBu
# MFcxCzAJBgNVBAYTAlVTMR4wHAYDVQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24x
# KDAmBgNVBAMTH01pY3Jvc29mdCBDb2RlIFNpZ25pbmcgUENBIDIwMjQCEzMAAAIc
# +s3Fm+gvfsQAAAAAAhwwDQYJYIZIAWUDBAIBBQCgga4wGQYJKoZIhvcNAQkDMQwG
# CisGAQQBgjcCAQQwHAYKKwYBBAGCNwIBCzEOMAwGCisGAQQBgjcCARUwLwYJKoZI
# hvcNAQkEMSIEIIX70b+C6V/nSkUr2eYsGtJchrfPO/+8cyVNK1cz3nQGMEIGCisG
# AQQBgjcCAQwxNDAyoBSAEgBNAGkAYwByAG8AcwBvAGYAdKEagBhodHRwOi8vd3d3
# Lm1pY3Jvc29mdC5jb20wDQYJKoZIhvcNAQEBBQAEggEAILZ/OU9RxylVM6fUcOuN
# SQlh2ChJXe0H0jxKj22WgMC+qTTruIZt85jY4mjF1nhPoWzviHQZXG5z4LdvPKX2
# M+WGM54WcntASv38huVJf5slWUOSQKzkyqeGNmy6In2MbzR8h7NIB5gcm8fDKFWQ
# k9s3EuU64vbuLsLGmc3EYtJ4Uvlv5JXBHyshhc1YGkq5tne1YLfwu1/5l5v+azlb
# 8d54H4W3Lrti5GSvLs/YBi/ViC6pPW4Ie6QjyRn495rmlcdt04rMRTht/H1wCCVZ
# i95jeCtC9dqQ6cTa/HkNBQiWHCwjJjn60+XFXzrXy/NCWh+RexteSAkb8Gms1tFf
# YaGCF7AwghesBgorBgEEAYI3AwMBMYIXnDCCF5gGCSqGSIb3DQEHAqCCF4kwgheF
# AgEDMQ8wDQYJYIZIAWUDBAIBBQAwggFaBgsqhkiG9w0BCRABBKCCAUkEggFFMIIB
# QQIBAQYKKwYBBAGEWQoDATAxMA0GCWCGSAFlAwQCAQUABCDTPu2iXL9GRXMKvYkp
# ugO78hJvR0yhBzSFUOzmVtwqlAIGawDS01qoGBMyMDI2MTIxMjAwMjAxMy41MDVa
# MASAAgH0oIHZpIHWMIHTMQswCQYDVQQGEwJVUzETMBEGA1UECBMKV2FzaGluZ3Rv
# bjEQMA4GA1UEBxMHUmVkbW9uZDEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0
# aW9uMS0wKwYDVQQLEyRNaWNyb3NvZnQgSXJlbGFuZCBPcGVyYXRpb25zIExpbWl0
# ZWQxJzAlBgNVBAsTHm5TaGllbGQgVFNTIEVTTjoyRDFBLTA1RTAtRDk0NzElMCMG
# A1UEAxMcTWljcm9zb2Z0IFRpbWUtU3RhbXAgU2VydmljZaCCEf4wggcoMIIFEKAD
# AgECAhMzAAACN6Qdd0mCnHcGAAEAAAI3MA0GCSqGSIb3DQEBCwUAMHwxCzAJBgNV
# BAYTAlVTMRMwEQYDVQQIEwpXYXNoaW5ndG9uMRAwDgYDVQQHEwdSZWRtb25kMR4w
# HAYDVQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xJjAkBgNVBAMTHU1pY3Jvc29m
# dCBUaW1lLVN0YW1wIFBDQSAyMDEwMB4XDTI2MTAxNTE4Mzc0NloXDTI4MDExMTE4
# Mzc0NlowgdMxCzAJBgNVBAYTAlVTMRMwEQYDVQQIEwpXYXNoaW5ndG9uMRAwDgYD
# VQQHEwdSZWRtb25kMR4wHAYDVQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xLTAr
# BgNVBAsTJE1pY3Jvc29mdCBJcmVsYW5kIE9wZXJhdGlvbnMgTGltaXRlZDEnMCUG
# A1UECxMeblNoaWVsZCBUU1MgRVNOOjJEMUEtMDVFMC1EOTQ3MSUwIwYDVQQDExxN
# aWNyb3NvZnQgVGltZS1TdGFtcCBTZXJ2aWNlMIICIjANBgkqhkiG9w0BAQEFAAOC
# Ag8AMIICCgKCAgEAszNbmuzfKciH9SLDWQDQ9yVseAl1rHad7QC/zdHEBQR+aZ9c
# WJ384M4c+8oOBczU3ccEAuWGlK1bLsf9uMAUGdqtehE98QSnGlkOZ4aY1Zg8xarJ
# bA5aS7uYm6Ezj4sJGFIZfvY7Yubvi9cYAbTuO9vMv2COEDzbQdEWA9plbugqewJ8
# 7bHzWRQdecBQgbT0EMR2tIE8SfIC+UQWLqNNh8ICnDsPVVtT72pBJBhmih6z+AH5
# W6aq26FQ/nRDifA0xn/MAf+yYi09AvsqOFm6co0qpkREfyxVoADVfW/6m8lzh3Mt
# Osv3v7skCcJaYYl5P/Tr5LL9hmAAhvJzXFKJ1xJfa5xNXB/5eCFpOBXos1sWIbEX
# SVCG0YimOflUfD7FXSdwr6TFHiKMi1n1swNGxPSJ/g1FkAmOPuP4vB+pyHr18rB0
# D8Z7xkhOfG3W0CF8kncdM5h+xCNJv/u4gOUj4ddazy7Aufi73hIjBYTLex+LwC0s
# hNMFBPY0I68IWn5M58xLd8vKH3tW+4kkyYrYl9OpdqdaQFcpzH8FmMRf0H3zdJvW
# sot9iLg8r1coMkp6VjeNI04kzWg0kjRq1yz1dO5QW/cFOyeKNIeGw3PaEpy7fK8D
# nnl5h+xpllOU1eXNck0148WO0r757orPD0psSQVNeL8VDi5LwOvp/k2AVgcCAwEA
# AaOCAUkwggFFMB0GA1UdDgQWBBRZmI/sEPTenZlqCN70CVGEgtnDxDAfBgNVHSME
# GDAWgBSfpxVdAF5iXYP05dJlpxtTNRnpcjBfBgNVHR8EWDBWMFSgUqBQhk5odHRw
# Oi8vd3d3Lm1pY3Jvc29mdC5jb20vcGtpb3BzL2NybC9NaWNyb3NvZnQlMjBUaW1l
# LVN0YW1wJTIwUENBJTIwMjAxMCgxKS5jcmwwbAYIKwYBBQUHAQEEYDBeMFwGCCsG
# AQUFBzAChlBodHRwOi8vd3d3Lm1pY3Jvc29mdC5jb20vcGtpb3BzL2NlcnRzL01p
# Y3Jvc29mdCUyMFRpbWUtU3RhbXAlMjBQQ0ElMjAyMDEwKDEpLmNydDAMBgNVHRMB
# Af8EAjAAMBYGA1UdJQEB/wQMMAoGCCsGAQUFBwMIMA4GA1UdDwEB/wQEAwIHgDAN
# BgkqhkiG9w0BAQsFAAOCAgEAc6waDB7TBHE+3qefxRhVfwck3ga4MyGisXiOFe+B
# zJUuQAsQQ7LIOyMgoo73/2vWUEc/iktuaML0buf7UABr5IJugtjcJ8a25ppREt7B
# kfEluJ0pKzpSNyoFeO01Jw4ODUEJ5smmuaENf2YNJ1aXiKnCVwZi2kkzxr1VCxk9
# Az8O2eFLMXMJyxwoFJJz5J2LklbAB/f/CtIVMIMHCDdEmCnRg/kTvDasd9Ux+Uqw
# SYyt6jzfq+JI9iads3kCYk+BB/izrdGQdGFvXgatE0bRfguxZs7DuoMOEjekW2Cl
# qGfMF5gMxDYO9QTlF7WAZY1vcg3adICghgwvn/yBMr9idOAxr/O6rV3WZ2fK2Vib
# CyBfvVjsdwqBpd7V3E659nHGtq2hrhH6JHhoHWvnEDZr70bQEcmU68hkqZu/frHG
# R3TwKo9+X7qSmxMyF4fQp8Sxrd/0MKTQnR8jEzhw6/i/XVBSMAWKK6M+huPiel0r
# QLzCDT+JkvisF9N6FCIwGAlvHTZqDPE5MDG4DKdgZ2UQvdruPeLIajpf6N09qBIf
# AntZHzsVT6Ramzwn8fmF/eiCsuXaA5fToSjxZRgSGBQgobJ4AIyatsFTMSt19kVl
# gbV9Deycfd43rrc7f7GXwdsy3QU3U7PmDKrXyblKVIZOHaGeNuXQzFqMw3DoxNYy
# o6QwggdxMIIFWaADAgECAhMzAAAAFcXna54Cm0mZAAAAAAAVMA0GCSqGSIb3DQEB
# CwUAMIGIMQswCQYDVQQGEwJVUzETMBEGA1UECBMKV2FzaGluZ3RvbjEQMA4GA1UE
# BxMHUmVkbW9uZDEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0aW9uMTIwMAYD
# VQQDEylNaWNyb3NvZnQgUm9vdCBDZXJ0aWZpY2F0ZSBBdXRob3JpdHkgMjAxMDAe
# Fw0yMTA5MzAxODIyMjVaFw0zMDA5MzAxODMyMjVaMHwxCzAJBgNVBAYTAlVTMRMw
# EQYDVQQIEwpXYXNoaW5ndG9uMRAwDgYDVQQHEwdSZWRtb25kMR4wHAYDVQQKExVN
# aWNyb3NvZnQgQ29ycG9yYXRpb24xJjAkBgNVBAMTHU1pY3Jvc29mdCBUaW1lLVN0
# YW1wIFBDQSAyMDEwMIICIjANBgkqhkiG9w0BAQEFAAOCAg8AMIICCgKCAgEA5OGm
# TOe0ciELeaLL1yR5vQ7VgtP97pwHB9KpbE51yMo1V/YBf2xK4OK9uT4XYDP/XE/H
# ZveVU3Fa4n5KWv64NmeFRiMMtY0Tz3cywBAY6GB9alKDRLemjkZrBxTzxXb1hlDc
# wUTIcVxRMTegCjhuje3XD9gmU3w5YQJ6xKr9cmmvHaus9ja+NSZk2pg7uhp7M62A
# W36MEBydUv626GIl3GoPz130/o5Tz9bshVZN7928jaTjkY+yOSxRnOlwaQ3KNi1w
# jjHINSi947SHJMPgyY9+tVSP3PoFVZhtaDuaRr3tpK56KTesy+uDRedGbsoy1cCG
# MFxPLOJiss254o2I5JasAUq7vnGpF1tnYN74kpEeHT39IM9zfUGaRnXNxF803RKJ
# 1v2lIH1+/NmeRd+2ci/bfV+AutuqfjbsNkz2K26oElHovwUDo9Fzpk03dJQcNIIP
# 8BDyt0cY7afomXw/TNuvXsLz1dhzPUNOwTM5TI4CvEJoLhDqhFFG4tG9ahhaYQFz
# ymeiXtcodgLiMxhy16cg8ML6EgrXY28MyTZki1ugpoMhXV8wdJGUlNi5UPkLiWHz
# NgY1GIRH29wb0f2y1BzFa/ZcUlFdEtsluq9QBXpsxREdcu+N+VLEhReTwDwV2xo3
# xwgVGD94q0W29R6HXtqPnhZyacaue7e3PmriLq0CAwEAAaOCAd0wggHZMBIGCSsG
# AQQBgjcVAQQFAgMBAAEwIwYJKwYBBAGCNxUCBBYEFCqnUv5kxJq+gpE8RjUpzxD/
# LwTuMB0GA1UdDgQWBBSfpxVdAF5iXYP05dJlpxtTNRnpcjBcBgNVHSAEVTBTMFEG
# DCsGAQQBgjdMg30BATBBMD8GCCsGAQUFBwIBFjNodHRwOi8vd3d3Lm1pY3Jvc29m
# dC5jb20vcGtpb3BzL0RvY3MvUmVwb3NpdG9yeS5odG0wEwYDVR0lBAwwCgYIKwYB
# BQUHAwgwGQYJKwYBBAGCNxQCBAweCgBTAHUAYgBDAEEwCwYDVR0PBAQDAgGGMA8G
# A1UdEwEB/wQFMAMBAf8wHwYDVR0jBBgwFoAU1fZWy4/oolxiaNE9lJBb186aGMQw
# VgYDVR0fBE8wTTBLoEmgR4ZFaHR0cDovL2NybC5taWNyb3NvZnQuY29tL3BraS9j
# cmwvcHJvZHVjdHMvTWljUm9vQ2VyQXV0XzIwMTAtMDYtMjMuY3JsMFoGCCsGAQUF
# BwEBBE4wTDBKBggrBgEFBQcwAoY+aHR0cDovL3d3dy5taWNyb3NvZnQuY29tL3Br
# aS9jZXJ0cy9NaWNSb29DZXJBdXRfMjAxMC0wNi0yMy5jcnQwDQYJKoZIhvcNAQEL
# BQADggIBAJ1VffwqreEsH2cBMSRb4Z5yS/ypb+pcFLY+TkdkeLEGk5c9MTO1OdfC
# cTY/2mRsfNB1OW27DzHkwo/7bNGhlBgi7ulmZzpTTd2YurYeeNg2LpypglYAA7AF
# vonoaeC6Ce5732pvvinLbtg/SHUB2RjebYIM9W0jVOR4U3UkV7ndn/OOPcbzaN9l
# 9qRWqveVtihVJ9AkvUCgvxm2EhIRXT0n4ECWOKz3+SmJw7wXsFSFQrP8DJ6LGYnn
# 8AtqgcKBGUIZUnWKNsIdw2FzLixre24/LAl4FOmRsqlb30mjdAy87JGA0j3mSj5m
# O0+7hvoyGtmW9I/2kQH2zsZ0/fZMcm8Qq3UwxTSwethQ/gpY3UA8x1RtnWN0SCyx
# TkctwRQEcb9k+SS+c23Kjgm9swFXSVRk2XPXfx5bRAGOWhmRaw2fpCjcZxkoJLo4
# S5pu+yFUa2pFEUep8beuyOiJXk+d0tBMdrVXVAmxaQFEfnyhYWxz/gq77EFmPWn9
# y8FBSX5+k77L+DvktxW/tM4+pTFRhLy/AsGConsXHRWJjXD+57XQKBqJC4822rpM
# +Zv/Cuk0+CQ1ZyvgDbjmjJnW4SLq8CdCPSWU5nR0W2rRnj7tfqAxM328y+l7vzhw
# RNGQ8cirOoo6CGJ/2XBjU02N7oJtpQUQwXEGahC0HVUzWLOhcGbyoYIDWTCCAkEC
# AQEwggEBoYHZpIHWMIHTMQswCQYDVQQGEwJVUzETMBEGA1UECBMKV2FzaGluZ3Rv
# bjEQMA4GA1UEBxMHUmVkbW9uZDEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0
# aW9uMS0wKwYDVQQLEyRNaWNyb3NvZnQgSXJlbGFuZCBPcGVyYXRpb25zIExpbWl0
# ZWQxJzAlBgNVBAsTHm5TaGllbGQgVFNTIEVTTjoyRDFBLTA1RTAtRDk0NzElMCMG
# A1UEAxMcTWljcm9zb2Z0IFRpbWUtU3RhbXAgU2VydmljZaIjCgEBMAcGBSsOAwIa
# AxUA74B+BZVincdKNDfX/wQ7r43ctXiggYMwgYCkfjB8MQswCQYDVQQGEwJVUzET
# MBEGA1UECBMKV2FzaGluZ3RvbjEQMA4GA1UEBxMHUmVkbW9uZDEeMBwGA1UEChMV
# TWljcm9zb2Z0IENvcnBvcmF0aW9uMSYwJAYDVQQDEx1NaWNyb3NvZnQgVGltZS1T
# dGFtcCBQQ0EgMjAxMDANBgkqhkiG9w0BAQsFAAIFAO7G/nIwIhgPMjAyNjEyMTEy
# MjU3NTRaGA8yMDI2MTIxMjIyNTc1NFowdzA9BgorBgEEAYRZCgQBMS8wLTAKAgUA
# 7sb+cgIBADAKAgEAAgIEOAIB/zAHAgEAAgISVjAKAgUA7shP8gIBADA2BgorBgEE
# AYRZCgQCMSgwJjAMBgorBgEEAYRZCgMCoAowCAIBAAIDB6EgoQowCAIBAAIDAYag
# MA0GCSqGSIb3DQEBCwUAA4IBAQBbpVlJd4rbL5sm+hJeRRqE8wIkWlRNV+1evPx4
# kBL4d/7/8+OL3e0TgfSoxst6SL+uAkpK4FhOYAROiXMZtpDC3ONy003fFNY6/6BN
# SFoloAGrmKiDuwzlHIRiGNAQC/JVCXBt2LC9D9B7ksaHbscwqpod98XddQ+tjueG
# z+eR8nAIBJbQDSOJYaNDjDN3+b1rTQyJTePNEBNzyGXZ6/5q8eZczILxPQeIVSW6
# 0R3UZBnCeRpc4jSekrZiZC97s26eTafGNVTR5g5mOqjDeFN5bFn+gqfzcwEb1RnL
# 5xMTWqPoya3DC41KP1/dc4i2yEQb58LFkUlxowP0VIwiJEz8MYIEDTCCBAkCAQEw
# gZMwfDELMAkGA1UEBhMCVVMxEzARBgNVBAgTCldhc2hpbmd0b24xEDAOBgNVBAcT
# B1JlZG1vbmQxHjAcBgNVBAoTFU1pY3Jvc29mdCBDb3Jwb3JhdGlvbjEmMCQGA1UE
# AxMdTWljcm9zb2Z0IFRpbWUtU3RhbXAgUENBIDIwMTACEzMAAAI3pB13SYKcdwYA
# AQAAAjcwDQYJYIZIAWUDBAIBBQCgggFKMBoGCSqGSIb3DQEJAzENBgsqhkiG9w0B
# CRABBDAvBgkqhkiG9w0BCQQxIgQgJ7l3d3sq6BHvQH76rvr4Nwks2tQSpaTs6lHz
# qP2fJLkwgfoGCyqGSIb3DQEJEAIvMYHqMIHnMIHkMIG9BCBQT0oArWPGTDfOHeKT
# KAbqzK9WDbGwLQrUj33wter19TCBmDCBgKR+MHwxCzAJBgNVBAYTAlVTMRMwEQYD
# VQQIEwpXYXNoaW5ndG9uMRAwDgYDVQQHEwdSZWRtb25kMR4wHAYDVQQKExVNaWNy
# b3NvZnQgQ29ycG9yYXRpb24xJjAkBgNVBAMTHU1pY3Jvc29mdCBUaW1lLVN0YW1w
# IFBDQSAyMDEwAhMzAAACN6Qdd0mCnHcGAAEAAAI3MCIEIEaJ1nkN/t3tUc/mDOwk
# VkolcmrtcFjq3r6KOvS1hnetMA0GCSqGSIb3DQEBCwUABIICAJ8qb7tBQX5RVzMz
# 5GfIhJqPvT8rE98Sol7dxHg9Kv3jlPeV0vIEcbe65okPv0UWJmGi0S/MH9L614FH
# sJ8rV+jg4icBlMysR8G1wxvN6FCn2NundSAkG8bybOt2yBHm/ESNTTqFc+4I13q8
# n0wgBf4vJAcoOwszLAzKL5Gz3UIdbyc0TLIOewgmqDCgaZ4WUDlKeknGUwlSQncl
# OTf9SSHORDn5TdCE5DKOTiVxj0w/RkZzoFsgffta8tJ8kW8fQq/sHNP9NYwqUd39
# UuvozfgFljQ9PnFbworViKOElDgKpri2H+62DYI3QQYKuKZ8ct8VQb3AwRzRhm7t
# G/sRbz8JYUb0lQkwy44PgabUMxVlbdDhm4vLvHO1QOH9OHd7RhQPn2K17Dz8ElFv
# 6KEnMza9hpFuU8ROCsTqKUJ7cg59vT0YL2p+spYLADY5BAauzS/BEOdV+GoeL7QD
# 3ndc6MkGLxJVV8yCz38AaI7rUzZuFjwFZlMQHGgKyn9MoCC4ysXXVzWCLq1RyDKu
# +6fefcGiiqI7ochNkJXEFFxWci3KcRB9WnUwUAG0oet7XiFHKMA6uryvpV4O9HIX
# RRCOxC0jwAke2dCPo+v+YFJFOuQhaHO7C1FKxvZ/SqYBuvDR6AJymAN3ednDQkH1
# 1u+OVJgi0T6FfubZPdPQTVfCOnm3
# SIG # End signature block
