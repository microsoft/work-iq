#Requires -Version 7.2

param(
    [ValidateSet('Read', 'Act')]
    [string] $Capability = 'Read',

    [ValidateSet('File', 'Artifact')]
    [string] $Resource = 'File'
)

$ErrorActionPreference = 'Stop'
$clientId = 'ba081686-5d24-4bc6-a0d6-d034ecffed87'
$authorizeUrl = 'https://login.microsoftonline.com/common/oauth2/v2.0/authorize'
$tokenUrl = 'https://login.microsoftonline.com/common/oauth2/v2.0/token'
$deviceCodeUrl = 'https://login.microsoftonline.com/common/oauth2/v2.0/devicecode'
$scope = if ($Resource -eq 'Artifact') {
    'api://workiq.svc.cloud.microsoft/.default offline_access openid profile'
}
else {
    "api://workiq.svc.cloud.microsoft/WorkIQ.$Capability offline_access openid profile"
}
$cacheService = if ($Resource -eq 'Artifact') { 'workiq-artifact-downloader' } else { 'workiq-file-downloader' }
$publicOrigin = 'https://workiq.svc.cloud.microsoft'

function Resolve-TransferFileSystemPath {
    param(
        [string] $Value,
        [string] $ErrorCode = 'NOT_WRITABLE'
    )

    $provider = $null
    $drive = $null
    try {
        $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath(
            $Value, [ref] $provider, [ref] $drive)
    }
    catch {
        Throw-TransferError $ErrorCode 'The path could not be resolved.'
    }

    if ($provider.Name -ne 'FileSystem') {
        Throw-TransferError $ErrorCode 'The path must use the FileSystem provider.'
    }

    return $resolved
}

function Throw-TransferError {
    param([string] $Code, [string] $Message)

    throw "[$Code] $Message"
}

function Test-ControlCharacter {
    param([string] $Value)

    foreach ($character in $Value.ToCharArray()) {
        if ([char]::IsControl($character)) {
            return $true
        }
    }

    return $false
}

