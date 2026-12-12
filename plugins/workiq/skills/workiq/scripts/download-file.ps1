#Requires -Version 7.2

[CmdletBinding()]
param(
    [string] $ContentUrl,

    [string] $OutFile,

    [Nullable[long]] $ExpectedBytes,

    [string] $AccessToken,

    # Accepted for backward compatibility; transfers always use the public WorkIQ origin.
    [ValidateSet('Production')]
    [string] $Environment = 'Production',

    [ValidateLength(1, 256)]
    [ValidatePattern('^[\x21-\x7e]+$')]
    [string] $TargetPartition,

    [switch] $Overwrite,

    [switch] $NonInteractive,

    [switch] $DeviceCode,

    [switch] $Logout
)

. (Join-Path $PSScriptRoot 'workiq-file-common.ps1') -Capability Read

function Resolve-OutputPath {
    param([string] $Value)

    if ([string]::IsNullOrWhiteSpace($Value) -or (Test-ControlCharacter $Value)) {
        Throw-TransferError 'NOT_WRITABLE' 'The output path is invalid.'
    }

    $fullPath = Resolve-TransferFileSystemPath $Value
    $parent = [IO.Path]::GetDirectoryName($fullPath)
    if (-not [IO.Directory]::Exists($parent)) {
        Throw-TransferError 'NOT_WRITABLE' 'The output directory does not exist.'
    }

    for ($current = $parent; -not [string]::IsNullOrWhiteSpace($current); $current = [IO.Path]::GetDirectoryName($current)) {
        $item = Get-Item -LiteralPath $current -Force
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            Throw-TransferError 'NOT_WRITABLE' 'The output path traverses a link.'
        }
    }

    if (Test-Path -LiteralPath $fullPath) {
        $item = Get-Item -LiteralPath $fullPath -Force
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or $item.PSIsContainer) {
            Throw-TransferError 'NOT_WRITABLE' 'The output path must be a regular file.'
        }
        if (-not $Overwrite) {
            Throw-TransferError 'TARGET_EXISTS' 'The output file exists. Use -Overwrite or another path.'
        }
    }

    return $fullPath
}

