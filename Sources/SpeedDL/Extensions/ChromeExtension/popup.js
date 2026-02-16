// SpeedDL Chrome Popup Script

document.addEventListener('DOMContentLoaded', () => {
    const statusDot = document.getElementById('statusDot');
    const statusText = document.getElementById('statusText');
    const autoCapture = document.getElementById('autoCapture');
    const interceptDownloads = document.getElementById('interceptDownloads');
    const downloadsList = document.getElementById('downloadsList');
    const statsSection = document.getElementById('statsSection');
    const totalSpeed = document.getElementById('totalSpeed');
    const activeCount = document.getElementById('activeCount');
    const openAppBtn = document.getElementById('openApp');

    // Check connection to native app
    chrome.runtime.sendMessage({ action: 'getStatus' }, (response) => {
        if (response && response.connected) {
            statusDot.classList.remove('offline');
            statusText.textContent = 'Connected to SpeedDL';

            if (response.activeDownloads && response.activeDownloads.length > 0) {
                statsSection.style.display = 'block';
                totalSpeed.textContent = response.totalSpeed || '0 B/s';
                activeCount.textContent = response.activeDownloads.length;

                downloadsList.innerHTML = '';
                response.activeDownloads.forEach(dl => {
                    const item = document.createElement('div');
                    item.className = 'download-item';
                    item.innerHTML = `
                        <div style="flex: 1; min-width: 0;">
                            <div style="display: flex; justify-content: space-between; align-items: center;">
                                <span class="download-name">${dl.fileName}</span>
                                <span class="download-speed">${dl.speed || ''}</span>
                            </div>
                            <div class="download-progress">
                                <div class="download-progress-bar" style="width: ${dl.progress || 0}%"></div>
                            </div>
                        </div>
                    `;
                    downloadsList.appendChild(item);
                });
            }
        } else {
            statusDot.classList.add('offline');
            statusText.textContent = 'SpeedDL not running';
        }
    });

    // Load settings
    chrome.storage.local.get(['autoCapture', 'interceptDownloads'], (result) => {
        autoCapture.checked = result.autoCapture !== false;
        interceptDownloads.checked = result.interceptDownloads !== false;
    });

    // Toggle auto-capture
    autoCapture.addEventListener('change', () => {
        chrome.storage.local.set({ autoCapture: autoCapture.checked });
        chrome.runtime.sendMessage({
            action: 'toggleAutoCapture',
            enabled: autoCapture.checked
        });
    });

    // Toggle download interception
    interceptDownloads.addEventListener('change', () => {
        chrome.storage.local.set({ interceptDownloads: interceptDownloads.checked });
    });

    // Open native app
    openAppBtn.addEventListener('click', () => {
        chrome.runtime.sendNativeMessage('com.speeddl.native', { type: 'activate' }, () => {});
        window.close();
    });
});
