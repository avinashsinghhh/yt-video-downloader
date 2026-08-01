<#
.SYNOPSIS
    YouTube Max Resolution Video Downloader CLI Tool
.DESCRIPTION
    Downloads YouTube videos in maximum available resolution (4K/8K/1080p) using yt-dlp and ffmpeg.
.EXAMPLE
    .\cli_download.ps1 -Url "https://www.youtube.com/watch?v=dQw4w9WgXcQ"
    .\cli_download.ps1 -Url "https://www.youtube.com/watch?v=dQw4w9WgXcQ" -Quality 4K -Format mkv
    .\cli_download.ps1 -Url "https://www.youtube.com/watch?v=dQw4w9WgXcQ" -Quality Audio
#>

param(
    [Parameter(Mandatory=$true, Position=0)]
    [string]$Url,

    [Parameter(Mandatory=$false)]
    [ValidateSet("Max", "4K", "1440p", "1080p", "720p", "Audio")]
    [string]$Quality = "Max",

    [Parameter(Mandatory=$false)]
    [ValidateSet("mp4", "mkv", "webm", "mp3")]
    [string]$Format = "mp4",

    [Parameter(Mandatory=$false)]
    [string]$OutputDir = [System.IO.Path]::Combine($env:USERPROFILE, "Downloads")
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

Write-Host "=====================================================" -ForegroundColor Cyan
Write-Host "   YouTube Ultra Downloader CLI Engine" -ForegroundColor Yellow
Write-Host "   Target URL : $Url" -ForegroundColor Gray
Write-Host "   Quality    : $Quality" -ForegroundColor Gray
Write-Host "   Format     : $Format" -ForegroundColor Gray
Write-Host "   Output Dir : $OutputDir" -ForegroundColor Gray
Write-Host "=====================================================" -ForegroundColor Cyan

if (-not (Test-Path $OutputDir)) {
    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
}

$outputTmpl = Join-Path $OutputDir "%(title)s [%(resolution)s] [%(id)s].%(ext)s"

$ytArgs = @(
    "--no-mtime",
    "--no-playlist"
)

if ($Quality -eq "Audio" -or $Format -eq "mp3") {
    $outputTmpl = Join-Path $OutputDir "%(title)s [MP3] [%(id)s].%(ext)s"
    $ytArgs += @("-x", "--audio-format", "mp3", "--audio-quality", "0")
} else {
    $formatSelector = switch ($Quality) {
        "4K"    { "bestvideo[height<=?2160]+bestaudio/best" }
        "1440p" { "bestvideo[height<=?1440]+bestaudio/best" }
        "1080p" { "bestvideo[height<=?1080]+bestaudio/best" }
        "720p"  { "bestvideo[height<=?720]+bestaudio/best" }
        default { "bv*+ba/best" } # Max available (4K/8K 60fps HDR)
    }

    $ytArgs += @("-f", $formatSelector, "--merge-output-format", $Format)
}

$ytArgs += @("-o", "`"$outputTmpl`"", "`"$Url`"")

Write-Host "Launching yt-dlp download process..." -ForegroundColor Green
$argStr = $ytArgs -join " "

Start-Process -FilePath "yt-dlp.exe" -ArgumentList $argStr -NoNewWindow -Wait

Write-Host ""
Write-Host "Finished downloading! Saved to: $OutputDir" -ForegroundColor Green