function Resolve-TransferUrl {
    param([string] $Value, [switch] $Status)

    $origin = $publicOrigin
    if ($Value.StartsWith('/') -and -not $Value.StartsWith('//')) {
        $Value = $origin + $Value
    }

    $uri = $null
    if (-not [Uri]::TryCreate($Value, [UriKind]::Absolute, [ref] $uri) -or
        $uri.Scheme -ne 'https' -or
        -not $uri.IsDefaultPort -or
        $uri.UserInfo.Length -ne 0 -or
        $uri.Fragment.Length -ne 0 -or
        (Test-ControlCharacter $Value) -or
        $Value.Contains('\')) {
        Throw-TransferError 'INVALID_REFERENCE' 'The content URL is not a valid HTTPS WorkIQ URL.'
    }

    if ($uri.GetLeftPart([UriPartial]::Authority) -cne $origin) {
        Throw-TransferError 'INVALID_REFERENCE' 'The content URL does not belong to the public WorkIQ origin.'
    }

    if ($Value -cne $origin + $uri.PathAndQuery) {
        Throw-TransferError 'INVALID_REFERENCE' 'The content URL contains an alternate URL spelling.'
    }

    $pattern = if ($Status) { '^/api/(beta|v1)/files/[A-Za-z0-9_-]+$' }
        else { '^/api/(beta|v1)/files/[A-Za-z0-9_-]+/content$' }
    if ($uri.Query.Length -ne 0 -or $uri.AbsolutePath -cnotmatch $pattern) {
        Throw-TransferError 'INVALID_REFERENCE' 'Only a returned WorkIQ file-transfer ticket URL is allowed.'
    }

    return $uri
}

function Resolve-ContentUrl {
    param([string] $Value)
    return Resolve-TransferUrl $Value
}

function Resolve-StatusUrl {
    param([string] $Value)
    return Resolve-TransferUrl $Value -Status
}

function ConvertTo-Base64Url {
    param([byte[]] $Bytes)

    return [Convert]::ToBase64String($Bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_')
}

function Get-CacheBackend {
    if ($IsWindows) {
        return 'WindowsDpapi'
    }
    if ($IsMacOS) {
        return 'MacOSKeychain'
    }
    if ($IsLinux -and $null -ne (Get-Command secret-tool -ErrorAction SilentlyContinue)) {
        return 'LinuxSecretService'
    }

    return 'None'
}

function Get-WindowsCacheFile {
    $baseDirectory = if ([string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
        [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    }
    else {
        $env:LOCALAPPDATA
    }
    return Join-Path (Join-Path $baseDirectory $cacheService) 'auth.dat'
}

function Initialize-MacOSKeychain {
    if ($null -ne ('MacOSKeychainNative' -as [type])) {
        return
    }

    Add-Type -Language CSharp -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class MacOSKeychainNative
{
    private const int Success = 0;
    private const int ItemNotFound = -25300;

    [DllImport("/System/Library/Frameworks/Security.framework/Security")]
    private static extern int SecKeychainFindGenericPassword(
        IntPtr keychainOrArray,
        uint serviceNameLength,
        byte[] serviceName,
        uint accountNameLength,
        byte[] accountName,
        out uint passwordLength,
        out IntPtr passwordData,
        out IntPtr itemRef);

    [DllImport("/System/Library/Frameworks/Security.framework/Security")]
    private static extern int SecKeychainAddGenericPassword(
        IntPtr keychain,
        uint serviceNameLength,
        byte[] serviceName,
        uint accountNameLength,
        byte[] accountName,
        uint passwordLength,
        byte[] passwordData,
        out IntPtr itemRef);

    [DllImport("/System/Library/Frameworks/Security.framework/Security")]
    private static extern int SecKeychainItemModifyAttributesAndData(
        IntPtr itemRef,
        IntPtr attributes,
        uint dataLength,
        byte[] data);

    [DllImport("/System/Library/Frameworks/Security.framework/Security")]
    private static extern int SecKeychainItemDelete(IntPtr itemRef);

    [DllImport("/System/Library/Frameworks/Security.framework/Security")]
    private static extern int SecKeychainItemFreeContent(IntPtr attributes, IntPtr data);

    [DllImport("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")]
    private static extern void CFRelease(IntPtr value);

    public static void Write(string service, string account, string value)
    {
        byte[] serviceBytes = Encoding.UTF8.GetBytes(service);
        byte[] accountBytes = Encoding.UTF8.GetBytes(account);
        byte[] valueBytes = Encoding.UTF8.GetBytes(value);
        IntPtr itemRef = IntPtr.Zero;
        IntPtr existingData = IntPtr.Zero;
        uint existingLength = 0;

        try
        {
            int status = SecKeychainFindGenericPassword(
                IntPtr.Zero,
                (uint)serviceBytes.Length,
                serviceBytes,
                (uint)accountBytes.Length,
                accountBytes,
                out existingLength,
                out existingData,
                out itemRef);

            if (status == Success)
            {
                status = SecKeychainItemModifyAttributesAndData(
                    itemRef,
                    IntPtr.Zero,
                    (uint)valueBytes.Length,
                    valueBytes);
            }
            else if (status == ItemNotFound)
            {
                status = SecKeychainAddGenericPassword(
                    IntPtr.Zero,
                    (uint)serviceBytes.Length,
                    serviceBytes,
                    (uint)accountBytes.Length,
                    accountBytes,
                    (uint)valueBytes.Length,
                    valueBytes,
                    out itemRef);
            }

            if (status != Success)
            {
                throw new InvalidOperationException($"Keychain write failed with status {status}.");
            }
        }
        finally
        {
            if (existingData != IntPtr.Zero)
            {
                SecKeychainItemFreeContent(IntPtr.Zero, existingData);
            }

            if (itemRef != IntPtr.Zero)
            {
                CFRelease(itemRef);
            }

            Array.Clear(valueBytes, 0, valueBytes.Length);
        }
    }

    public static string Read(string service, string account)
    {
        byte[] serviceBytes = Encoding.UTF8.GetBytes(service);
        byte[] accountBytes = Encoding.UTF8.GetBytes(account);
        IntPtr itemRef = IntPtr.Zero;
        IntPtr passwordData = IntPtr.Zero;
        uint passwordLength = 0;

        try
        {
            int status = SecKeychainFindGenericPassword(
                IntPtr.Zero,
                (uint)serviceBytes.Length,
                serviceBytes,
                (uint)accountBytes.Length,
                accountBytes,
                out passwordLength,
                out passwordData,
                out itemRef);
            if (status == ItemNotFound)
            {
                return null;
            }

            if (status != Success)
            {
                throw new InvalidOperationException($"Keychain read failed with status {status}.");
            }

            byte[] valueBytes = new byte[checked((int)passwordLength)];
            try
            {
                Marshal.Copy(passwordData, valueBytes, 0, valueBytes.Length);
                return Encoding.UTF8.GetString(valueBytes);
            }
            finally
            {
                Array.Clear(valueBytes, 0, valueBytes.Length);
            }
        }
        finally
        {
            if (passwordData != IntPtr.Zero)
            {
                SecKeychainItemFreeContent(IntPtr.Zero, passwordData);
            }

            if (itemRef != IntPtr.Zero)
            {
                CFRelease(itemRef);
            }
        }
    }

    public static void Delete(string service, string account)
    {
        byte[] serviceBytes = Encoding.UTF8.GetBytes(service);
        byte[] accountBytes = Encoding.UTF8.GetBytes(account);
        IntPtr itemRef = IntPtr.Zero;
        IntPtr passwordData = IntPtr.Zero;
        uint passwordLength = 0;

        try
        {
            int status = SecKeychainFindGenericPassword(
                IntPtr.Zero,
                (uint)serviceBytes.Length,
                serviceBytes,
                (uint)accountBytes.Length,
                accountBytes,
                out passwordLength,
                out passwordData,
                out itemRef);
            if (status == ItemNotFound)
            {
                return;
            }

            if (status != Success)
            {
                throw new InvalidOperationException($"Keychain lookup failed with status {status}.");
            }

            status = SecKeychainItemDelete(itemRef);
            if (status != Success)
            {
                throw new InvalidOperationException($"Keychain delete failed with status {status}.");
            }
        }
        finally
        {
            if (passwordData != IntPtr.Zero)
            {
                SecKeychainItemFreeContent(IntPtr.Zero, passwordData);
            }

            if (itemRef != IntPtr.Zero)
            {
                CFRelease(itemRef);
            }
        }
    }
}
"@
}

function Save-RefreshToken {
    param([string] $RefreshToken)

    if ([string]::IsNullOrWhiteSpace($RefreshToken)) {
        return
    }

    $cache = [ordered] @{
        refresh_token = $RefreshToken
    } | ConvertTo-Json -Compress

    try {
        switch (Get-CacheBackend) {
            'WindowsDpapi' {
                $authFile = Get-WindowsCacheFile
                $authDirectory = [IO.Path]::GetDirectoryName($authFile)
                if (-not (Test-Path -LiteralPath $authDirectory)) {
                    New-Item -ItemType Directory -Path $authDirectory -Force | Out-Null
                }

                $secureCache = [Security.SecureString]::new()
                try {
                    for ($index = 0; $index -lt $cache.Length; $index++) {
                        $secureCache.AppendChar($cache[$index])
                    }
                    $secureCache.MakeReadOnly()
                    $encrypted = ConvertFrom-SecureString -SecureString $secureCache
                }
                finally {
                    $secureCache.Dispose()
                }
                Set-Content -LiteralPath $authFile -Value $encrypted -Encoding ascii
            }
            'MacOSKeychain' {
                Initialize-MacOSKeychain
                [MacOSKeychainNative]::Write($cacheService, [Environment]::UserName, $cache)
            }
            'LinuxSecretService' {
                $secretTool = (Get-Command secret-tool -ErrorAction Stop).Source
                $cache | & $secretTool store --label='WorkIQ file downloader' service $cacheService
                if ($LASTEXITCODE -ne 0) {
                    throw 'Secret Service write failed.'
                }
            }
            'None' {
                Write-Verbose 'No supported secure credential store is available; the refresh token was not saved.'
            }
        }
    }
    catch {
        Write-Warning 'The sign-in succeeded, but the refresh token could not be saved in the platform credential store.'
    }
}

function Read-RefreshToken {
    try {
        $cache = switch (Get-CacheBackend) {
            'WindowsDpapi' {
                $authFile = Get-WindowsCacheFile
                if (-not (Test-Path -LiteralPath $authFile)) {
                    return $null
                }

                $secureValue = (Get-Content -LiteralPath $authFile -Raw).Trim() | ConvertTo-SecureString
                $valuePointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureValue)
                try {
                    [Runtime.InteropServices.Marshal]::PtrToStringBSTR($valuePointer)
                }
                finally {
                    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($valuePointer)
                }
            }
            'MacOSKeychain' {
                Initialize-MacOSKeychain
                [MacOSKeychainNative]::Read($cacheService, [Environment]::UserName)
            }
            'LinuxSecretService' {
                $secretTool = (Get-Command secret-tool -ErrorAction Stop).Source
                $value = & $secretTool lookup service $cacheService 2>$null
                if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($value)) {
                    return $null
                }
                $value
            }
            'None' {
                return $null
            }
        }

        return ($cache | ConvertFrom-Json).refresh_token
    }
    catch {
        Write-Verbose 'The cached WorkIQ credential could not be read.'
        return $null
    }
}

function Remove-AuthCache {
    try {
        switch (Get-CacheBackend) {
            'WindowsDpapi' {
                $authFile = Get-WindowsCacheFile
                if (Test-Path -LiteralPath $authFile) {
                    Remove-Item -LiteralPath $authFile -Force
                }
            }
            'MacOSKeychain' {
                Initialize-MacOSKeychain
                [MacOSKeychainNative]::Delete($cacheService, [Environment]::UserName)
            }
            'LinuxSecretService' {
                $secretTool = (Get-Command secret-tool -ErrorAction Stop).Source
                & $secretTool clear service $cacheService 2>$null
                if ($LASTEXITCODE -ne 0) {
                    throw 'Secret Service delete failed.'
                }
            }
        }
    }
    catch {
        Throw-TransferError 'LOGOUT_FAILED' 'The cached credential could not be removed from the platform credential store.'
    }
}

function Open-SystemBrowser {
    param([string] $Url)

    try {
        if ($IsWindows) {
            Start-Process $Url | Out-Null
            return $true
        }
        if ($IsMacOS) {
            & /usr/bin/open $Url
            return $LASTEXITCODE -eq 0
        }
        if ($IsLinux) {
            $isWsl = -not [string]::IsNullOrWhiteSpace($env:WSL_DISTRO_NAME) -or
                (Test-Path -LiteralPath '/proc/sys/fs/binfmt_misc/WSLInterop')
            if ($isWsl) {
                $wslView = Get-Command wslview -ErrorAction SilentlyContinue
                if ($null -ne $wslView) {
                    & $wslView.Source $Url
                    return $LASTEXITCODE -eq 0
                }

                $windowsShell = Get-Command cmd.exe -ErrorAction SilentlyContinue
                if ($null -ne $windowsShell) {
                    & $windowsShell.Source /c start '""' $Url
                    return $LASTEXITCODE -eq 0
                }
            }

            $xdgOpen = Get-Command xdg-open -ErrorAction SilentlyContinue
            if ($null -ne $xdgOpen) {
                & $xdgOpen.Source $Url
                return $LASTEXITCODE -eq 0
            }
        }
    }
    catch {
        return $false
    }

    return $false
}

function New-TokenResult {
    param([object] $TokenResponse)

    if ([string]::IsNullOrWhiteSpace($TokenResponse.access_token)) {
        Throw-TransferError 'AUTH_FAILED' 'Microsoft identity did not return an access token.'
    }

    Save-RefreshToken ([string] $TokenResponse.refresh_token)
    return [string] $TokenResponse.access_token
}

function Invoke-BrowserLogin {
    $verifierBytes = [byte[]]::new(32)
    [Security.Cryptography.RandomNumberGenerator]::Fill($verifierBytes)
    $verifier = ConvertTo-Base64Url $verifierBytes
    $challengeBytes = [Security.Cryptography.SHA256]::HashData([Text.Encoding]::ASCII.GetBytes($verifier))
    $challenge = ConvertTo-Base64Url $challengeBytes
    $stateBytes = [byte[]]::new(16)
    [Security.Cryptography.RandomNumberGenerator]::Fill($stateBytes)
    $state = ConvertTo-Base64Url $stateBytes

    $portListener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $portListener.Start()
    $port = $portListener.LocalEndpoint.Port
    $portListener.Stop()

    $redirectUrl = "http://localhost:$port/"
    $listener = [Net.HttpListener]::new()
    $listener.Prefixes.Add($redirectUrl)
    $tokenExchangeStarted = $false
    try {
        $listener.Start()
        $loginUrl =
            "$authorizeUrl`?client_id=$clientId" +
            '&response_type=code' +
            "&redirect_uri=$([Uri]::EscapeDataString($redirectUrl))" +
            '&response_mode=query' +
            "&scope=$([Uri]::EscapeDataString($scope))" +
            "&state=$state" +
            "&code_challenge=$challenge" +
            '&code_challenge_method=S256' +
            '&prompt=select_account'
        Write-Host 'Opening a browser to sign in to WorkIQ.'
        if (-not (Open-SystemBrowser $loginUrl)) {
            return $null
        }

        $contextTask = $listener.GetContextAsync()
        if (-not $contextTask.Wait([TimeSpan]::FromSeconds(120))) {
            Write-Warning 'The browser callback timed out; switching to device-code sign-in.'
            return $null
        }

        $context = $contextTask.GetAwaiter().GetResult()
        $query = $context.Request.QueryString
        $responseHtml = '<html><body><h3>WorkIQ sign-in complete.</h3>You can close this tab.</body></html>'
        $responseBytes = [Text.Encoding]::UTF8.GetBytes($responseHtml)
        $context.Response.ContentType = 'text/html'
        $context.Response.OutputStream.Write($responseBytes, 0, $responseBytes.Length)
        $context.Response.Close()

        if (-not [string]::IsNullOrWhiteSpace($query['error'])) {
            Throw-TransferError 'AUTH_FAILED' 'Microsoft identity sign-in was not completed.'
        }
        if ($query['state'] -cne $state) {
            Throw-TransferError 'AUTH_FAILED' 'Microsoft identity returned an invalid sign-in state.'
        }

        $code = $query['code']
        if ([string]::IsNullOrWhiteSpace($code)) {
            Throw-TransferError 'AUTH_FAILED' 'Microsoft identity did not return an authorization code.'
        }

        $tokenExchangeStarted = $true
        $tokenResponse = Invoke-RestMethod -Method Post -Uri $tokenUrl -ContentType 'application/x-www-form-urlencoded' -Body @{
            client_id = $clientId
            grant_type = 'authorization_code'
            code = $code
            redirect_uri = $redirectUrl
            code_verifier = $verifier
            scope = $scope
        }
    }
    catch {
        if ($_.Exception.Message.StartsWith('[AUTH_FAILED]', [StringComparison]::Ordinal)) {
            throw
        }
        if ($tokenExchangeStarted) {
            Throw-TransferError 'AUTH_FAILED' 'Microsoft identity could not complete browser sign-in. No alternate sign-in flow was attempted.'
        }

        Write-Warning 'Browser sign-in was unavailable; switching to device-code sign-in.'
        return $null
    }
    finally {
        if ($listener.IsListening) {
            $listener.Stop()
        }
        $listener.Close()
    }

    return New-TokenResult $tokenResponse
}

function Invoke-DeviceCodeLogin {
    try {
        $deviceResponse = Invoke-RestMethod -Method Post -Uri $deviceCodeUrl `
            -ContentType 'application/x-www-form-urlencoded' `
            -Body @{
                client_id = $clientId
                scope = $scope
            }
    }
    catch {
        Throw-TransferError 'AUTH_FAILED' 'Microsoft identity could not start device-code sign-in.'
    }

    Write-Host ([string] $deviceResponse.message)
    $interval = [Math]::Max(1, [int] $deviceResponse.interval)
    $deadline = [DateTimeOffset]::UtcNow.AddSeconds([int] $deviceResponse.expires_in)

    while ([DateTimeOffset]::UtcNow -lt $deadline) {
        Start-Sleep -Seconds $interval
        try {
            $statusCode = 0
            $tokenResponse = Invoke-RestMethod -Method Post -Uri $tokenUrl `
                -ContentType 'application/x-www-form-urlencoded' `
                -SkipHttpErrorCheck `
                -StatusCodeVariable statusCode `
                -Body @{
                    client_id = $clientId
                    grant_type = 'urn:ietf:params:oauth:grant-type:device_code'
                    device_code = $deviceResponse.device_code
                }
        }
        catch {
            Throw-TransferError 'AUTH_FAILED' 'Microsoft identity could not complete device-code sign-in.'
        }

        if ($statusCode -eq 200) {
            return New-TokenResult $tokenResponse
        }

        switch ([string] $tokenResponse.error) {
            'authorization_pending' {
                continue
            }
            'slow_down' {
                $interval += 5
                continue
            }
            'authorization_declined' {
                Throw-TransferError 'AUTH_FAILED' 'Device-code sign-in was declined.'
            }
            'expired_token' {
                Throw-TransferError 'AUTH_FAILED' 'The device code expired before sign-in completed.'
            }
            default {
                Throw-TransferError 'AUTH_FAILED' 'Device-code sign-in failed.'
            }
        }
    }

    Throw-TransferError 'AUTH_FAILED' 'The device code expired before sign-in completed.'
}

function Update-TokenSilently {
    param([string] $RefreshToken)

    if ([string]::IsNullOrWhiteSpace($RefreshToken)) {
        return $null
    }

    try {
        $tokenResponse = Invoke-RestMethod -Method Post -Uri $tokenUrl -ContentType 'application/x-www-form-urlencoded' -Body @{
            client_id = $clientId
            grant_type = 'refresh_token'
            refresh_token = $RefreshToken
            scope = $scope
        }
    }
    catch {
        Throw-TransferError 'AUTH_FAILED' 'The cached WorkIQ credential could not be refreshed. No alternate sign-in flow was attempted.'
    }

    if ([string]::IsNullOrWhiteSpace($tokenResponse.refresh_token)) {
        $tokenResponse | Add-Member -NotePropertyName refresh_token -NotePropertyValue $RefreshToken
    }
    return New-TokenResult $tokenResponse
}

function Get-WorkIqToken {
    param([string] $SuppliedToken)

    if (-not [string]::IsNullOrWhiteSpace($SuppliedToken)) {
        return $SuppliedToken
    }
    if (-not [string]::IsNullOrWhiteSpace($env:WORKIQ_ACCESS_TOKEN)) {
        return $env:WORKIQ_ACCESS_TOKEN
    }

    $token = Update-TokenSilently (Read-RefreshToken)
    if (-not [string]::IsNullOrWhiteSpace($token)) {
        return $token
    }

    if ($NonInteractive) {
        Throw-TransferError 'AUTH_REQUIRED' 'No supplied token or usable cached credential is available in noninteractive mode.'
    }

    if ($DeviceCode) {
        return Invoke-DeviceCodeLogin
    }

    $token = Invoke-BrowserLogin
    if ([string]::IsNullOrWhiteSpace($token)) {
        $token = Invoke-DeviceCodeLogin
    }

    return $token
}

# SIG # Begin signature block
# MIInSQYJKoZIhvcNAQcCoIInOjCCJzYCAQExDzANBglghkgBZQMEAgEFADB5Bgor
# BgEEAYI3AgEEoGswaTA0BgorBgEEAYI3AgEeMCYCAwEAAAQQH8w7YFlLCE63JNLG
# KX7zUQIBAAIBAAIBAAIBAAIBADAxMA0GCWCGSAFlAwQCAQUABCDy1lA9dEU7Rfn4
# 9g5oihSpzAghsfOXiCn6ZXczbyFDZKCCDLowggX1MIID3aADAgECAhMzAAACHU0Z
# yE7XD1dIAAAAAAIdMA0GCSqGSIb3DQEBCwUAMFcxCzAJBgNVBAYTAlVTMR4wHAYD
# VQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xKDAmBgNVBAMTH01pY3Jvc29mdCBD
# b2RlIFNpZ25pbmcgUENBIDIwMjQwHhcNMjYwNDE2MTg1OTQzWhcNMjcwNDE1MTg1
# OTQzWjB0MQswCQYDVQQGEwJVUzETMBEGA1UECBMKV2FzaGluZ3RvbjEQMA4GA1UE
# BxMHUmVkbW9uZDEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0aW9uMR4wHAYD
# VQQDExVNaWNyb3NvZnQgQ29ycG9yYXRpb24wggEiMA0GCSqGSIb3DQEBAQUAA4IB
# DwAwggEKAoIBAQDQvewXxx9gZZFC6Ys1WBay8BJ8kGA4JQnH5CMafqOASlTpK9H8
# o5ZXTXt0caVQTNMUPt445wXYD+dFtaKWTwDn1I52oUSrC9vJin1Gsqt+zyKJL5Dg
# 3eQXbQNR61DmMy20GLTIO3SFed9Rfi/ophgCLGFLDR3r0KvHjwMb/jYWS0celV/4
# Lz27LfAekm8v9E5IXaeiXbAUYZKK090n4CVl3JBtbN+9DtI9SNu/yjvozW52/u7R
# X/Ttpa/KDlpuokZ+Zcbvmtd9ur9gFLvZzh41o9MsE/clQtdaFWGvuo6Jua/ntpgk
# ey3E5/vBFe+MJPG6phdnuo6r57ZudCudiI1bAgMBAAGjggGbMIIBlzAOBgNVHQ8B
# Af8EBAMCB4AwHwYDVR0lBBgwFgYKKwYBBAGCN0wIAQYIKwYBBQUHAwMwHQYDVR0O
# BBYEFH6QuMwqcPG0hQlQ6c5jCtTTLrVeMEUGA1UdEQQ+MDykOjA4MR4wHAYDVQQL
# ExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xFjAUBgNVBAUTDTIzMDAxMis1MDc1NTkw
# HwYDVR0jBBgwFoAUf1k/VCHarU/vBeXmo9ctBpQSCDEwYAYDVR0fBFkwVzBVoFOg
# UYZPaHR0cDovL3d3dy5taWNyb3NvZnQuY29tL3BraW9wcy9jcmwvTWljcm9zb2Z0
# JTIwQ29kZSUyMFNpZ25pbmclMjBQQ0ElMjAyMDI0LmNybDBtBggrBgEFBQcBAQRh
# MF8wXQYIKwYBBQUHMAKGUWh0dHA6Ly93d3cubWljcm9zb2Z0LmNvbS9wa2lvcHMv
# Y2VydHMvTWljcm9zb2Z0JTIwQ29kZSUyMFNpZ25pbmclMjBQQ0ElMjAyMDI0LmNy
# dDAMBgNVHRMBAf8EAjAAMA0GCSqGSIb3DQEBCwUAA4ICAQBKTbYOjzwTG/DXGaz9
# s6+fQeaTtDcFmMY+5UyVFCyj7Pv+5i37qfX8lSL/tBIfYQfWsMuBQlfZurJD6r4H
# VJ2CeH+1fgiq8dcHdVKoZ3Sa2qXoX3cq9iS8cVb06B7+5/XJ7I0OxHH9fDsvJ3T3
# w5V/ZtAIFmLrl+P0CtG+92uzRsn0nTbdFjOkLMLWPLAU3THohKRlSEMgFJpPkm5n
# 5UAZ35xX6FWCrDLsSKb555bTifwa8mJBwdlof0bmfYidH+dxZ1FdDxvLnNl9zeKs
# A4kejaaIqqIPguhwAti5Ql7BlTNoJNwxCvBmqW2MQLnCkYN/VVUsR3V2x/rcTNzo
# Bf/Z/SpROvdaA2ZOOd1uioXJt3tdLQ7vHpqpib0KfWr/FWXW10q38VxfCnRQBqzb
# SuztR7nEMuzX7Ck+B/XaPDXd1qh72+QYyB0Z2VzWmO9zsnb9Uq/dwu8LGeQqnyu6
# 7SDGACvnXii2fb9+US492VTnXSnFKyqwgzUyFMtZK1/sHYTv6bG4TtQUygQxTN+Z
# V+aJIlKO2MqZ7bKrAnOzS9m6NgoTdWOq11bTOZwKlIEV/EhV9SWkDmdpR/hPPT2v
# 6TEj4F8PT/zHjRezIU5c/DGlt/VhY/pK0XkJtEyMmmS1BMtjU/rqBZVMIm3dnxQs
# /TBByr+Cf8Z1r7aifQVQ+WSqzjCCBr0wggSloAMCAQICEzMAAAA5O7Y3Gb8GHWcA
# AAAAADkwDQYJKoZIhvcNAQEMBQAwgYgxCzAJBgNVBAYTAlVTMRMwEQYDVQQIEwpX
# YXNoaW5ndG9uMRAwDgYDVQQHEwdSZWRtb25kMR4wHAYDVQQKExVNaWNyb3NvZnQg
# Q29ycG9yYXRpb24xMjAwBgNVBAMTKU1pY3Jvc29mdCBSb290IENlcnRpZmljYXRl
# IEF1dGhvcml0eSAyMDExMB4XDTI0MDgwODIwNTQxOFoXDTM2MDMyMjIyMTMwNFow
# VzELMAkGA1UEBhMCVVMxHjAcBgNVBAoTFU1pY3Jvc29mdCBDb3Jwb3JhdGlvbjEo
# MCYGA1UEAxMfTWljcm9zb2Z0IENvZGUgU2lnbmluZyBQQ0EgMjAyNDCCAiIwDQYJ
# KoZIhvcNAQEBBQADggIPADCCAgoCggIBANgBnB7jOMeqlRYHNa265v4IY9fH8TKh
# emHfPINe1gpLaV3dhg324WwH06LcHbpnsBukCDNitryo0dtS/EW6I/yEL/bLSY8h
# KpbfQuWusBPr9qazYcDxCW/qnjb5JsI1s8bNOg3bVATvQVL4tcf03aTycsz8QeCd
# M0l/yHRObJ9QqazM1r6VPEOJ7LL+uEEb73w6QCuhs89a1uv1zerOYMnsneRRwCbp
# yW11IcggU0cRKDDq1pjVJzIbIF6+oiXXbReOsgeI8zu1FyQfK0fVkaya8SmVHQ/t
# Of23mZ4W9k0Ri22QW9p3UgSC5OUDktKxxcCmGL6tXLfOGSWHIIV4YrTJTT6PNty5
# REojHJuZHArkF9VnHTERWoTjAzfI3kP+5b4alUdhgAZ7ttOu1bVnXfHaqPYl2rPs
# 20ji03LOVWsh/radgE17es5hL+t6lV0eVHrVhsssROWJuz2MXMCt7iw7lFPG9LXK
# Gjsmonn2gotGdHIuEg5JnJMJVmixd5LRlkmgYRZKzhxSCwyoGIq0PhaA7Y+VPct5
# pCHkijcIIDm0nlkK+0KyepolcqGm0T/GYQRMhHJlGOOmVQop36wUVUYklUy++vDW
# eEgEo4s7hxN6mIbf2MSIQ/iIfMZgJxC69oukMUXCrOC3SkE/xIkgpfl22MM1itkZ
# 35nNXkMolU1lAgMBAAGjggFOMIIBSjAOBgNVHQ8BAf8EBAMCAYYwEAYJKwYBBAGC
# NxUBBAMCAQAwHQYDVR0OBBYEFH9ZP1Qh2q1P7wXl5qPXLQaUEggxMBkGCSsGAQQB
# gjcUAgQMHgoAUwB1AGIAQwBBMA8GA1UdEwEB/wQFMAMBAf8wHwYDVR0jBBgwFoAU
# ci06AjGQQ7kUBU7h6qfHMdEjiTQwWgYDVR0fBFMwUTBPoE2gS4ZJaHR0cDovL2Ny
# bC5taWNyb3NvZnQuY29tL3BraS9jcmwvcHJvZHVjdHMvTWljUm9vQ2VyQXV0MjAx
# MV8yMDExXzAzXzIyLmNybDBeBggrBgEFBQcBAQRSMFAwTgYIKwYBBQUHMAKGQmh0
# dHA6Ly93d3cubWljcm9zb2Z0LmNvbS9wa2kvY2VydHMvTWljUm9vQ2VyQXV0MjAx
# MV8yMDExXzAzXzIyLmNydDANBgkqhkiG9w0BAQwFAAOCAgEAFJQfOChP7onn6fLI
# MKrSlN1WYKwDFgAddymOUO3FrM8d7B/W/iQ6DxXsDn7D5W4wMwYeLystcEqfkjz4
# NURRgazyMu5yRzQh4LqjA4tStTcJh1opExo7nn5PuPBYnbu0+THSuVHTe0VTTPVh
# ily/piFrDo3axQ9P4C+Ol5yet+2gTfekICS5xS+cYfSIvgn0JksVBVMYVI5QFu/q
# hnLhsEFEUzG8fvv0hjgkO+lkpV9ty6GkN4vdnd7ya6Q6aR9y34aiM1qmxaxBi6OU
# nyNl6fkuun/diTFnYDLTppOkr/mg5WSfCiDVMNCxtj4wPKC5OmHm1DQIt/MNokbb
# H3UGsFP1QbzsLocuSqLCvH09Io3fDPTmscR9Y75G4qX7RTX8AdBPo0I6OEojf39z
# uFZt0qOHm65YWQE69cZM2ueE1MB05dNNgHK9gTE7zKvK/fg8B2qjW88MT/WF5V5u
# vZGtqa9FSL2RazArA+rDPuf6JGYz4HpgMZHB4S6szWSKYBv0VisCzfxgeU+dquXW
# 9bd0auYlOB58DPcOYKdc3Se94g+xL4pcEhbB54JOgAkwYTu/9dLeH2pDqeJZAABV
# DWRQCaXfO5LgyKwKCLYXpigrZYCjUSBcr+Ve8PFWMhVTQl0v4q8J/AUmQN5W4n10
# 1cY2L4A7GTQG1h32HHAvfQESWP0xghnlMIIZ4QIBATBuMFcxCzAJBgNVBAYTAlVT
# MR4wHAYDVQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xKDAmBgNVBAMTH01pY3Jv
# c29mdCBDb2RlIFNpZ25pbmcgUENBIDIwMjQCEzMAAAIdTRnITtcPV0gAAAAAAh0w
# DQYJYIZIAWUDBAIBBQCgga4wGQYJKoZIhvcNAQkDMQwGCisGAQQBgjcCAQQwHAYK
# KwYBBAGCNwIBCzEOMAwGCisGAQQBgjcCARUwLwYJKoZIhvcNAQkEMSIEIGcfr4Dt
# +gS48GrcwgVgc5IEpPD3r/rLqyAQaMcw/YHZMEIGCisGAQQBgjcCAQwxNDAyoBSA
# EgBNAGkAYwByAG8AcwBvAGYAdKEagBhodHRwOi8vd3d3Lm1pY3Jvc29mdC5jb20w
# DQYJKoZIhvcNAQEBBQAEggEAxd7zJN72sk/qdqsWFpHJNWdCg7kBb9/1yGybs8rL
# sL3+4BZQcWAKawrqlyJ+EkHe37Z24dWqWwRb2n/N9AnKLQAJYOgPGNfbXRnkdvBS
# AXHRgC9UJjkmRx3b7sdZ4sQB8L8FtRiwkf/YJEtrP3W87TnhZ9893zTVwi1ejd6n
# TK1v/Kleieve0V5wUQZhrwCG7phmHUBqtZcSZv40UU0TdPOSACaH2JtLnuxTG+FX
# O/ARxekPsDDl05MB9gVYK3B9sdgASXaFiMWsZAqOhG0g909unxkQVDWwyyDlIidz
# ZS9hwyvIReKT0UQ5CZ8iEFFPBCf+Q1FyO+Y5SSBzJKFkC6GCF5cwgheTBgorBgEE
# AYI3AwMBMYIXgzCCF38GCSqGSIb3DQEHAqCCF3AwghdsAgEDMQ8wDQYJYIZIAWUD
# BAIBBQAwggFSBgsqhkiG9w0BCRABBKCCAUEEggE9MIIBOQIBAQYKKwYBBAGEWQoD
# ATAxMA0GCWCGSAFlAwQCAQUABCBN01C5rxQ1tFxwqK5UftxGBrEcKpkjDc2pt6T9
# MxgWLgIGavyEVvWyGBMyMDI2MTIxMjAwMjAxMy40NTdaMASAAgH0oIHRpIHOMIHL
# MQswCQYDVQQGEwJVUzETMBEGA1UECBMKV2FzaGluZ3RvbjEQMA4GA1UEBxMHUmVk
# bW9uZDEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0aW9uMSUwIwYDVQQLExxN
# aWNyb3NvZnQgQW1lcmljYSBPcGVyYXRpb25zMScwJQYDVQQLEx5uU2hpZWxkIFRT
# UyBFU046QTQwMC0wNUUwLUQ5NDcxJTAjBgNVBAMTHE1pY3Jvc29mdCBUaW1lLVN0
# YW1wIFNlcnZpY2WgghHtMIIHIDCCBQigAwIBAgITMwAAAijwpYfX88geQAABAAAC
# KDANBgkqhkiG9w0BAQsFADB8MQswCQYDVQQGEwJVUzETMBEGA1UECBMKV2FzaGlu
# Z3RvbjEQMA4GA1UEBxMHUmVkbW9uZDEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBv
# cmF0aW9uMSYwJAYDVQQDEx1NaWNyb3NvZnQgVGltZS1TdGFtcCBQQ0EgMjAxMDAe
# Fw0yNjAyMTkxOTQwMDZaFw0yNzA1MTcxOTQwMDZaMIHLMQswCQYDVQQGEwJVUzET
# MBEGA1UECBMKV2FzaGluZ3RvbjEQMA4GA1UEBxMHUmVkbW9uZDEeMBwGA1UEChMV
# TWljcm9zb2Z0IENvcnBvcmF0aW9uMSUwIwYDVQQLExxNaWNyb3NvZnQgQW1lcmlj
# YSBPcGVyYXRpb25zMScwJQYDVQQLEx5uU2hpZWxkIFRTUyBFU046QTQwMC0wNUUw
# LUQ5NDcxJTAjBgNVBAMTHE1pY3Jvc29mdCBUaW1lLVN0YW1wIFNlcnZpY2UwggIi
# MA0GCSqGSIb3DQEBAQUAA4ICDwAwggIKAoICAQCujvbk/sqcCSReZaJfCuf1NwRc
# c7XknhE6wkLofkNj1mxEAg35qy2xcFjgjartVvA09W8QHcpyMqVSXOTxNHJsmk0q
# P2CDLvUAulWg7aS5oBORpEX1oz3n0R2nPqeH0IHK1zJxjxaHW21AbuZ0Z+wM3WYN
# zkBlcHmVe03ZG7rlk28h72r5P5ME8FGpFmYW5Hl7psKbgLEfrYAitpttsb+sZsBU
# I+hMKl4uLJYotKyZv1ewOIinBfRU8QosivjofaBezUf9NdV+iGrWh321WnSsK3A/
# Jl6GLtbSWXcJWULgbxuqnobPK+YlB3174TMWTgX4YWjG7o0Otz/pjHNCKBbB788d
# ynhLdGY6B08E9+4SGrRpsty4iJHOydHCA5M4i5yYRwsdut+gmvxIpT8yNXJcjJCg
# 0vO8mv/nFY9Wytv2qmCtCFFivGUWqU20/sUeRooQZGiQOJQn095Cj3isIsvRP8KU
# 7hN/EDI8HVsb/NPzMFLvRznrRnj0TOnDiOTUcnYwmk+XfoS1owskcCCCwHnbC00D
# 58z83y7K5ZJB745hcn4CE2nR3e6RGsr42y5qtt6Mdz/s7MTnDS2UmVHWX1X/HZe3
# UlX8gj/t63L50xIPqkRCBEdM1ADNUaSfo9OQiKb/bj1diZCGTfEDUBBLop1mhkwI
# F82faplV2busZ+U4kQIDAQABo4IBSTCCAUUwHQYDVR0OBBYEFKrJpYz48tzouvVk
# BVthASFpQ93DMB8GA1UdIwQYMBaAFJ+nFV0AXmJdg/Tl0mWnG1M1GelyMF8GA1Ud
# HwRYMFYwVKBSoFCGTmh0dHA6Ly93d3cubWljcm9zb2Z0LmNvbS9wa2lvcHMvY3Js
# L01pY3Jvc29mdCUyMFRpbWUtU3RhbXAlMjBQQ0ElMjAyMDEwKDEpLmNybDBsBggr
# BgEFBQcBAQRgMF4wXAYIKwYBBQUHMAKGUGh0dHA6Ly93d3cubWljcm9zb2Z0LmNv
# bS9wa2lvcHMvY2VydHMvTWljcm9zb2Z0JTIwVGltZS1TdGFtcCUyMFBDQSUyMDIw
# MTAoMSkuY3J0MAwGA1UdEwEB/wQCMAAwFgYDVR0lAQH/BAwwCgYIKwYBBQUHAwgw
# DgYDVR0PAQH/BAQDAgeAMA0GCSqGSIb3DQEBCwUAA4ICAQCQ6NfLmrRahgVtgWg3
# 83GaS07fHyod6bhcUONt2tet+6BaNuH0r7ABkVHheOpxBdrUrOEYVEaIii9dK3cu
# ZLNmp1iUAx/VbmOZYl7xz+tNrjCWqrg1jQmq0oRB8iE4QJpwNhGP67oY5huYIU0D
# 4lhDoahqfgKJn/0Bk+9UKDPw5XlUYmreFmJlj9YQzcPPep8MxBXxh/Y5I7vQeRaW
# 5SjtiLQOLRk3ggvraDs5Sf49MJV6/BwxXC2rvUfEFX6SUDooqKIE9NgVIRq0RZu7
# Ot0i0Is+HvPP0hB6KwOxMg1SWKOfTtFpWpdo8MJvgKCHkPpXEzgprP+pyIHuO7gV
# RlSTsbYBFLh2yId/itM4uYL0R+2SSBBTpSSRthrGuEmElI5BCHMxzMg/oqHSPwZA
# IAkM2C4xxi0St7qMuA+m+ZzFYkfoF41QoSJn+HjqhqWYQ0m/SO9/KnJRJJUwMd5T
# iMnjZ+E/DJiUry5udiWyQpvfj2hQFI0djhahoAXDazeEciLF2uEnTur9UfjcwOun
# /oMY+ULftnOi2jKLMrreV097akzz/JxpnDgYJU/tgU7fQflg7IqiL9+0276+joQH
# o21mVeY5YD8Kh/kUaY6Jm/OTM88G7evTz/qnRumxovTjMStvpbAHNRhmSTdIPTV3
# 2CyuxDKS/V5a5iwA+f9ViBo+wjCCB3EwggVZoAMCAQICEzMAAAAVxedrngKbSZkA
# AAAAABUwDQYJKoZIhvcNAQELBQAwgYgxCzAJBgNVBAYTAlVTMRMwEQYDVQQIEwpX
# YXNoaW5ndG9uMRAwDgYDVQQHEwdSZWRtb25kMR4wHAYDVQQKExVNaWNyb3NvZnQg
# Q29ycG9yYXRpb24xMjAwBgNVBAMTKU1pY3Jvc29mdCBSb290IENlcnRpZmljYXRl
# IEF1dGhvcml0eSAyMDEwMB4XDTIxMDkzMDE4MjIyNVoXDTMwMDkzMDE4MzIyNVow
# fDELMAkGA1UEBhMCVVMxEzARBgNVBAgTCldhc2hpbmd0b24xEDAOBgNVBAcTB1Jl
# ZG1vbmQxHjAcBgNVBAoTFU1pY3Jvc29mdCBDb3Jwb3JhdGlvbjEmMCQGA1UEAxMd
# TWljcm9zb2Z0IFRpbWUtU3RhbXAgUENBIDIwMTAwggIiMA0GCSqGSIb3DQEBAQUA
# A4ICDwAwggIKAoICAQDk4aZM57RyIQt5osvXJHm9DtWC0/3unAcH0qlsTnXIyjVX
# 9gF/bErg4r25PhdgM/9cT8dm95VTcVrifkpa/rg2Z4VGIwy1jRPPdzLAEBjoYH1q
# UoNEt6aORmsHFPPFdvWGUNzBRMhxXFExN6AKOG6N7dcP2CZTfDlhAnrEqv1yaa8d
# q6z2Nr41JmTamDu6GnszrYBbfowQHJ1S/rboYiXcag/PXfT+jlPP1uyFVk3v3byN
# pOORj7I5LFGc6XBpDco2LXCOMcg1KL3jtIckw+DJj361VI/c+gVVmG1oO5pGve2k
# rnopN6zL64NF50ZuyjLVwIYwXE8s4mKyzbnijYjklqwBSru+cakXW2dg3viSkR4d
# Pf0gz3N9QZpGdc3EXzTdEonW/aUgfX782Z5F37ZyL9t9X4C626p+Nuw2TPYrbqgS
# Uei/BQOj0XOmTTd0lBw0gg/wEPK3Rxjtp+iZfD9M269ewvPV2HM9Q07BMzlMjgK8
# QmguEOqEUUbi0b1qGFphAXPKZ6Je1yh2AuIzGHLXpyDwwvoSCtdjbwzJNmSLW6Cm
# gyFdXzB0kZSU2LlQ+QuJYfM2BjUYhEfb3BvR/bLUHMVr9lxSUV0S2yW6r1AFemzF
# ER1y7435UsSFF5PAPBXbGjfHCBUYP3irRbb1Hode2o+eFnJpxq57t7c+auIurQID
# AQABo4IB3TCCAdkwEgYJKwYBBAGCNxUBBAUCAwEAATAjBgkrBgEEAYI3FQIEFgQU
# KqdS/mTEmr6CkTxGNSnPEP8vBO4wHQYDVR0OBBYEFJ+nFV0AXmJdg/Tl0mWnG1M1
# GelyMFwGA1UdIARVMFMwUQYMKwYBBAGCN0yDfQEBMEEwPwYIKwYBBQUHAgEWM2h0
# dHA6Ly93d3cubWljcm9zb2Z0LmNvbS9wa2lvcHMvRG9jcy9SZXBvc2l0b3J5Lmh0
# bTATBgNVHSUEDDAKBggrBgEFBQcDCDAZBgkrBgEEAYI3FAIEDB4KAFMAdQBiAEMA
# QTALBgNVHQ8EBAMCAYYwDwYDVR0TAQH/BAUwAwEB/zAfBgNVHSMEGDAWgBTV9lbL
# j+iiXGJo0T2UkFvXzpoYxDBWBgNVHR8ETzBNMEugSaBHhkVodHRwOi8vY3JsLm1p
# Y3Jvc29mdC5jb20vcGtpL2NybC9wcm9kdWN0cy9NaWNSb29DZXJBdXRfMjAxMC0w
# Ni0yMy5jcmwwWgYIKwYBBQUHAQEETjBMMEoGCCsGAQUFBzAChj5odHRwOi8vd3d3
# Lm1pY3Jvc29mdC5jb20vcGtpL2NlcnRzL01pY1Jvb0NlckF1dF8yMDEwLTA2LTIz
# LmNydDANBgkqhkiG9w0BAQsFAAOCAgEAnVV9/Cqt4SwfZwExJFvhnnJL/Klv6lwU
# tj5OR2R4sQaTlz0xM7U518JxNj/aZGx80HU5bbsPMeTCj/ts0aGUGCLu6WZnOlNN
# 3Zi6th542DYunKmCVgADsAW+iehp4LoJ7nvfam++Kctu2D9IdQHZGN5tggz1bSNU
# 5HhTdSRXud2f8449xvNo32X2pFaq95W2KFUn0CS9QKC/GbYSEhFdPSfgQJY4rPf5
# KYnDvBewVIVCs/wMnosZiefwC2qBwoEZQhlSdYo2wh3DYXMuLGt7bj8sCXgU6ZGy
# qVvfSaN0DLzskYDSPeZKPmY7T7uG+jIa2Zb0j/aRAfbOxnT99kxybxCrdTDFNLB6
# 2FD+CljdQDzHVG2dY3RILLFORy3BFARxv2T5JL5zbcqOCb2zAVdJVGTZc9d/HltE
# AY5aGZFrDZ+kKNxnGSgkujhLmm77IVRrakURR6nxt67I6IleT53S0Ex2tVdUCbFp
# AUR+fKFhbHP+CrvsQWY9af3LwUFJfn6Tvsv4O+S3Fb+0zj6lMVGEvL8CwYKiexcd
# FYmNcP7ntdAoGokLjzbaukz5m/8K6TT4JDVnK+ANuOaMmdbhIurwJ0I9JZTmdHRb
# atGePu1+oDEzfbzL6Xu/OHBE0ZDxyKs6ijoIYn/ZcGNTTY3ugm2lBRDBcQZqELQd
# VTNYs6FwZvKhggNQMIICOAIBATCB+aGB0aSBzjCByzELMAkGA1UEBhMCVVMxEzAR
# BgNVBAgTCldhc2hpbmd0b24xEDAOBgNVBAcTB1JlZG1vbmQxHjAcBgNVBAoTFU1p
# Y3Jvc29mdCBDb3Jwb3JhdGlvbjElMCMGA1UECxMcTWljcm9zb2Z0IEFtZXJpY2Eg
# T3BlcmF0aW9uczEnMCUGA1UECxMeblNoaWVsZCBUU1MgRVNOOkE0MDAtMDVFMC1E
# OTQ3MSUwIwYDVQQDExxNaWNyb3NvZnQgVGltZS1TdGFtcCBTZXJ2aWNloiMKAQEw
# BwYFKw4DAhoDFQB1rbmFkzS7qAK1Oav08AUnhbNIUqCBgzCBgKR+MHwxCzAJBgNV
# BAYTAlVTMRMwEQYDVQQIEwpXYXNoaW5ndG9uMRAwDgYDVQQHEwdSZWRtb25kMR4w
# HAYDVQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xJjAkBgNVBAMTHU1pY3Jvc29m
# dCBUaW1lLVN0YW1wIFBDQSAyMDEwMA0GCSqGSIb3DQEBCwUAAgUA7sajKjAiGA8y
# MDI2MTIxMTE2MjgyNloYDzIwMjYxMjEyMTYyODI2WjB3MD0GCisGAQQBhFkKBAEx
# LzAtMAoCBQDuxqMqAgEAMAoCAQACAgZcAgH/MAcCAQACAhTOMAoCBQDux/SqAgEA
# MDYGCisGAQQBhFkKBAIxKDAmMAwGCisGAQQBhFkKAwKgCjAIAgEAAgMHoSChCjAI
# AgEAAgMBhqAwDQYJKoZIhvcNAQELBQADggEBAHB0/laAeac97/q/zjjbLgWgr4ua
# dzZ4erXJCrJ5VHMvedDpbdVHBw6/ycfB+sbVW4UEVra0Yb75pbzZAal0WSV+uSIQ
# 5KvuBOzcinNllm8dRoBQiraJjKHic+Euw6mZPZ0HrSOcn1dfdhDnprX0o3tbLdTw
# v2bWsHE3rt71kZMoRi5PK9lApqGpefZFgsdXf2Zrx8oIWbljXnrPvqMGLMcBBKYd
# NYSgPOFJxOC3OHNGkSUppa2EGmwkQi6x3Y6qiKJkb4u+etlN1AFzHCXX+c+fbJnU
# B7eE1IaluUdPBYDP/TNpFDzRFut5+daHowaUarKlVK0pe9qlFYv+Z8ZIgJ8xggQN
# MIIECQIBATCBkzB8MQswCQYDVQQGEwJVUzETMBEGA1UECBMKV2FzaGluZ3RvbjEQ
# MA4GA1UEBxMHUmVkbW9uZDEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0aW9u
# MSYwJAYDVQQDEx1NaWNyb3NvZnQgVGltZS1TdGFtcCBQQ0EgMjAxMAITMwAAAijw
# pYfX88geQAABAAACKDANBglghkgBZQMEAgEFAKCCAUowGgYJKoZIhvcNAQkDMQ0G
# CyqGSIb3DQEJEAEEMC8GCSqGSIb3DQEJBDEiBCA+EtTc/EW0MEovXo01v/lzFUJ8
# CV9SptgbtxCFx70iojCB+gYLKoZIhvcNAQkQAi8xgeowgecwgeQwgb0EIFWxikZR
# YGNf4oEVZK1eT45H+3GQ3/qxV75VwuBt+iLXMIGYMIGApH4wfDELMAkGA1UEBhMC
# VVMxEzARBgNVBAgTCldhc2hpbmd0b24xEDAOBgNVBAcTB1JlZG1vbmQxHjAcBgNV
# BAoTFU1pY3Jvc29mdCBDb3Jwb3JhdGlvbjEmMCQGA1UEAxMdTWljcm9zb2Z0IFRp
# bWUtU3RhbXAgUENBIDIwMTACEzMAAAIo8KWH1/PIHkAAAQAAAigwIgQgDXQY0obQ
# AlJk6O/b/TfjzFsf8Zf8kMt1gCzRCusae3UwDQYJKoZIhvcNAQELBQAEggIAhgGE
# 3b2q7ODH85cKGUwJSkEnNN2JjbasrMyF6bzNwkuxEzs6uwSEp/ft5j7/hG4f00oF
# SMGH3LuLKeVF9VOmdC9XLA+fvY8hFtisc2IV4C7klPttGqirR+npEDLcF7C9lO8m
# aW6AozkttWixN/F7l4l8OPiZttkerlnZaEMXVfeFl5cASW5vVrG5DmtM5+jE7SoW
# fOEUNmZJCCv1k9XmcQUOE+RGTEnk/O31vbjYznA7kcbYa2uWS9Oa6znxMvKCB3kC
# 8XPPWoBRLAuKRHvP6ZryRO63MYbt6Q2lzs9mrE2wmiP7x2D6LBwnOab9h+TeYeb7
# 84CyXgVLIcERFzzwoTj7xPmMWoT5Vk8NmI3ACv17pt5Pxuhd2yAGFnFnP86f5myy
# 4EKJDvOgXvlbv9QbdETFjrE7gAthptfSRR5tAHO7bKgPdSA4GR+OY9kda1XAT7+K
# e5boHFq3ieZPKBf2emma2EyqO7WLv2R4QAhobatNthSiEakQia7ensDR2xR/HHP0
# 3pWWBaV/Wiqrf+Nxq9rJ65O0DmBEowf7KAhxywvvsFXcMEH35JaHH6i3jPNvHadF
# TM8ltT5J1Npg/hiu/jux8oMiuhBHyot46ohWG3FYCnYm+niY71qi+x3DOojplQJC
# S9w+FK/IzksipcHIvSNcMKt7mpYb1xTdbheT0/w=
# SIG # End signature block
