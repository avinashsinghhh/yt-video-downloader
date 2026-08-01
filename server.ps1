# ==============================================================================
# YouTube Ultra Downloader - Native PowerShell Web Backend
# Powered by yt-dlp + ffmpeg
# ==============================================================================

$ErrorActionPreference = "Stop"

# Set UTF-8 Output Encoding
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

$Port = 5000
$PublicDir = Join-Path $PSScriptRoot "public"
$DownloadsDir = [System.IO.Path]::Combine($env:USERPROFILE, "Downloads")

# Create synchronized hashtable for active download tracking
$Global:DownloadsState = [hashtable]::Synchronized(@{})

Write-Host "=====================================================" -ForegroundColor Cyan
Write-Host "   🚀 YouTube Ultra Downloader Backend Server" -ForegroundColor Yellow
Write-Host "   Target Download Folder: $DownloadsDir" -ForegroundColor Gray
Write-Host "   Engine: yt-dlp + ffmpeg" -ForegroundColor Gray
Write-Host "=====================================================" -ForegroundColor Cyan

# HTTP Listener Setup
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://localhost:$Port/")

try {
    $listener.Start()
    Write-Host "✅ Server running on http://localhost:$Port/" -ForegroundColor Green
    Write-Host "Press Ctrl+C to terminate server." -ForegroundColor Yellow
} catch {
    Write-Host "❌ Failed to start listener: $_" -ForegroundColor Red
    exit 1
}

# Helper function to read request body string
function Get-RequestBody($context) {
    $reader = New-Object System.IO.StreamReader($context.Request.InputStream, $context.Request.ContentEncoding)
    $body = $reader.ReadToEnd()
    $reader.Close()
    return $body
}

# Helper function to send JSON response
function Send-JsonResponse($context, $object, $statusCode = 200) {
    $json = $object | ConvertTo-Json -Depth 6 -Compress
    $buffer = [System.Text.Encoding]::UTF8.GetBytes($json)
    $context.Response.StatusCode = $statusCode
    $context.Response.ContentType = "application/json; charset=utf-8"
    $context.Response.ContentLength64 = $buffer.Length
    $context.Response.OutputStream.Write($buffer, 0, $buffer.Length)
    $context.Response.OutputStream.Close()
}

# Helper function to send static file response
function Send-FileResponse($context, $filePath) {
    if (-not (Test-Path $filePath -PathType Leaf)) {
        $context.Response.StatusCode = 404
        $context.Response.OutputStream.Close()
        return
    }

    $ext = [System.IO.Path]::GetExtension($filePath).ToLower()
    $contentType = switch ($ext) {
        ".html" { "text/html; charset=utf-8" }
        ".css"  { "text/css; charset=utf-8" }
        ".js"   { "application/javascript; charset=utf-8" }
        ".json" { "application/json; charset=utf-8" }
        ".png"  { "image/png" }
        ".jpg"  { "image/jpeg" }
        ".svg"  { "image/svg+xml" }
        default { "application/octet-stream" }
    }

    $buffer = [System.IO.File]::ReadAllBytes($filePath)
    $context.Response.StatusCode = 200
    $context.Response.ContentType = $contentType
    $context.Response.ContentLength64 = $buffer.Length
    $context.Response.OutputStream.Write($buffer, 0, $buffer.Length)
    $context.Response.OutputStream.Close()
}