function Invoke-FileDownload {
    param(
        [Net.Http.HttpClient] $Client,
        [Uri] $Reference,
        [string] $Target,
        [long] $Size,
        [string] $Token
    )

    $temporary = [IO.Path]::Combine([IO.Path]::GetDirectoryName($Target), ".workiq-file-$([Guid]::NewGuid().ToString('N')).tmp")
    $deadline = [Threading.CancellationTokenSource]::new([TimeSpan]::FromMinutes(5))
    try {
        $request = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get, $Reference)
        $request.Headers.Authorization = [Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer', $Token)
        if (-not [string]::IsNullOrEmpty($TargetPartition)) {
            $request.Headers.Add('targetpartition', $TargetPartition)
        }

        try {
            $response = $Client.SendAsync($request, [Net.Http.HttpCompletionOption]::ResponseHeadersRead, $deadline.Token).GetAwaiter().GetResult()
        }
        finally {
            $request.Dispose()
        }

        try {
            if ($response.StatusCode -in @([Net.HttpStatusCode]::Unauthorized, [Net.HttpStatusCode]::Forbidden)) {
                Throw-TransferError 'AUTH_FAILED' 'WorkIQ rejected the authenticated file request. Do not retry with another identity or endpoint.'
            }
            if ($response.StatusCode -eq [Net.HttpStatusCode]::NotFound) {
                Throw-TransferError 'TICKET_UNAVAILABLE' 'The ticket is expired, unavailable, or belongs to a different caller. Check the preparation environment and caller; do not bypass a denial.'
            }
            if ($response.Headers.Location -or [int] $response.StatusCode -in 300..399) {
                Throw-TransferError 'DOWNLOAD_FAILED' 'Redirected file responses are not allowed.'
            }
            if ($response.StatusCode -ne [Net.HttpStatusCode]::OK -or
                $null -ne $response.Content.Headers.ContentRange) {
                Throw-TransferError 'DOWNLOAD_FAILED' "A complete download requires HTTP 200 without Content-Range; WorkIQ returned HTTP $([int] $response.StatusCode)."
            }
            if ($response.Content.Headers.ContentEncoding.Count -ne 0 -or
                ($null -ne $response.Content.Headers.ContentLength -and $response.Content.Headers.ContentLength -ne $Size)) {
                Throw-TransferError 'DOWNLOAD_FAILED' 'The response length or encoding does not match the prepared file.'
            }

            $source = $response.Content.ReadAsStreamAsync($deadline.Token).GetAwaiter().GetResult()
            $destination = $null
            try {
                $destination = [IO.FileStream]::new(
                    $temporary,
                    [IO.FileMode]::CreateNew,
                    [IO.FileAccess]::Write,
                    [IO.FileShare]::None,
                    65536,
                    [IO.FileOptions]::SequentialScan)
                $buffer = [byte[]]::new(65536)
                [long] $written = 0
                while (($count = $source.ReadAsync([Memory[byte]]::new($buffer), $deadline.Token).AsTask().GetAwaiter().GetResult()) -gt 0) {
                    if ($count -gt $Size - $written) {
                        Throw-TransferError 'DOWNLOAD_FAILED' 'The file response exceeded its prepared size.'
                    }
                    $destination.Write($buffer, 0, $count)
                    $written += $count
                }
                $destination.Flush($true)
            }
            finally {
                if ($null -ne $destination) {
                    $destination.Dispose()
                }
                $source.Dispose()
            }

            if ($written -ne $Size) {
                Throw-TransferError 'DOWNLOAD_FAILED' 'The file response was incomplete.'
            }

            $null = Resolve-OutputPath $Target
            [IO.File]::Move($temporary, $Target, [bool] $Overwrite)
            $hash = (Get-FileHash -LiteralPath $Target -Algorithm SHA256).Hash.ToLowerInvariant()
            [ordered] @{
                state = 'completed'
                path = $Target
                bytesWritten = $written
                contentType = [string] $response.Content.Headers.ContentType
                sha256 = $hash
            } | ConvertTo-Json -Compress
        }
        finally {
            $response.Dispose()
        }
    }
    catch [Net.Http.HttpRequestException], [IO.IOException], [OperationCanceledException] {
        Throw-TransferError 'DOWNLOAD_FAILED' 'The file transfer failed or timed out. No completed download was reported.'
    }
    finally {
        $deadline.Dispose()
        if (Test-Path -LiteralPath $temporary) {
            Remove-Item -LiteralPath $temporary -Force
        }
    }
}

if ($Logout) {
    if (-not [string]::IsNullOrWhiteSpace($ContentUrl) -or
        -not [string]::IsNullOrWhiteSpace($OutFile) -or
        $null -ne $ExpectedBytes -or
        -not [string]::IsNullOrWhiteSpace($AccessToken) -or
        -not [string]::IsNullOrEmpty($TargetPartition) -or
        $Overwrite -or
        $NonInteractive -or
        $DeviceCode) {
        Throw-TransferError 'INVALID_ARGUMENT' 'Use -Logout without download or authentication parameters.'
    }

    Remove-AuthCache
    [ordered] @{
        state = 'logged_out'
        credentialStore = Get-CacheBackend
    } | ConvertTo-Json -Compress
    return
}

if ([string]::IsNullOrWhiteSpace($ContentUrl) -or [string]::IsNullOrWhiteSpace($OutFile) -or
    $null -eq $ExpectedBytes -or $ExpectedBytes -lt 0) {
    Throw-TransferError 'INVALID_ARGUMENT' 'ContentUrl, OutFile, and a nonnegative ExpectedBytes value are required for a download.'
}
if ($NonInteractive -and $DeviceCode) {
    Throw-TransferError 'INVALID_ARGUMENT' 'Device-code sign-in is interactive and cannot be combined with -NonInteractive.'
}

$reference = Resolve-ContentUrl $ContentUrl
$target = Resolve-OutputPath $OutFile
Write-Verbose "WorkIQ endpoint: $($reference.GetLeftPart([UriPartial]::Authority))"
$token = Get-WorkIqToken $AccessToken
$handler = [Net.Http.HttpClientHandler]::new()
$handler.AllowAutoRedirect = $false
$handler.UseCookies = $false
$handler.AutomaticDecompression = [Net.DecompressionMethods]::None
$client = [Net.Http.HttpClient]::new($handler)
$client.Timeout = [TimeSpan]::FromMinutes(5)

