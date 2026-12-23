param([switch]$CheckOnly, [ValidateSet('auto','usb','wireless')][string]$Connection = '')
$ErrorActionPreference = "Stop"
$AppDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Config = @{}
$configPath = Join-Path $AppDir "config.txt"
if (Test-Path -LiteralPath $configPath) {
    foreach ($line in Get-Content -LiteralPath $configPath -Encoding UTF8) {
        $t = $line.Trim()
        if (-not $t -or $t.StartsWith("#")) { continue }
        $i = $t.IndexOf("=")
        if ($i -gt 0) { $Config[$t.Substring(0,$i).Trim()] = $t.Substring($i+1).Trim() }
    }
}
function Cfg($name, $default) {
    if ($Config.ContainsKey($name) -and $Config[$name]) { return $Config[$name] }
    return $default
}
function Find-ScrcpyDir {
    $candidates = @()
    if ($Config.ContainsKey("ScrcpyDir") -and $Config["ScrcpyDir"]) {
        $configured = $Config["ScrcpyDir"]
        if (-not [IO.Path]::IsPathRooted($configured)) { $configured = Join-Path $AppDir $configured }
        $candidates += $configured
    }
    $candidates += $AppDir
    $candidates += (Join-Path $AppDir "scrcpy")
    Get-ChildItem -LiteralPath $AppDir -Directory -Filter "scrcpy*" -ErrorAction SilentlyContinue | ForEach-Object {
        $candidates += $_.FullName
        Get-ChildItem -LiteralPath $_.FullName -Directory -Filter "scrcpy*" -ErrorAction SilentlyContinue | ForEach-Object { $candidates += $_.FullName }
    }
    foreach ($base in @("$env:USERPROFILE\Downloads", "F:\alprg\Downloads", "D:\Downloads")) {
        if (Test-Path -LiteralPath $base) {
            Get-ChildItem -LiteralPath $base -Directory -Filter "scrcpy*" -ErrorAction SilentlyContinue | ForEach-Object {
                $candidates += $_.FullName
                Get-ChildItem -LiteralPath $_.FullName -Directory -Filter "scrcpy*" -ErrorAction SilentlyContinue | ForEach-Object { $candidates += $_.FullName }
            }
        }
    }
    $valid = @()
    foreach ($dir in $candidates) {
        if ((Test-Path -LiteralPath (Join-Path $dir "adb.exe")) -and
            ((Test-Path -LiteralPath (Join-Path $dir "scrcpy-server")) -or (Test-Path -LiteralPath (Join-Path $dir "scrcpy-server-v5.0.1")))) {
            $version = [version]"0.0"
            if ($dir -match "v(\d+\.\d+(?:\.\d+)?)") { $version = [version]$matches[1] }
            $valid += [pscustomobject]@{ Dir = $dir; Version = $version }
        }
    }
    if ($valid.Count -gt 0) {
        $bundled = @($valid | Where-Object { $_.Dir.StartsWith($AppDir) })
        if ($bundled.Count -gt 0) {
            return ($bundled | Sort-Object Version -Descending | Select-Object -First 1).Dir
        }
        return ($valid | Sort-Object Version -Descending | Select-Object -First 1).Dir
    }
    return $null
}
function Find-GstLaunch {
    if ($Config.ContainsKey("GstLaunch") -and $Config["GstLaunch"] -and (Test-Path -LiteralPath $Config["GstLaunch"])) {
        return $Config["GstLaunch"]
    }
    $cmd = Get-Command "gst-launch-1.0.exe" -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    foreach ($p in @(
        "C:\Program Files\gstreamer\1.0\mingw_x86_64\bin\gst-launch-1.0.exe",
        "C:\Program Files\gstreamer\1.0\msvc_x86_64\bin\gst-launch-1.0.exe")) {
        if (Test-Path -LiteralPath $p) { return $p }
    }
    return $null
}
function Invoke-AdbQuiet($adb, [string[]]$Arguments) {
    $prev = $ErrorActionPreference
    try { $ErrorActionPreference = "Continue"; & $adb @Arguments 2>$null | Out-Null }
    catch {}
    finally { $ErrorActionPreference = $prev }
}

