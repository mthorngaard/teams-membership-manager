$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$InformationPreference = 'SilentlyContinue'
[Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
. (Join-Path $PSScriptRoot 'graph-status.ps1')

# Public client used by Microsoft Graph PowerShell. No separate app registration.
$script:graphPublicClientId = '14d82eec-204b-4c2f-b7e8-296a70dab67e'
$script:graphDeviceEndpoint = 'https://login.microsoftonline.com/organizations/oauth2/v2.0/devicecode'
$script:graphTokenEndpoint = 'https://login.microsoftonline.com/organizations/oauth2/v2.0/token'
$script:graphAuth = $null
$moduleReady = $false

function Get-GraphScopeString {
    param($Scopes)
    $names = @($Scopes) | ForEach-Object { "$_".Trim() } | Where-Object { $_ }
    $qualified = foreach ($name in $names) {
        if ($name -match '^[a-z][a-z0-9+.-]*://' -or $name -in @('offline_access', 'openid', 'profile', 'email')) { $name }
        else { "https://graph.microsoft.com/$name" }
    }
    return (@($qualified) + 'offline_access' | Select-Object -Unique) -join ' '
}

function Read-OAuthPayload {
    param($Response)
    if (-not $Response.Content) { return $null }
    try { return $Response.Content | ConvertFrom-Json } catch { return $null }
}

function Invoke-OAuthPost {
    param([string]$Uri, [hashtable]$Body)
    $response = Invoke-WebRequest -Method POST -Uri $Uri -Body $Body -ContentType 'application/x-www-form-urlencoded' -SkipHttpErrorCheck
    return @{ Status = [int]$response.StatusCode; Payload = (Read-OAuthPayload $response) }
}

function Set-GraphAccessToken {
    param($TokenResponse)
    $access = [string]$TokenResponse.access_token
    if (-not $access) { throw 'Microsoft sign-in did not return an access token.' }
    $expiresIn = 3600
    if ($TokenResponse.expires_in) { $expiresIn = [int]$TokenResponse.expires_in }
    $refresh = $null
    if ($script:graphAuth) { $refresh = $script:graphAuth.refresh }
    if ($TokenResponse.refresh_token) { $refresh = [string]$TokenResponse.refresh_token }
    $script:graphAuth = @{
        access = $access
        refresh = $refresh
        expires = (Get-Date).AddSeconds($expiresIn)
    }
    $secure = ConvertTo-SecureString -String $access -AsPlainText -Force
    if (Get-MgContext) { Disconnect-MgGraph -ErrorAction SilentlyContinue | Out-Null }
    Connect-MgGraph -AccessToken $secure -NoWelcome | Out-Null
}

function Update-GraphAccessToken {
    if (-not $script:graphAuth -or -not $script:graphAuth.access) { throw 'Sign in with Microsoft first.' }
    if ($script:graphAuth.expires -gt (Get-Date).AddMinutes(5)) { return }
    if (-not $script:graphAuth.refresh) { throw 'The Microsoft sign-in expired. Sign in again.' }
    $result = Invoke-OAuthPost -Uri $script:graphTokenEndpoint -Body @{
        grant_type = 'refresh_token'
        client_id = $script:graphPublicClientId
        refresh_token = [string]$script:graphAuth.refresh
    }
    if ($result.Status -ge 400 -or -not $result.Payload.access_token) {
        $detail = [string]$result.Payload.error_description
        if ($detail) { throw "The Microsoft sign-in expired. Sign in again. $detail" }
        throw 'The Microsoft sign-in expired. Sign in again.'
    }
    Set-GraphAccessToken $result.Payload
}

function Send-LoginMessage {
    param($Command, [string]$Message)
    [Console]::WriteLine('GRAPH:' + (@{ id = $Command.id; event = 'loginMessage'; message = $Message } | ConvertTo-Json -Compress))
    [Console]::Out.Flush()
}

function Connect-GraphWithDeviceCode {
    param($Command)
    # The module's device-code sign-in can succeed and then fail the next call with
    # "DeviceCodeCredential authentication failed: Object reference not set to an instance of an object."
    # It stores the token on one credential and sends the request with a second, empty one.
    $scope = Get-GraphScopeString $Command.scopes
    $started = Invoke-OAuthPost -Uri $script:graphDeviceEndpoint -Body @{
        client_id = $script:graphPublicClientId
        scope = $scope
    }
    $device = $started.Payload
    if ($started.Status -ge 400 -or -not $device.user_code -or -not $device.device_code) {
        $detail = [string]$device.error_description
        if (-not $detail) { $detail = [string]$device.error }
        if ($detail) { throw "Microsoft did not return a sign-in code. $detail" }
        throw 'Microsoft did not return a sign-in code.'
    }
    $message = [string]$device.message
    if (-not $message) {
        $message = "To sign in, use a web browser to open the page https://microsoft.com/devicelogin and enter the code $($device.user_code) to authenticate."
    }
    Send-LoginMessage -Command $Command -Message $message
    $deadline = (Get-Date).AddSeconds([int]$device.expires_in)
    $interval = [Math]::Max(1, [int]$device.interval)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Seconds $interval
        $result = Invoke-OAuthPost -Uri $script:graphTokenEndpoint -Body @{
            grant_type = 'urn:ietf:params:oauth:grant-type:device_code'
            client_id = $script:graphPublicClientId
            device_code = [string]$device.device_code
        }
        $errorCode = [string]$result.Payload.error
        if (-not $errorCode -and $result.Payload.access_token) {
            Set-GraphAccessToken $result.Payload
            return
        }
        switch ($errorCode) {
            'authorization_pending' { continue }
            'slow_down' { $interval += 5; continue }
            'authorization_declined' { throw 'Microsoft sign-in was declined.' }
            'expired_token' { throw 'The sign-in code expired. Sign in again.' }
            default {
                $detail = [string]$result.Payload.error_description
                if ($detail) { throw "Microsoft sign-in failed. $detail" }
                throw 'Microsoft sign-in failed.'
            }
        }
    }
    throw 'The sign-in code expired. Sign in again.'
}

