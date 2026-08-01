# 🚀 YouTube Ultra Downloader (Max Resolution 4K / 8K)

An ultra-fast, modern YouTube video downloader designed for Windows that downloads videos in **maximum available resolution** (4K UHD, 8K, 1080p 60fps HDR) with crisp audio streams merged using `yt-dlp` and `ffmpeg`.

---

## ✨ Features

- **🔥 Max Resolution Engine**: Merges highest quality video stream (`bestvideo`) + highest quality audio (`bestaudio`) using `ffmpeg`.
- **🎨 Glassmorphism Web Interface**: Sleek dark mode UI with video metadata analyzer (thumbnail, duration, channel, max quality tag).
- **⚡ Live Progress Tracker**: Real-time download percentage, download speed (MB/s), and ETA calculation.
- **📂 File Actions**: Instant "Play Video" and "Open Folder" buttons upon completion.
- **⚙️ Zero Setup Required**: Uses Windows native PowerShell and pre-installed `yt-dlp` & `ffmpeg`.

---

## 🛠️ How to Run

### Method 1: One-Click GUI Launcher (Recommended)
Double-click `Launch-Downloader.bat` in this folder! It automatically starts the local backend server and opens `http://localhost:5000` in your default browser.

### Method 2: Command Line (CLI)
You can also download videos directly from your terminal:

```powershell
# Download in Max Resolution (Default to Downloads folder)
.\cli_download.ps1 -Url "https://www.youtube.com/watch?v=YOUR_VIDEO_ID"

# Download specifically in 4K MKV format
.\cli_download.ps1 -Url "https://www.youtube.com/watch?v=YOUR_VIDEO_ID" -Quality 4K -Format mkv

# Download Audio Only (MP3)
.\cli_download.ps1 -Url "https://www.youtube.com/watch?v=YOUR_VIDEO_ID" -Quality Audio
```

---

## 📁 Download Destination
Downloaded videos are saved automatically to your Windows **Downloads** directory (`C:\Users\<User>\Downloads`).