# Main Server Listener Loop
while ($listener.IsListening) {
    try {
        $context = $listener.GetContext()
        $request = $context.Request
        $urlPath = $request.Url.AbsolutePath

        # CORS Headers
        $context.Response.Headers.Add("Access-Control-Allow-Origin", "*")
        $context.Response.Headers.Add("Access-Control-Allow-Headers", "Content-Type")
        $context.Response.Headers.Add("Access-Control-Allow-Methods", "GET, POST, OPTIONS")

        if ($request.HttpMethod -eq "OPTIONS") {
            $context.Response.StatusCode = 200
            $context.Response.OutputStream.Close()
            continue
        }

        # Router
        if ($urlPath -eq "/" -or $urlPath -eq "/index.html") {
            Send-FileResponse $context (Join-Path $PublicDir "index.html")
        }
        elseif ($urlPath.StartsWith("/api/config")) {
            Send-JsonResponse $context @{ downloadPath = $DownloadsDir }
        }
        elseif ($urlPath.StartsWith("/api/info") -and $request.HttpMethod -eq "POST") {
            $jsonStr = Get-RequestBody $context
            $body = $jsonStr | ConvertFrom-Json
            $videoUrl = $body.url

            if ([string]::IsNullOrWhiteSpace($videoUrl)) {
                Send-JsonResponse $context @{ error = "URL is required" } 400
                continue
            }

            # Fetch metadata via yt-dlp -j
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = "yt-dlp.exe"
            $psi.Arguments = "--dump-single-json --no-playlist `"$videoUrl`""
            $psi.RedirectStandardOutput = $true
            $psi.RedirectStandardError = $true
            $psi.UseShellExecute = $false
            $psi.CreateNoWindow = $true
            $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8

            $proc = [System.Diagnostics.Process]::Start($psi)
            $stdout = $proc.StandardOutput.ReadToEnd()
            $stderr = $proc.StandardError.ReadToEnd()
            $proc.WaitForExit()

            if ($proc.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($stdout)) {
                Send-JsonResponse $context @{ error = "Could not fetch video info. Please verify URL." } 500
                continue
            }

            try {
                $meta = $stdout | ConvertFrom-Json

                $maxHeight = 0
                if ($meta.formats) {
                    foreach ($f in $meta.formats) {
                        if ($f.height -and $f.height -gt $maxHeight) {
                            $maxHeight = $f.height
                        }
                    }
                }
                if ($maxHeight -eq 0 -and $meta.height) { $maxHeight = $meta.height }

                $maxResLabel = if ($maxHeight -ge 4320) { "8K UHD ($maxHeight" + "p)" }
                               elseif ($maxHeight -ge 2160) { "4K UHD ($maxHeight" + "p)" }
                               elseif ($maxHeight -ge 1440) { "2K QHD ($maxHeight" + "p)" }
                               elseif ($maxHeight -ge 1080) { "1080p Full HD" }
                               elseif ($maxHeight -gt 0) { "$maxHeight" + "p" }
                               else { "Max Available" }

                # Calculate format filesize and download time estimates
                $duration = if ($meta.duration) { [double]$meta.duration } else { 180.0 }
                $estimates = @{}

                # Helper to format bytes
                function Format-Bytes($bytes) {
                    if ($bytes -ge 1GB) { return "{0:N2} GB" -f ($bytes / 1GB) }
                    elseif ($bytes -ge 1MB) { return "{0:N1} MB" -f ($bytes / 1MB) }
                    elseif ($bytes -ge 1KB) { return "{0:N0} KB" -f ($bytes / 1KB) }
                    else { return "$bytes Bytes" }
                }

                # Helper to format time
                function Format-TimeSecs($secs) {
                    if ($secs -ge 3600) {
                        $h = [math]::Floor($secs / 3600)
                        $m = [math]::Floor(($secs % 3600) / 60)
                        return "~$h hr $m min"
                    } elseif ($secs -ge 60) {
                        $m = [math]::Floor($secs / 60)
                        $s = [math]::Round($secs % 60)
                        return "~$m min $s sec"
                    } else {
                        $s = [math]::Max(1, [math]::Round($secs))
                        return "~$s sec"
                    }
                }

                # Estimate sizes per quality target
                $targets = @("max", "2160p", "1440p", "1080p", "720p", "480p", "audio")
                $avgSpeedBytesPerSec = 10 * 1024 * 1024 # Assumed average ~10 MB/s connection

                foreach ($t in $targets) {
                    $estBytes = 0

                    if ($t -eq "audio") {
                        # ~160 kbps average audio
                        $estBytes = [math]::Round($duration * (160 * 1000 / 8))
                    } else {
                        $targetHeight = switch ($t) {
                            "2160p" { 2160 }
                            "1440p" { 1440 }
                            "1080p" { 1080 }
                            "720p"  { 720 }
                            "480p"  { 480 }
                            default { $maxHeight }
                        }

                        # Find matching video stream size or calculate from tbr
                        $vFormat = $null
                        if ($meta.formats) {
                            $vCandidates = $meta.formats | Where-Object { $_.vcodec -and $_.vcodec -ne "none" -and $_.height -and $_.height -le $targetHeight } | Sort-Object height -Descending
                            if ($vCandidates) { $vFormat = $vCandidates[0] }
                        }

                        if ($vFormat) {
                            if ($vFormat.filesize) { $estBytes += $vFormat.filesize }
                            elseif ($vFormat.filesize_approx) { $estBytes += $vFormat.filesize_approx }
                            elseif ($vFormat.tbr) { $estBytes += [math]::Round($duration * ($vFormat.tbr * 1000 / 8)) }
                        }

                        # Add audio stream estimate (~128 kbps)
                        if ($estBytes -eq 0) {
                            # Fallback bitrate table if yt-dlp format info sparse
                            $mbPerMin = switch ($targetHeight) {
                                { $_ -ge 2160 } { 140 }
                                { $_ -ge 1440 } { 75 }
                                { $_ -ge 1080 } { 35 }
                                { $_ -ge 720 }  { 18 }
                                default { 10 }
                            }
                            $estBytes = [math]::Round(($duration / 60.0) * $mbPerMin * 1024 * 1024)
                        } else {
                            $estBytes += [math]::Round($duration * (128 * 1000 / 8))
                        }
                    }

                    $estTimeSecs = [math]::Max(1, [math]::Round($estBytes / $avgSpeedBytesPerSec))

                    $estimates[$t] = @{
                        sizeFormatted = Format-Bytes $estBytes
                        sizeBytes = $estBytes
                        timeFormatted = Format-TimeSecs $estTimeSecs
                        timeSecs = $estTimeSecs
                    }
                }

                $responseObj = @{
                  title = $meta.title
                  thumbnail = $meta.thumbnail
                  duration = $meta.duration
                  channel = if ($meta.channel) { $meta.channel } else { $meta.uploader }
                  uploader = $meta.uploader
                  maxHeight = $maxHeight
                  maxResolution = $maxResLabel
                  estimates = $estimates
                }

                Send-JsonResponse $context $responseObj
            } catch {
                Send-JsonResponse $context @{ error = "Error parsing video metadata" } 500
            }
        }
        elseif ($urlPath.StartsWith("/api/download") -and $request.HttpMethod -eq "POST") {
            $jsonStr = Get-RequestBody $context
            $body = $jsonStr | ConvertFrom-Json
            $id = $body.id
            $videoUrl = $body.url
            $quality = $body.quality
            $container = if ($body.format) { $body.format } else { "mp4" }

            if ([string]::IsNullOrWhiteSpace($id) -or [string]::IsNullOrWhiteSpace($videoUrl)) {
                Send-JsonResponse $context @{ error = "Missing ID or URL" } 400
                continue
            }

            # Initialize download state
            $Global:DownloadsState[$id] = [hashtable]::Synchronized(@{
                id = $id
                url = $videoUrl
                quality = $quality
                format = $container
                status = "downloading"
                progress = 0.0
                speed = "0.0 MB/s"
                eta = "--:--"
                title = "YouTube Video"
                thumbnail = ""
                filePath = ""
                fileSize = ""
                error = ""
            })

            # Build yt-dlp arguments for MAX RESOLUTION
            $outputTmpl = Join-Path $DownloadsDir "%(title)s [%(resolution)s] [%(id)s].%(ext)s"
            
            $ytArgs = @("--newline", "--no-mtime", "--no-playlist")

            if ($quality -eq "audio") {
                $ytArgs += @("-x", "--audio-format", "mp3", "--audio-quality", "0")
                $outputTmpl = Join-Path $DownloadsDir "%(title)s [MP3] [%(id)s].%(ext)s"
            } else {
                # Format selection logic for MAX quality video + audio merging
                $formatSelector = switch ($quality) {
                    "2160p" { "bestvideo[height<=?2160]+bestaudio/best" }
                    "1440p" { "bestvideo[height<=?1440]+bestaudio/best" }
                    "1080p" { "bestvideo[height<=?1080]+bestaudio/best" }
                    "720p"  { "bestvideo[height<=?720]+bestaudio/best" }
                    "480p"  { "bestvideo[height<=?480]+bestaudio/best" }
                    default { "bv*+ba/best" } # Absolute max resolution (4K/8K HDR 60fps)
                }

                $ytArgs += @("-f", $formatSelector, "--merge-output-format", $container)
            }

            $ytArgs += @("-o", "`"$outputTmpl`"", "`"$videoUrl`"")
            $argString = $ytArgs -join " "

            # Launch background download thread
            $rs = [runspacefactory]::CreateRunspace()
            $rs.Open()
            $ps = [powershell]::Create()
            $ps.Runspace = $rs

            $scriptBlock = {
                param($id, $argStr, $stateMap, $downloadsDir)

                $psi = New-Object System.Diagnostics.ProcessStartInfo
                $psi.FileName = "yt-dlp.exe"
                $psi.Arguments = $argStr
                $psi.RedirectStandardOutput = $true
                $psi.RedirectStandardError = $true
                $psi.UseShellExecute = $false
                $psi.CreateNoWindow = $true
                $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8

                $proc = [System.Diagnostics.Process]::Start($psi)

                while (-not $proc.HasExited) {
                    $line = $proc.StandardOutput.ReadLine()
                    if ($line) {
                        # Match progress line: [download]  45.2% of  120.50MiB at  12.40MiB/s ETA 00:05
                        if ($line -match "\[download\]\s+([\d\.]+)%\s+of\s+([~\w\.]+)\s+at\s+([\w\./]+)\s+ETA\s+([\d:]+)") {
                            $stateMap[$id].progress = [double]$Matches[1]
                            $stateMap[$id].fileSize = $Matches[2]
                            $stateMap[$id].speed = $Matches[3]
                            $stateMap[$id].eta = $Matches[4]
                            $stateMap[$id].status = "downloading"
                        }
                        elseif ($line -match "\[ffmpeg\]\s+Merging") {
                            $stateMap[$id].status = "merging"
                        }
                        elseif ($line -match "\[download\]\s+100%") {
                            $stateMap[$id].progress = 99.9
                        }
                        elseif ($line -match "\[download\] Destination:\s+(.+)$") {
                            $stateMap[$id].filePath = $Matches[1].Trim()
                        }
                        elseif ($line -match "\[Merger\] Merging formats into `"?(.+?)`"?$") {
                            $stateMap[$id].filePath = $Matches[1].Trim()
                        }
                    }
                }

                $proc.WaitForExit()

                if ($proc.ExitCode -eq 0) {
                    $stateMap[$id].progress = 100.0
                    $stateMap[$id].status = "completed"
                    if ([string]::IsNullOrWhiteSpace($stateMap[$id].filePath)) {
                        $stateMap[$id].filePath = $downloadsDir
                    }
                } else {
                    $errLine = $proc.StandardError.ReadToEnd()
                    $stateMap[$id].status = "failed"
                    $stateMap[$id].error = if ($errLine) { $errLine } else { "Download process exited with error code $($proc.ExitCode)" }
                }
            }

            [void]$ps.AddScript($scriptBlock).AddArgument($id).AddArgument($argString).AddArgument($Global:DownloadsState).AddArgument($DownloadsDir)
            [void]$ps.BeginInvoke()

            Send-JsonResponse $context @{ status = "started"; id = $id }
        }
        elseif ($urlPath.StartsWith("/api/progress")) {
            $id = $request.QueryString["id"]
            if ($id -and $Global:DownloadsState.ContainsKey($id)) {
                Send-JsonResponse $context $Global:DownloadsState[$id]
            } else {
                Send-JsonResponse $context @{ error = "Download ID not found" } 404
            }
        }
        elseif ($urlPath.StartsWith("/api/open-folder") -and $request.HttpMethod -eq "POST") {
            $jsonStr = Get-RequestBody $context
            $body = $jsonStr | ConvertFrom-Json
            $path = $body.path

            if ($path -and (Test-Path $path)) {
                Start-Process "explorer.exe" -ArgumentList "/select,`"$path`""
            } else {
                Start-Process "explorer.exe" -ArgumentList "`"$DownloadsDir`""
            }
            Send-JsonResponse $context @{ success = $true }
        }
        elseif ($urlPath.StartsWith("/api/open-file") -and $request.HttpMethod -eq "POST") {
            $jsonStr = Get-RequestBody $context
            $body = $jsonStr | ConvertFrom-Json
            $path = $body.path

            if ($path -and (Test-Path $path)) {
                Invoke-Item "`"$path`""
                Send-JsonResponse $context @{ success = $true }
            } else {
                Send-JsonResponse $context @{ error = "File not found" } 404
            }
        }
        else {
            # Static files fallback
            $relPath = $urlPath.TrimStart('/')
            $targetFile = Join-Path $PublicDir $relPath
            Send-FileResponse $context $targetFile
        }
    }
    catch {
        Write-Host "Error handling request: $_" -ForegroundColor Red
    }
}
