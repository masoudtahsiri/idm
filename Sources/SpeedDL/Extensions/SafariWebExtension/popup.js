// SpeedDL Popup Script

document.addEventListener('DOMContentLoaded', () => {
    const statusDot = document.getElementById('statusDot');
    const statusText = document.getElementById('statusText');
    const autoCapture = document.getElementById('autoCapture');
    const downloadsList = document.getElementById('downloadsList');
    const openAppBtn = document.getElementById('openApp');

    // Check connection status
    browser.runtime.sendMessage({ action: 'getStatus' }).then(response => {
        if (response && !response.error) {
            statusDot.classList.remove('offline');
            statusText.textContent = 'Connected to SpeedDL';

            if (response.activeDownloads && response.activeDownloads.length > 0) {
                downloadsList.innerHTML = '';
                response.activeDownloads.forEach(dl => {
                    const row = document.createElement('div');
                    row.className = 'stat-row';
                    row.innerHTML = `
                        <span>${dl.fileName}</span>
                        <span class="value">${dl.progress}%</span>
                    `;
                    downloadsList.appendChild(row);
                });
            }
        } else {
            statusDot.classList.add('offline');
            statusText.textContent = 'SpeedDL not running';
        }
    }).catch(() => {
        statusDot.classList.add('offline');
        statusText.textContent = 'SpeedDL not running';
    });

    // Load auto-capture setting
    browser.storage.local.get('autoCapture').then(result => {
        autoCapture.checked = result.autoCapture !== false;
    });

    // Toggle auto-capture
    autoCapture.addEventListener('change', () => {
        browser.runtime.sendMessage({
            action: 'toggleAutoCapture',
            enabled: autoCapture.checked
        });
    });

    // Open app button
    openAppBtn.addEventListener('click', () => {
        browser.runtime.sendNativeMessage('com.speeddl.app', {
            type: 'activate'
        }).catch(() => {
            // If native messaging fails, the app might not be running
        });
        window.close();
    });
});
