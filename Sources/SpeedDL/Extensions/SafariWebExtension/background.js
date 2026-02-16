// SpeedDL Background Script
// Receives download URLs from content script and forwards to native macOS app

browser.runtime.onMessage.addListener((message, sender, sendResponse) => {
    if (message.action === 'download') {
        // Send to native macOS app via native messaging
        browser.runtime.sendNativeMessage('com.speeddl.app', {
            type: 'newDownload',
            url: message.url,
            fileName: message.fileName,
            pageUrl: message.pageUrl,
            pageTitle: message.pageTitle
        }).then(response => {
            console.log('SpeedDL: Download sent to native app', response);
        }).catch(error => {
            console.error('SpeedDL: Failed to send to native app', error);
            // Fallback: store in pending downloads
            storePendingDownload(message);
        });
    }

    if (message.action === 'getStatus') {
        browser.runtime.sendNativeMessage('com.speeddl.app', {
            type: 'getStatus'
        }).then(response => {
            sendResponse(response);
        }).catch(error => {
            sendResponse({ error: 'Not connected' });
        });
        return true; // async response
    }

    if (message.action === 'toggleAutoCapture') {
        browser.storage.local.set({ autoCapture: message.enabled });
    }
});

// Context menu: "Download with SpeedDL"
browser.contextMenus.create({
    id: 'download-with-speeddl',
    title: 'Download with SpeedDL',
    contexts: ['link']
});

browser.contextMenus.onClicked.addListener((info, tab) => {
    if (info.menuItemId === 'download-with-speeddl' && info.linkUrl) {
        const fileName = getFileNameFromUrl(info.linkUrl);

        browser.runtime.sendNativeMessage('com.speeddl.app', {
            type: 'newDownload',
            url: info.linkUrl,
            fileName: fileName,
            pageUrl: tab.url || '',
            pageTitle: tab.title || ''
        }).then(response => {
            console.log('SpeedDL: Context menu download sent', response);
        }).catch(error => {
            console.error('SpeedDL: Context menu send failed', error);
            storePendingDownload({
                url: info.linkUrl,
                fileName: fileName,
                pageUrl: tab.url || '',
                pageTitle: tab.title || ''
            });
        });
    }
});

function getFileNameFromUrl(url) {
    try {
        const pathname = new URL(url).pathname;
        const parts = pathname.split('/');
        return decodeURIComponent(parts[parts.length - 1]) || 'download';
    } catch {
        return 'download';
    }
}

async function storePendingDownload(download) {
    const result = await browser.storage.local.get('pendingDownloads');
    const pending = result.pendingDownloads || [];
    pending.push({
        ...download,
        timestamp: Date.now()
    });
    await browser.storage.local.set({ pendingDownloads: pending });
}

// Initialize auto-capture setting
browser.storage.local.get('autoCapture').then(result => {
    if (result.autoCapture === undefined) {
        browser.storage.local.set({ autoCapture: true });
    }
});
