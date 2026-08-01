/**
 * YouTube Ultra Downloader - Client Logic
 */

document.addEventListener('DOMContentLoaded', () => {
  // Elements
  const urlInput = document.getElementById('video-url');
  const btnClear = document.getElementById('btn-clear');
  const btnPaste = document.getElementById('btn-paste');
  const btnFetch = document.getElementById('btn-fetch');
  const presetChips = document.querySelectorAll('.preset-chip');

  const infoLoader = document.getElementById('info-loader');
  const previewSection = document.getElementById('preview-section');

  const videoThumbnail = document.getElementById('video-thumbnail');
  const videoDuration = document.getElementById('video-duration');
  const videoTitle = document.getElementById('video-title');
  const videoUploader = document.getElementById('video-uploader');
  const maxResTag = document.getElementById('max-res-tag');

  const selectQuality = document.getElementById('select-quality');
  const selectContainer = document.getElementById('select-container');
  const outputFolderPath = document.getElementById('output-folder-path');
  const btnOpenOutputFolder = document.getElementById('btn-open-output-folder');
  const btnStartDownload = document.getElementById('btn-start-download');

  const downloadsList = document.getElementById('downloads-list');
  const emptyState = document.getElementById('empty-state');
  const btnClearHistory = document.getElementById('btn-clear-history');

  // State
  let currentVideoInfo = null;
  let activeDownloads = new Map(); // id -> download item element
  let pollIntervals = new Map(); // id -> interval handle

  // Initial setup
  fetchDefaultDownloadPath();
  loadHistory();

  // Input events
  urlInput.addEventListener('input', () => {
    btnClear.style.display = urlInput.value ? 'block' : 'none';
  });

  btnClear.addEventListener('click', () => {
    urlInput.value = '';
    btnClear.style.display = 'none';
    urlInput.focus();
  });

  btnPaste.addEventListener('click', async () => {
    try {
      const text = await navigator.clipboard.readText();
      if (text) {
        urlInput.value = text;
        btnClear.style.display = 'block';
        showToast('Pasted URL from clipboard', 'success');
        fetchVideoInfo();
      }
    } catch (err) {
      showToast('Could not read clipboard. Please paste manually.', 'error');
    }
  });

  // Preset chips click
  presetChips.forEach(chip => {
    chip.addEventListener('click', () => {
      presetChips.forEach(c => c.classList.remove('active'));
      chip.classList.add('active');
      const quality = chip.dataset.quality;
      selectQuality.value = quality;
      updateEstimatedMetrics();

      if (urlInput.value.trim() && !currentVideoInfo) {
        fetchVideoInfo();
      }
    });
  });

  btnFetch.addEventListener('click', fetchVideoInfo);

  urlInput.addEventListener('keypress', (e) => {
    if (e.key === 'Enter') {
      fetchVideoInfo();
    }
  });

  // Start Download
  btnStartDownload.addEventListener('click', startDownload);

  btnOpenOutputFolder.addEventListener('click', () => {
    openFolder('');
  });

  btnClearHistory.addEventListener('click', () => {
    downloadsList.innerHTML = '';
    downloadsList.appendChild(emptyState);
    emptyState.style.display = 'block';
    localStorage.removeItem('yt_downloader_history');
    showToast('Download history cleared', 'success');
  });

  // --- Functions ---

  async function fetchDefaultDownloadPath() {
    try {
      const res = await fetch('/api/config');
      if (res.ok) {
        const data = await res.json();
        if (data.downloadPath) {
          outputFolderPath.textContent = data.downloadPath;
        }
      }
    } catch (err) {
      outputFolderPath.textContent = "Downloads Folder";
    }
  }

  async function fetchVideoInfo() {
    const url = urlInput.value.trim();
    if (!url) {
      showToast('Please enter a YouTube video URL', 'error');
      return;
    }

    // Hide preview, show loader
    previewSection.style.display = 'none';
    infoLoader.style.display = 'flex';
    btnFetch.disabled = true;

    try {
      const response = await fetch('/api/info', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ url })
      });

      const data = await response.json();

      if (!response.ok || data.error) {
        throw new Error(data.error || 'Failed to fetch video details');
      }

      currentVideoInfo = data;
      renderVideoPreview(data);
      showToast('Video analyzed successfully!', 'success');
    } catch (err) {
      showToast(err.message || 'Error loading video information', 'error');
    } finally {
      infoLoader.style.display = 'none';
      btnFetch.disabled = false;
    }
  }

  const estFileSize = document.getElementById('est-file-size');
  const estDlTime = document.getElementById('est-dl-time');

  selectQuality.addEventListener('change', updateEstimatedMetrics);

  function updateEstimatedMetrics() {
    if (!currentVideoInfo || !currentVideoInfo.estimates) {
      estFileSize.textContent = '--';
      estDlTime.textContent = '--';
      return;
    }

    const selectedQuality = selectQuality.value;
    const est = currentVideoInfo.estimates[selectedQuality] || currentVideoInfo.estimates['max'];

    if (est) {
      estFileSize.textContent = est.sizeFormatted || '--';
      estDlTime.textContent = est.timeFormatted || '--';
    } else {
      estFileSize.textContent = '--';
      estDlTime.textContent = '--';
    }
  }

  function renderVideoPreview(info) {
    videoThumbnail.src = info.thumbnail || 'https://via.placeholder.com/640x360?text=No+Thumbnail';
    videoDuration.textContent = formatDuration(info.duration);
    videoTitle.textContent = info.title || 'YouTube Video';
    videoUploader.textContent = info.channel || info.uploader || 'YouTube';

    const maxRes = info.maxResolution || '1080p';
    maxResTag.textContent = `Max Quality: ${maxRes}`;

    updateEstimatedMetrics();

    // Show preview card
    previewSection.style.display = 'block';
    previewSection.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
  }

  async function startDownload() {
    const url = urlInput.value.trim();
    if (!url) return;

    const quality = selectQuality.value;
    const format = selectContainer.value;

    const downloadId = 'dl_' + Date.now();

    // Create item in downloads section
    const itemData = {
      id: downloadId,
      url: url,
      title: currentVideoInfo ? currentVideoInfo.title : 'YouTube Video',
      thumbnail: currentVideoInfo ? currentVideoInfo.thumbnail : '',
      quality: quality,
      format: format,
      status: 'starting',
      progress: 0,
      speed: '0 MB/s',
      eta: '--:--',
      filePath: ''
    };

    createDownloadCard(itemData);
    showToast('Download started in maximum resolution...', 'success');

    try {
      const res = await fetch('/api/download', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          id: downloadId,
          url: url,
          quality: quality,
          format: format
        })
      });

      const data = await res.json();
      if (!res.ok || data.error) {
        updateDownloadCardStatus(downloadId, 'failed', 0, 'Error: ' + data.error);
        showToast('Download failed: ' + data.error, 'error');
        return;
      }

      // Start polling progress
      startPollingProgress(downloadId);

    } catch (err) {
      updateDownloadCardStatus(downloadId, 'failed', 0, 'Network error');
      showToast('Download request failed', 'error');
    }
  }

  function startPollingProgress(id) {
    if (pollIntervals.has(id)) return;

    const interval = setInterval(async () => {
      try {
        const res = await fetch(`/api/progress?id=${id}`);
        if (!res.ok) return;

        const statusData = await res.json();
        updateDownloadCard(id, statusData);

        if (statusData.status === 'completed' || statusData.status === 'failed') {
          clearInterval(interval);
          pollIntervals.delete(id);
          saveHistory();

          if (statusData.status === 'completed') {
            showToast(`Completed: ${statusData.title || 'Video'}`, 'success');
          }
        }
      } catch (e) {
        console.error('Polling error:', e);
      }
    }, 800);

    pollIntervals.set(id, interval);
  }

  function createDownloadCard(data) {
    if (emptyState) emptyState.style.display = 'none';

    const card = document.createElement('div');
    card.className = `download-card status-${data.status}`;
    card.id = `card-${data.id}`;

    card.innerHTML = `
      <div class="download-item-header">
        <img class="item-thumb" src="${data.thumbnail || 'https://via.placeholder.com/90x52'}" alt="Thumb">
        <div class="item-details">
          <div class="item-title">${escapeHtml(data.title)}</div>
          <div class="item-meta-sub">
            <span class="item-badge-res">${data.quality.toUpperCase()} (${data.format.toUpperCase()})</span>
            <span class="card-status-text">Initializing process...</span>
          </div>
        </div>
      </div>

      <div class="progress-container">
        <div class="progress-info">
          <span class="progress-percent">0%</span>
          <span class="progress-speed">0.0 MB/s • ETA: --:--</span>
        </div>
        <div class="progress-bar-bg">
          <div class="progress-bar-fill" style="width: 0%;"></div>
        </div>
      </div>

      <div class="download-actions" style="display: none;">
        <button class="btn btn-secondary btn-sm btn-open-file">Play File</button>
        <button class="btn btn-tertiary btn-sm btn-open-folder">Open Folder</button>
      </div>
    `;

    downloadsList.prepend(card);
    activeDownloads.set(data.id, card);

    // Bind item buttons
    card.querySelector('.btn-open-folder').addEventListener('click', () => {
      const path = card.dataset.filePath || '';
      openFolder(path);
    });

    card.querySelector('.btn-open-file').addEventListener('click', () => {
      const path = card.dataset.filePath || '';
      if (path) openFile(path);
    });
  }

  function updateDownloadCard(id, data) {
    const card = document.getElementById(`card-${id}`);
    if (!card) return;

    if (data.title) {
      const titleEl = card.querySelector('.item-title');
      if (titleEl && titleEl.textContent === 'YouTube Video') {
        titleEl.textContent = data.title;
      }
    }

    if (data.thumbnail) {
      const thumbEl = card.querySelector('.item-thumb');
      if (thumbEl && thumbEl.src.includes('placeholder')) {
        thumbEl.src = data.thumbnail;
      }
    }

    const percentEl = card.querySelector('.progress-percent');
    const speedEl = card.querySelector('.progress-speed');
    const fillEl = card.querySelector('.progress-bar-fill');
    const statusTextEl = card.querySelector('.card-status-text');
    const actionsEl = card.querySelector('.download-actions');

    const percent = Math.min(100, Math.max(0, data.progress || 0));
    fillEl.style.width = `${percent}%`;
    percentEl.textContent = `${percent.toFixed(1)}%`;

    if (data.status === 'downloading') {
      statusTextEl.textContent = 'Downloading Max Quality Streams...';
      speedEl.textContent = `${data.speed || '0.0 MB/s'} • ETA: ${data.eta || '--:--'}`;
    } else if (data.status === 'merging') {
      statusTextEl.textContent = '⚡ Merging Video & Audio with FFmpeg...';
      speedEl.textContent = 'Merging DASH streams into high-res container';
    } else if (data.status === 'completed') {
      card.className = 'download-card status-completed';
      statusTextEl.textContent = '✅ Download Finished (Max Quality Saved)';
      speedEl.textContent = `Completed • ${data.fileSize || 'Saved'}`;
      fillEl.style.width = '100%';
      actionsEl.style.display = 'flex';
      if (data.filePath) card.dataset.filePath = data.filePath;
    } else if (data.status === 'failed') {
      card.className = 'download-card status-failed';
      statusTextEl.textContent = '❌ ' + (data.error || 'Download failed');
      speedEl.textContent = 'Failed';
    }
  }

  function updateDownloadCardStatus(id, status, percent, statusMsg) {
    updateDownloadCard(id, { status: status, progress: percent, error: statusMsg });
  }

  async function openFolder(filePath) {
    try {
      await fetch('/api/open-folder', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ path: filePath })
      });
    } catch (e) {
      console.error(e);
    }
  }

  async function openFile(filePath) {
    try {
      await fetch('/api/open-file', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ path: filePath })
      });
    } catch (e) {
      console.error(e);
    }
  }

  function saveHistory() {
    const history = [];
    document.querySelectorAll('.download-card').forEach(card => {
      const id = card.id.replace('card-', '');
      const title = card.querySelector('.item-title').textContent;
      const thumb = card.querySelector('.item-thumb').src;
      const res = card.querySelector('.item-badge-res').textContent;
      const filePath = card.dataset.filePath || '';
      const isCompleted = card.classList.contains('status-completed');

      if (isCompleted) {
        history.push({ id, title, thumb, res, filePath });
      }
    });

    localStorage.setItem('yt_downloader_history', JSON.stringify(history.slice(0, 15)));
  }

  function loadHistory() {
    const raw = localStorage.getItem('yt_downloader_history');
    if (!raw) return;

    try {
      const items = JSON.parse(raw);
      if (items.length > 0 && emptyState) emptyState.style.display = 'none';

      items.forEach(item => {
        const card = document.createElement('div');
        card.className = 'download-card status-completed';
        card.id = `card-${item.id}`;
        card.dataset.filePath = item.filePath;

        card.innerHTML = `
          <div class="download-item-header">
            <img class="item-thumb" src="${item.thumb}" alt="Thumb">
            <div class="item-details">
              <div class="item-title">${escapeHtml(item.title)}</div>
              <div class="item-meta-sub">
                <span class="item-badge-res">${item.res}</span>
                <span class="card-status-text">Saved to Disk</span>
              </div>
            </div>
          </div>

          <div class="progress-container">
            <div class="progress-bar-bg">
              <div class="progress-bar-fill" style="width: 100%;"></div>
            </div>
          </div>

          <div class="download-actions" style="display: flex;">
            <button class="btn btn-secondary btn-sm btn-open-file">Play File</button>
            <button class="btn btn-tertiary btn-sm btn-open-folder">Open Folder</button>
          </div>
        `;

        downloadsList.appendChild(card);

        card.querySelector('.btn-open-folder').addEventListener('click', () => openFolder(item.filePath));
        card.querySelector('.btn-open-file').addEventListener('click', () => openFile(item.filePath));
      });
    } catch (e) {
      console.error('History load error', e);
    }
  }

  function showToast(message, type = 'success') {
    const container = document.getElementById('toast-container');
    const toast = document.createElement('div');
    toast.className = `toast toast-${type}`;
    toast.innerHTML = `
      <span>${type === 'success' ? '✨' : '⚠️'}</span>
      <span>${escapeHtml(message)}</span>
    `;

    container.appendChild(toast);
    setTimeout(() => {
      toast.style.opacity = '0';
      toast.style.transform = 'translateY(10px)';
      setTimeout(() => toast.remove(), 300);
    }, 4000);
  }

  function formatDuration(seconds) {
    if (!seconds) return '00:00';
    const s = parseInt(seconds, 10);
    const hrs = Math.floor(s / 3600);
    const mins = Math.floor((s % 3600) / 60);
    const secs = s % 60;

    if (hrs > 0) {
      return `${hrs}:${mins.toString().padStart(2, '0')}:${secs.toString().padStart(2, '0')}`;
    }
    return `${mins}:${secs.toString().padStart(2, '0')}`;
  }

  function escapeHtml(text) {
    if (!text) return '';
    return text.replace(/[&<>"']/g, function(m) {
      return {
        '&': '&amp;',
        '<': '&lt;',
        '>': '&gt;',
        '"': '&quot;',
        "'": '&#039;'
      }[m];
    });
  }
});