$ScrcpyDir = Find-ScrcpyDir
if (-not $ScrcpyDir) { throw "scrcpy folder not found. Write ScrcpyDir=... in config.txt" }
$adb = Join-Path $ScrcpyDir "adb.exe"
$serverFile = @("scrcpy-server","scrcpy-server-v5.0.1") | ForEach-Object { Join-Path $ScrcpyDir $_ } |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
$gstLaunch = Find-GstLaunch
if (-not $gstLaunch) { throw "gst-launch-1.0.exe not found. Write GstLaunch=... in config.txt" }

$VideoBitRate = [int](Cfg "VideoBitRate" "16000000")
$MaxFps = [int](Cfg "MaxFps" "60")
$VideoRtpPort = [int](Cfg "VideoRtpPort" "5006")
$AudioRtpPort = [int](Cfg "AudioRtpPort" "5008")
$TcpPort = [int](Cfg "TcpPort" "12345")
$Serial = Cfg "Serial" ""
$ServerVersion = Cfg "ServerVersion" ""
if (-not $ServerVersion) {
    if ($ScrcpyDir -match "v(\d+\.\d+(?:\.\d+)?)") { $ServerVersion = $matches[1] } else { $ServerVersion = "5.0.1" }
}

if (-not $Connection) { $Connection = Cfg "Connection" "auto" }
Invoke-AdbQuiet $adb @("start-server")
if (-not $Serial) {
    $lines = & $adb devices 2>$null
    $found = @()
    foreach ($line in $lines) {
        if ($line -match "^(\S+)\s+device$") {
            $foundSerial = $matches[1]
            $kind = if ($foundSerial -match "_adb-tls-connect") { "wireless" } else { "usb" }
            if ($Connection -eq "usb" -and $kind -ne "usb") { continue }
            if ($Connection -eq "wireless" -and $kind -ne "wireless") { continue }
            $found += [pscustomobject]@{ Serial = $foundSerial; Kind = $kind }
        }
    }
    if ($found.Count -eq 0) { throw "No $Connection device found. Connect the phone and allow debugging." }
    $serialContains = Cfg "SerialContains" ""
    $defaultIndex = 0
    if ($serialContains) {
        for ($i = 0; $i -lt $found.Count; $i++) {
            if ($found[$i].Serial -like "*$serialContains*") { $defaultIndex = $i; break }
        }
    }
    Write-Host "Devices:"
    for ($i = 0; $i -lt $found.Count; $i++) {
        $mark = if ($i -eq $defaultIndex) { " (default)" } else { "" }
        Write-Host ("  {0}: [{1}] {2}{3}" -f ($i + 1), $found[$i].Kind, $found[$i].Serial, $mark)
    }
    $choice = Read-Host "Select device number (Enter = default)"
    if ([string]::IsNullOrWhiteSpace($choice)) {
        $Serial = $found[$defaultIndex].Serial
    } else {
        $num = 0
        if (-not [int]::TryParse($choice, [ref]$num) -or $num -lt 1 -or $num -gt $found.Count) {
            throw "Invalid device number: $choice"
        }
        $Serial = $found[$num - 1].Serial
    }
}

Write-Host "scrcpy dir : $ScrcpyDir"
Write-Host "gst-launch : $gstLaunch"
Write-Host "device     : $Serial"
Write-Host "bitrate    : $VideoBitRate"
Write-Host "server ver : $ServerVersion"
if ($CheckOnly) {
    & $adb devices -l
    Write-Host "Check OK."
    return
}

$state = $null
for ($attempt = 0; $attempt -lt 20; $attempt++) {
    $prev = $ErrorActionPreference
    try { $ErrorActionPreference = "Continue"; $state = (& $adb -s $Serial get-state 2>$null | Select-Object -First 1) }
    finally { $ErrorActionPreference = $prev }
    if ($state -eq "device") { break }
    Start-Sleep -Milliseconds 500
}
if ($state -ne "device") { throw "Device $Serial is not ready: $state" }

$scid = "{0:x8}" -f (Get-Random -Minimum 1 -Maximum 0x7fffffff)
$remoteJar = "/data/local/tmp/scrcpy-obs-direct-$scid.jar"
$abstractSocket = "localabstract:scrcpy_$scid"

Write-Host "Pushing scrcpy-server ..."
& $adb -s $Serial push $serverFile $remoteJar | Out-Host
if ($LASTEXITCODE -ne 0) { throw "adb push failed." }
Invoke-AdbQuiet $adb @("-s", $Serial, "forward", "--remove", "tcp:$TcpPort")
& $adb -s $Serial forward "tcp:$TcpPort" $abstractSocket | Out-Host
if ($LASTEXITCODE -ne 0) { throw "adb forward failed." }

