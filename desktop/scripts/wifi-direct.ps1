# Windows PowerShell 5.1. Advertise a temporary Wi-Fi Direct legacy group.
# The phone joins through Wi-Fi settings. The LazyDeck daemon must already be running.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Devices.WiFiDirect.WiFiDirectAdvertisementPublisher, Windows.Devices.WiFiDirect, ContentType=WindowsRuntime]
$null = [Windows.Security.Credentials.PasswordCredential, Windows.Security.Credentials, ContentType=WindowsRuntime]
$publisher = [Windows.Devices.WiFiDirect.WiFiDirectAdvertisementPublisher]::new()
$publisher.Advertisement.IsAutonomousGroupOwnerEnabled = $true
$legacy = $publisher.Advertisement.LegacySettings
$legacy.IsEnabled = $true
$random = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$bytes = New-Object byte[] 15
$random.GetBytes($bytes)
$random.Dispose()
$credential = [Windows.Security.Credentials.PasswordCredential]::new()
$credential.Password = [Convert]::ToBase64String($bytes)
$legacy.Passphrase = $credential
$before = @(Get-NetIPAddress -AddressFamily IPv4 | Select-Object -ExpandProperty IPAddress)
try {
    $publisher.Start()
    for ($attempt = 0; $attempt -lt 20 -and "$($publisher.Status)" -ne 'Started'; $attempt++) {
        Start-Sleep -Milliseconds 250
    }
    if ("$($publisher.Status)" -ne 'Started') { throw "Wi-Fi Direct unavailable: $($publisher.Status)" }
    Write-Host "Join Wi-Fi: $($legacy.Ssid)"
    Write-Host "Temporary password: $($credential.Password)"
    Write-Host 'Keep this window open. Press Ctrl+C to stop.'
    $shown = @()
    while ("$($publisher.Status)" -eq 'Started') {
        foreach ($address in Get-NetIPAddress -AddressFamily IPv4) {
            $ip = $address.IPAddress
            if ($ip -notin $before -and $ip -notin $shown -and $ip -notlike '169.254.*') {
                Write-Host "New interface $($address.InterfaceAlias) - LazyDeck candidate IP: $ip"
                $shown += $ip
            }
        }
        Start-Sleep -Seconds 2
    }
} finally {
    $publisher.Stop()
}
