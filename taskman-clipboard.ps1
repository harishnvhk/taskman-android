$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Windows.Forms

if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    Write-Error 'Run this script with powershell.exe -STA.'
    exit 1
}

$phoneIp = Read-Host 'Phone IP address'
$pairingCode = (Read-Host 'Pairing code').Trim().ToUpperInvariant()
$port = 47821
$encoding = New-Object System.Text.UTF8Encoding($false)
$maxClipboardBytes = 128 * 1024

function Send-JsonLine {
    param(
        [System.Net.Sockets.NetworkStream] $Stream,
        [System.Text.UTF8Encoding] $Encoding,
        [hashtable] $Message
    )

    $json = ConvertTo-Json -InputObject $Message -Compress -Depth 4
    $bytes = $Encoding.GetBytes($json + "`n")
    $Stream.Write($bytes, 0, $bytes.Length)
}

Write-Host 'Connecting to Taskman. Press Ctrl+C to stop.'

while ($true) {
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $client.NoDelay = $true
        $client.Connect($phoneIp, $port)
        $stream = $client.GetStream()
        $stream.ReadTimeout = 100
        Send-JsonLine -Stream $stream -Encoding $encoding -Message @{ type = 'hello'; code = $pairingCode }

        $decoder = $encoding.GetDecoder()
        $bytes = New-Object byte[] 4096
        $chars = New-Object char[] 8192
        $pending = New-Object System.Text.StringBuilder
        $ready = $false
        $initialSent = $false
        $lastClipboard = ''
        Write-Host "Connected to $phoneIp. Waiting for pairing..."

        while ($client.Connected) {
            if ($stream.DataAvailable) {
                $count = $stream.Read($bytes, 0, $bytes.Length)
                if ($count -le 0) { break }
                $charCount = $decoder.GetChars($bytes, 0, $count, $chars, 0)
                [void]$pending.Append($chars, 0, $charCount)

                while ($true) {
                    $buffer = $pending.ToString()
                    $newline = $buffer.IndexOf("`n")
                    if ($newline -lt 0) { break }
                    $line = $buffer.Substring(0, $newline).TrimEnd("`r")
                    [void]$pending.Remove(0, $newline + 1)
                    if ([string]::IsNullOrWhiteSpace($line)) { continue }

                    $message = ConvertFrom-Json -InputObject $line
                    if ($message.type -eq 'ready' -and -not $initialSent) {
                        $ready = $true
                        try {
                            $lastClipboard = [System.Windows.Forms.Clipboard]::GetText()
                        } catch {
                            Write-Warning "Could not read the PC clipboard: $($_.Exception.Message)"
                            $lastClipboard = ''
                        }
                        Send-JsonLine -Stream $stream -Encoding $encoding -Message @{ type = 'initial'; text = $lastClipboard }
                        $initialSent = $true
                        Write-Host 'Paired. Text clipboard sync is active.'
                    } elseif ($message.type -eq 'clipboard' -and $ready -and $message.text -is [string]) {
                        $remoteText = [string]$message.text
                        if ($remoteText -ne $lastClipboard) {
                            try {
                                if ($remoteText.Length -eq 0) {
                                    [System.Windows.Forms.Clipboard]::Clear()
                                } else {
                                    [System.Windows.Forms.Clipboard]::SetText($remoteText)
                                }
                                $lastClipboard = $remoteText
                            } catch {
                                Write-Warning "Could not update the PC clipboard: $($_.Exception.Message)"
                            }
                        }
                    }
                }
            }

            if ($ready) {
                try {
                    $currentClipboard = [System.Windows.Forms.Clipboard]::GetText()
                    if ($currentClipboard -ne $lastClipboard) {
                        if ($encoding.GetByteCount($currentClipboard) -le $maxClipboardBytes) {
                            Send-JsonLine -Stream $stream -Encoding $encoding -Message @{ type = 'clipboard'; text = $currentClipboard }
                        } else {
                            Write-Warning 'Clipboard text exceeds the 128 KB sync limit; it was not sent.'
                        }
                        $lastClipboard = $currentClipboard
                    }
                } catch {
                    Write-Warning "Could not read the PC clipboard: $($_.Exception.Message)"
                }
            }

            Start-Sleep -Milliseconds 80
        }

        if (-not $ready) {
            Write-Warning 'Pairing failed or the phone stopped sharing. Check the IP and pairing code.'
        } else {
            Write-Host 'Connection lost. Reconnecting...'
        }
    } catch {
        Write-Warning "Could not connect: $($_.Exception.Message)"
    } finally {
        if ($null -ne $stream) { $stream.Dispose() }
        $client.Dispose()
    }

    Start-Sleep -Seconds 2
}