try {
    Invoke-FileDownload -Client $client -Reference $reference -Target $target -Size $ExpectedBytes -Token $token
}
finally {
    $client.Dispose()
    $handler.Dispose()
}

# SIG # Begin signature block
# MIInbgYJKoZIhvcNAQcCoIInXzCCJ1sCAQExDzANBglghkgBZQMEAgEFADB5Bgor
# BgEEAYI3AgEEoGswaTA0BgorBgEEAYI3AgEeMCYCAwEAAAQQH8w7YFlLCE63JNLG
# KX7zUQIBAAIBAAIBAAIBAAIBADAxMA0GCWCGSAFlAwQCAQUABCATDcMxR8Tmg8Ti
# GJyT2XbOo5+rLmLGB1JQ5V3OR7cgeqCCDMkwggYEMIID7KADAgECAhMzAAACHPrN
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
# Ql0v4q8J/AUmQN5W4n101cY2L4A7GTQG1h32HHAvfQESWP0xghn7MIIZ9wIBATBu
# MFcxCzAJBgNVBAYTAlVTMR4wHAYDVQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24x
# KDAmBgNVBAMTH01pY3Jvc29mdCBDb2RlIFNpZ25pbmcgUENBIDIwMjQCEzMAAAIc
# +s3Fm+gvfsQAAAAAAhwwDQYJYIZIAWUDBAIBBQCgga4wGQYJKoZIhvcNAQkDMQwG
# CisGAQQBgjcCAQQwHAYKKwYBBAGCNwIBCzEOMAwGCisGAQQBgjcCARUwLwYJKoZI
# hvcNAQkEMSIEIN4VcS7SlPgch0Mn8r7bHEFyBJHvEUxQ0Kz7h1nBfiidMEIGCisG
# AQQBgjcCAQwxNDAyoBSAEgBNAGkAYwByAG8AcwBvAGYAdKEagBhodHRwOi8vd3d3
# Lm1pY3Jvc29mdC5jb20wDQYJKoZIhvcNAQEBBQAEggEAbc8up0QrfIA2HRS2wMGX
# 5gMam/BTKujCmeVprA7hYQYqJp7jxHDBFuR93zLshOjBvUS6AdzipNfJT99H1UNB
# kN0cU+1/oKT4AO/k96qyfaUwAADr5/DIQjaAVXsC/ANWNcmpSbk8DqlJeVptB3Uc
# xopZxBXVFEz2Rdb8gQI76GPDenaUlPqTnqhOD9CNpUhNQrTypjUu735lgojWkdxo
# HMyzveZZ2adezq49vlmwi1blx+6mKWeqVXfNStStz1T6UbATnKr9oRypZ64SyQje
# K9bgK72oO+Op2osfSW4G+MPLtwHxweugDkWUVkh6wggcmctQvD6WRwRirc+hoYjP
# 4qGCF60wghepBgorBgEEAYI3AwMBMYIXmTCCF5UGCSqGSIb3DQEHAqCCF4YwgheC
# AgEDMQ8wDQYJYIZIAWUDBAIBBQAwggFaBgsqhkiG9w0BCRABBKCCAUkEggFFMIIB
# QQIBAQYKKwYBBAGEWQoDATAxMA0GCWCGSAFlAwQCAQUABCAvwW9amdyiEiHQG1La
# /2cfwRZItpT/eVTG9eYQezkSDwIGawHWwpSDGBMyMDI2MTIxMjAwMjAxNC40MDFa
# MASAAgH0oIHZpIHWMIHTMQswCQYDVQQGEwJVUzETMBEGA1UECBMKV2FzaGluZ3Rv
# bjEQMA4GA1UEBxMHUmVkbW9uZDEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0
# aW9uMS0wKwYDVQQLEyRNaWNyb3NvZnQgSXJlbGFuZCBPcGVyYXRpb25zIExpbWl0
# ZWQxJzAlBgNVBAsTHm5TaGllbGQgVFNTIEVTTjo1OTFBLTA1RTAtRDk0NzElMCMG
# A1UEAxMcTWljcm9zb2Z0IFRpbWUtU3RhbXAgU2VydmljZaCCEfswggcoMIIFEKAD
# AgECAhMzAAACOPeExYQrvuTkAAEAAAI4MA0GCSqGSIb3DQEBCwUAMHwxCzAJBgNV
# BAYTAlVTMRMwEQYDVQQIEwpXYXNoaW5ndG9uMRAwDgYDVQQHEwdSZWRtb25kMR4w
# HAYDVQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xJjAkBgNVBAMTHU1pY3Jvc29m
# dCBUaW1lLVN0YW1wIFBDQSAyMDEwMB4XDTI2MTAxNTE4Mzc0N1oXDTI4MDExMTE4
# Mzc0N1owgdMxCzAJBgNVBAYTAlVTMRMwEQYDVQQIEwpXYXNoaW5ndG9uMRAwDgYD
# VQQHEwdSZWRtb25kMR4wHAYDVQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xLTAr
# BgNVBAsTJE1pY3Jvc29mdCBJcmVsYW5kIE9wZXJhdGlvbnMgTGltaXRlZDEnMCUG
# A1UECxMeblNoaWVsZCBUU1MgRVNOOjU5MUEtMDVFMC1EOTQ3MSUwIwYDVQQDExxN
# aWNyb3NvZnQgVGltZS1TdGFtcCBTZXJ2aWNlMIICIjANBgkqhkiG9w0BAQEFAAOC
# Ag8AMIICCgKCAgEA2MOivQEGtNYbHgPy00WxDXNmTiCuVc4GmuX93fCp++unuNZb
# Jiapk46/m7ew099uVq+gGyxjONiUyhtz2RT7nUeZJfH+XRdestUV+ARUZKwfza81
# YtaoCggv2b6G74j2xjv+Vlzjghxm52ur6th3/O3x/QP01fU48MNYhzmWSt89Poo8
# RfazS22BbccRgznMI//jSlcj9O3EnmJiwvN2WYpdJQ11nKZlJv8P+kBPdDp80IT5
# ew1ESWdIVol/IdOQ0RiMEkLG9dEU2LyAj/DUDLw3DHrjev+TdhJJ3UloT0orv/0D
# ic2onOLqKtV56HC/tzrEYNMbJU6PCfQ4jmd6S+wfp+QP0xk95evu7OJ331eYmKCe
# ANmI/vkFS1R72sEcQr5kUKLgY+7ZgLVTm88hHb7W3bLVn+2mPta49ZYQoap2mJHT
# WA8EaMVUh8hX/WTAvDyCD6ImqPWtEQFS40ZyTIrZkCiwnhY+3Pg1HmEfrFHsBuHv
# AVQlKel6x/NPAHPnysDtlLlJWfFbVPZ76pCA9X0DKMQZq9a/wJtdK7ij7TVXn+3F
# DPt3h1PPJbazRkrkNfI/ZxG+0ZsRXHhZ+LjgMaIfNru6h70Qis5p9shoXniwDBqE
# 6FLM44OUyYCaIdu7lR61s0QPD4zxoudVtMSK9Trzi/St5ljBwIpoUKv1wTECAwEA
# AaOCAUkwggFFMB0GA1UdDgQWBBRNlXqM3IU6RTBleg/8dkZfV0LsujAfBgNVHSME
# GDAWgBSfpxVdAF5iXYP05dJlpxtTNRnpcjBfBgNVHR8EWDBWMFSgUqBQhk5odHRw
# Oi8vd3d3Lm1pY3Jvc29mdC5jb20vcGtpb3BzL2NybC9NaWNyb3NvZnQlMjBUaW1l
# LVN0YW1wJTIwUENBJTIwMjAxMCgxKS5jcmwwbAYIKwYBBQUHAQEEYDBeMFwGCCsG
# AQUFBzAChlBodHRwOi8vd3d3Lm1pY3Jvc29mdC5jb20vcGtpb3BzL2NlcnRzL01p
# Y3Jvc29mdCUyMFRpbWUtU3RhbXAlMjBQQ0ElMjAyMDEwKDEpLmNydDAMBgNVHRMB
# Af8EAjAAMBYGA1UdJQEB/wQMMAoGCCsGAQUFBwMIMA4GA1UdDwEB/wQEAwIHgDAN
# BgkqhkiG9w0BAQsFAAOCAgEAYOPgwQS3fsWuTAjWtVEfANixy5SxCbC0tCBEuTHH
# r17RVpCrxUtLq+medVrelcLCe2nlnCtsb8wAmt8S0A7NjTBUp8TAMgqTTeW+ILam
# zRZhAtCtk9mvlzPGn29flXKNiV7Ag39A5LH97/2MbKG2KprF6F1BUtQO0Lw6Vg0T
# U9tZh3weqDzBp5M+WY0tV9cj9hTO9A9RnJNWjLkVW5+a1igErtUaPEj7j6jtT7MJ
# iecBO7Me1uMf8dU1lzdyX60S2nsVlHgSi/g6LQbZvIUYNwcWPWDIBloPxXS5uXdr
# Hen4nd33GYsszLBUo/WNy+rxdWwGkPyMFeZDMEnMfFpW6U2S+rWvY2cTGkOi0x7K
# 6b24eHNXBXJDahLfwV4g+11y2uKVJqhlpJrrCJb6FtCb8TMuzaDh5LVPkjVwhRJW
# dCbJ4NuqRawgVQ0uejIFdqQtkFXRq3ZoePoNym1vAm0P1/r2rmpiXlTuk8B/sUxa
# f/9VCa0VV3lBeoYZh+1j6ODgbZpymM8FcZtkDt4NDzXTQTbhceBZR0Og0v50IIAL
# inMkFfOehpsHA6YAHQTaAZja3VXs0GWuCfguVo3S7gXiFJGij34VSfreEZHNocpO
# rj6mKmDto+Wn4m2KQFPJn5fZAe3b2i2/WNnIroOCxRMI24NkJpRc+9e/vSk2ai1S
# piEwggdxMIIFWaADAgECAhMzAAAAFcXna54Cm0mZAAAAAAAVMA0GCSqGSIb3DQEB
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
# RNGQ8cirOoo6CGJ/2XBjU02N7oJtpQUQwXEGahC0HVUzWLOhcGbyoYIDVjCCAj4C
# AQEwggEBoYHZpIHWMIHTMQswCQYDVQQGEwJVUzETMBEGA1UECBMKV2FzaGluZ3Rv
# bjEQMA4GA1UEBxMHUmVkbW9uZDEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0
# aW9uMS0wKwYDVQQLEyRNaWNyb3NvZnQgSXJlbGFuZCBPcGVyYXRpb25zIExpbWl0
# ZWQxJzAlBgNVBAsTHm5TaGllbGQgVFNTIEVTTjo1OTFBLTA1RTAtRDk0NzElMCMG
# A1UEAxMcTWljcm9zb2Z0IFRpbWUtU3RhbXAgU2VydmljZaIjCgEBMAcGBSsOAwIa
# AxUAXPgoYQ+rQcHbG0c5gV8e8Qwz2+WggYMwgYCkfjB8MQswCQYDVQQGEwJVUzET
# MBEGA1UECBMKV2FzaGluZ3RvbjEQMA4GA1UEBxMHUmVkbW9uZDEeMBwGA1UEChMV
# TWljcm9zb2Z0IENvcnBvcmF0aW9uMSYwJAYDVQQDEx1NaWNyb3NvZnQgVGltZS1T
# dGFtcCBQQ0EgMjAxMDANBgkqhkiG9w0BAQsFAAIFAO7GsO8wIhgPMjAyNjEyMTEx
# NzI3MTFaGA8yMDI2MTIxMjE3MjcxMVowdDA6BgorBgEEAYRZCgQBMSwwKjAKAgUA
# 7saw7wIBADAHAgEAAgIauDAHAgEAAgITJzAKAgUA7sgCbwIBADA2BgorBgEEAYRZ
# CgQCMSgwJjAMBgorBgEEAYRZCgMCoAowCAIBAAIDB6EgoQowCAIBAAIDAYagMA0G
# CSqGSIb3DQEBCwUAA4IBAQByZLag5NSnOG0B4KlBeXpZcN2xQ5NAn+NNIjHgjIbb
# WfMXCww0U16CWUeyjT7IqDs6qxnGV9Z2k9Wmou18PKEnRbQqngzKF0qm1l6GPyQC
# xHKdUEeZ7aJ1Nq0gHnm/Lpok2fv/GUWbOLa4QD7UAbTM5FzKAqsybw5A8iGTCgXX
# S/gsafu0wA0UsCiCoxITmqfaoXdwPB/j/eSVayRBNOSIW8wLiU0tMepl+EsRTSzt
# VbHo0rrbmcP+ZZ3xkugKxD+Ues+4YeolnRKxERsNRrOycyc6Sy+tFFcvzhOXT54S
# vdDBE8lw4tcwpNqvvdrVtfyPLD83LoLcAwBWe8AxZPbvMYIEDTCCBAkCAQEwgZMw
# fDELMAkGA1UEBhMCVVMxEzARBgNVBAgTCldhc2hpbmd0b24xEDAOBgNVBAcTB1Jl
# ZG1vbmQxHjAcBgNVBAoTFU1pY3Jvc29mdCBDb3Jwb3JhdGlvbjEmMCQGA1UEAxMd
# TWljcm9zb2Z0IFRpbWUtU3RhbXAgUENBIDIwMTACEzMAAAI494TFhCu+5OQAAQAA
# AjgwDQYJYIZIAWUDBAIBBQCgggFKMBoGCSqGSIb3DQEJAzENBgsqhkiG9w0BCRAB
# BDAvBgkqhkiG9w0BCQQxIgQg4CrNmFr6fXIEf077AaDR5p8Io6Xr74oo51/L73Ol
# LuYwgfoGCyqGSIb3DQEJEAIvMYHqMIHnMIHkMIG9BCAOesQgNA6qoTu39dvD8EPu
# t6/Kf62NgdKuWPGLWwnitTCBmDCBgKR+MHwxCzAJBgNVBAYTAlVTMRMwEQYDVQQI
# EwpXYXNoaW5ndG9uMRAwDgYDVQQHEwdSZWRtb25kMR4wHAYDVQQKExVNaWNyb3Nv
# ZnQgQ29ycG9yYXRpb24xJjAkBgNVBAMTHU1pY3Jvc29mdCBUaW1lLVN0YW1wIFBD
# QSAyMDEwAhMzAAACOPeExYQrvuTkAAEAAAI4MCIEIDDzGNCBBlZ/ogezi5xJ6KUP
# DV1uJViPohebv9rnE8/MMA0GCSqGSIb3DQEBCwUABIICAAWGEeb4cF3ZHWrBDh+P
# dIhEwwHDKm6X0EGNDTQo72o2/5z8ph8ug7EW8cx4KAoSCGdsETYlujCWkLTC/XmP
# 3SD7RhEvCiA0erRuxM5NxXYQKDccXcu/1CD5EGIerwayjf8K2T/a6zjAgxLbwdsw
# tICu5hX0alIs0rJdW4WG+Q7ztiMlDSBtYe8RAq4/jNpOW6tayqFSZRRyHIouAxdk
# 9PMza8NI2le4MaKvycRW4j5i5defl21Aja7sYEj9ouwvErkQ7r2aPkUgW6LnrwFO
# VOXyKRDDU+96p50ZM2vxUls37gcQCetkA+5KEvP40vL0zJXbVca7syD/4d8AC/fS
# RBpunNdMMMvr68b8Zj3chZsGSMsPspX638EKrcLbr0azk9ik0iyoV0aYax32So+z
# VdUEHC1qV8E48GdmPiwUB7m6x53hgoeq611vJWa6McPjpgpWw5mWOBIDp2MQAFQq
# WqY4Zm+Mgb2TBrx0MvNU2t6r8TVEHY5V7krhK82mvVTxqukMB30m+8lnAyCSVsvy
# DEBkCHn4UffeEwENzjwax3eELLRuogFwgMiFd8zTtFwdIHphTMxpsnzy30DRsQUY
# 5CH4SLTMiuuhupN449QVBoLKAnc5xFUDd1q1ffWNYz+YG0lPc8aWVU5SjMtGXHSV
# KxRJ3PIh+QOhBd9R4awQir+I
# SIG # End signature block