$serverArgs = @("-s", $Serial, "shell", "CLASSPATH=$remoteJar", "app_process", "/",
    "com.genymobile.scrcpy.Server", $ServerVersion, "scid=$scid", "tunnel_forward=true",
    "video=true", "audio=true", "audio_codec=raw", "control=false", "cleanup=false",
    "raw_stream=true", "video_codec=h264",
    "video_bit_rate=$VideoBitRate")
$sdk = 0
try { $sdk = [int]((& $adb -s $Serial shell getprop ro.build.version.sdk 2>$null | Select-Object -First 1).Trim()) } catch {}
if ($MaxFps -gt 0 -and $sdk -ge 31) { $serverArgs += "max_fps=$MaxFps" }

Write-Host "Starting headless scrcpy-server (no window) ..."
$serverProcess = Start-Process -FilePath $adb -ArgumentList $serverArgs -NoNewWindow -PassThru
Start-Sleep -Milliseconds 800
if ($serverProcess.HasExited) { throw "scrcpy-server exited immediately." }

$videoArgs = @("-v", "tcpclientsrc", "host=127.0.0.1", "port=$TcpPort", "blocksize=131072", "!",
    "h264parse", "!", "queue", "max-size-buffers=0", "max-size-bytes=0", "max-size-time=0", "!",
    "rtph264pay", "config-interval=-1", "aggregate-mode=zero-latency", "pt=96", "mtu=512", "!",
    "udpsink", "host=127.0.0.1", "port=$VideoRtpPort", "buffer-size=67108864", "sync=false", "async=false")
if (-not $AudioOutput) { $AudioOutput = Cfg "AudioOutput" "rtp" }
if ($AudioOutput -eq "wasapi") {
    $audioArgs = @("-v", "tcpclientsrc", "host=127.0.0.1", "port=$TcpPort", "blocksize=4096", "!",
        "audio/x-raw,format=(string)S16LE,rate=(int)48000,channels=(int)2,layout=(string)interleaved", "!",
        "queue", "max-size-time=100000000", "leaky=downstream", "!", "audioconvert", "!", "audioresample", "!",
        "wasapi2sink", "sync=true", "async=false")
} else {
    $audioArgs = @("-v", "tcpclientsrc", "host=127.0.0.1", "port=$TcpPort", "blocksize=4096", "!",
        "audio/x-raw,format=(string)S16LE,rate=(int)48000,channels=(int)2,layout=(string)interleaved", "!",
        "audiorate", "skip-to-first=true", "!", "tee", "name=t",
        "t.", "!", "queue", "!", "audioconvert", "!",
        "audio/x-raw,format=(string)S16BE,rate=(int)48000,channels=(int)2,layout=(string)interleaved", "!",
        "rtpL16pay", "pt=97", "mtu=1200", "!",
        "udpsink", "host=127.0.0.1", "port=$AudioRtpPort", "buffer-size=67108864", "sync=false", "async=false",
        "t.", "!", "queue", "!", "audioconvert", "!",
        "audio/x-raw,format=(string)S16LE,rate=(int)48000,channels=(int)2,layout=(string)interleaved", "!",
        "opusenc", "frame-size=20", "bitrate=192000", "!", "rtpopuspay", "pt=97", "mtu=1200", "!",
        "udpsink", "host=127.0.0.1", "port=5010", "buffer-size=67108864", "sync=false", "async=false")
}

$videoProcess = $null; $audioProcess = $null
try {
    Write-Host "Starting video bridge -> RTP/UDP $VideoRtpPort"
    $videoProcess = Start-Process -FilePath $gstLaunch -ArgumentList $videoArgs -NoNewWindow -PassThru
    Start-Sleep -Milliseconds 1000
    Write-Host "Starting audio bridge -> RTP/UDP $AudioRtpPort"
    $audioProcess = Start-Process -FilePath $gstLaunch -ArgumentList $audioArgs -NoNewWindow -PassThru
    Write-Host "Running. Close this window to stop."
    $videoProcess.WaitForExit()
}
finally {
    Write-Host "Cleaning up ..."
    foreach ($p in @($audioProcess, $videoProcess, $serverProcess)) {
        if ($p -and -not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
    }
    Invoke-AdbQuiet $adb @("-s", $Serial, "forward", "--remove", "tcp:$TcpPort")
    Invoke-AdbQuiet $adb @("-s", $Serial, "shell", "rm", "-f", $remoteJar)
}