function Hide-GraphSecrets {
    param($Message)
    $text = [string]$Message
    if (-not $script:graphAuth) { return $text }
    foreach ($secret in @($script:graphAuth.access, $script:graphAuth.refresh)) {
        if ($secret) { $text = $text.Replace($secret, '[redacted]') }
    }
    return $text
}

while ($null -ne ($line = [Console]::ReadLine())) {
    $command = $null
    try {
        $command = $line | ConvertFrom-Json
        if (-not $moduleReady) {
            . (Join-Path $PSScriptRoot 'ensure-graph.ps1') -Quiet
            $moduleReady = $true
        }
        $result = $null
        switch ($command.action) {
            'login' {
                Connect-GraphWithDeviceCode $command
                $result = Invoke-MgGraphRequest -Method GET -Uri 'https://graph.microsoft.com/v1.0/me?$select=displayName,userPrincipalName' -OutputType PSObject
            }
            'request' {
                Update-GraphAccessToken
                if (-not (Get-MgContext)) { throw 'Sign in with Microsoft first.' }
                $uri = [Uri]$command.url
                if ($uri.Scheme -ne 'https' -or $uri.Host -ne 'graph.microsoft.com' -or -not $uri.AbsolutePath.StartsWith('/v1.0/')) { throw 'Invalid Graph link.' }
                if ($command.method -notin @('GET','POST')) { throw 'Invalid method.' }
                $parameters = @{ Method = $command.method; Uri = $uri.AbsoluteUri; OutputType = 'PSObject' }
                if ($null -ne $command.body) { $parameters.Body = $command.body | ConvertTo-Json -Depth 30 -Compress; $parameters.ContentType = 'application/json' }
                $result = Invoke-MgGraphRequest @parameters
            }
            default { throw 'Unknown Graph command.' }
        }
        [Console]::WriteLine('GRAPH:' + (@{ id = $command.id; data = $result } | ConvertTo-Json -Depth 50 -Compress))
    } catch {
        $status = Get-GraphHttpStatus -ErrorRecord $_
        $errorMessage = Hide-GraphSecrets $_.Exception.Message
        if ($_.ErrorDetails.Message) {
            try {
                $graphError = $_.ErrorDetails.Message | ConvertFrom-Json
                if ($graphError.error.message) { $errorMessage += ' ' + $graphError.error.message }
            } catch { }
            $errorMessage = Hide-GraphSecrets $errorMessage
        }
        [Console]::WriteLine('GRAPH:' + (@{ id = $command.id; error = $errorMessage; status = $status } | ConvertTo-Json -Depth 10 -Compress))
    }
}
if ($moduleReady -and (Get-MgContext)) { Disconnect-MgGraph | Out-Null }
