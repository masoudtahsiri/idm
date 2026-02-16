// SpeedDL Chrome Extension - Background Service Worker
// Communicates with the native SpeedDL app via Native Messaging

const NATIVE_HOST = 'com.speeddl.native';
let nativePort = null;
let isConnected = false;

// Connect to native messaging host
function connectNative() {
    try {
        nativePort = chrome.runtime.connectNative(NATIVE_HOST);
        isConnected = true;

        nativePort.onMessage.addListener((message) => {
            console.log('SpeedDL native message:', message);
        });

        nativePort.onDisconnect.addListener(() => {
            console.log('SpeedDL native disconnected:', chrome.runtime.lastError?.message);
            isConnected = false;
            nativePort = null;
        });
    } catch (e) {
        console.error('SpeedDL: Failed to connect to native host', e);
        isConnected = false;
    }
}

function sendToNative(message) {
    if (!nativePort || !isConnected) {
        connectNative();
    }

    if (nativePort) {
        try {
            nativePort.postMessage(message);
            return true;
        } catch (e) {
            console.error('SpeedDL: Send failed', e);
            isConnected = false;
            nativePort = null;
        }
    }

    // Fallback: try one-shot sendNativeMessage
    return new Promise((resolve) => {
        chrome.runtime.sendNativeMessage(NATIVE_HOST, message, (response) => {
            if (chrome.runtime.lastError) {
                console.error('SpeedDL native error:', chrome.runtime.lastError.message);
                resolve(false);
            } else {
                resolve(true);
            }
        });
    });
}

// Context menu: "Download with SpeedDL"
chrome.runtime.onInstalled.addListener(() => {
    chrome.contextMenus.create({
        id: 'download-with-speeddl',
        title: 'Download with SpeedDL',
        contexts: ['link']
    });

    chrome.contextMenus.create({
        id: 'download-image-speeddl',
        title: 'Download image with SpeedDL',
        contexts: ['image']
    });

    chrome.contextMenus.create({
        id: 'download-video-speeddl',
        title: 'Download video with SpeedDL',
        contexts: ['video', 'audio']
    });

    // Initialize settings
    chrome.storage.local.get('autoCapture', (result) => {
        if (result.autoCapture === undefined) {
            chrome.storage.local.set({ autoCapture: true });
        }
    });

    chrome.storage.local.get('capturedExtensions', (result) => {
        if (!result.capturedExtensions) {
            chrome.storage.local.set({
                capturedExtensions: 'zip,rar,7z,tar,gz,bz2,xz,dmg,pkg,iso,mp4,mkv,avi,mov,webm,mp3,flac,aac,wav,pdf,exe,msi,deb,appimage'
            });
        }
    });
});

// Handle context menu clicks
chrome.contextMenus.onClicked.addListener((info, tab) => {
    const url = info.linkUrl || info.srcUrl;
    if (!url) return;

    const fileName = getFileNameFromUrl(url);

    sendToNative({
        type: 'newDownload',
        url: url,
        fileName: fileName,
        pageUrl: tab?.url || '',
        pageTitle: tab?.title || '',
        referrer: tab?.url || ''
    });

    // Show badge briefly
    chrome.action.setBadgeText({ text: '✓' });
    chrome.action.setBadgeBackgroundColor({ color: '#4CAF50' });
    setTimeout(() => chrome.action.setBadgeText({ text: '' }), 2000);
});

// Listen for messages from content script
chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
    if (message.action === 'download') {
        sendToNative({
            type: 'newDownload',
            url: message.url,
            fileName: message.fileName,
            pageUrl: message.pageUrl,
            pageTitle: message.pageTitle,
            referrer: message.pageUrl,
            fileSize: message.fileSize || 0
        });

        chrome.action.setBadgeText({ text: '✓' });
        chrome.action.setBadgeBackgroundColor({ color: '#4CAF50' });
        setTimeout(() => chrome.action.setBadgeText({ text: '' }), 2000);

        sendResponse({ status: 'sent' });
    }

    if (message.action === 'getStatus') {
        chrome.runtime.sendNativeMessage(NATIVE_HOST, { type: 'getStatus' }, (response) => {
            if (chrome.runtime.lastError) {
                sendResponse({ connected: false, error: chrome.runtime.lastError.message });
            } else {
                sendResponse({ connected: true, ...response });
            }
        });
        return true; // async response
    }

    if (message.action === 'toggleAutoCapture') {
        chrome.storage.local.set({ autoCapture: message.enabled });
        sendResponse({ status: 'ok' });
    }
});

// Intercept downloads from Chrome's download system
chrome.downloads.onCreated.addListener(async (downloadItem) => {
    const result = await chrome.storage.local.get(['autoCapture', 'capturedExtensions']);
    if (result.autoCapture === false) return;

    const url = downloadItem.finalUrl || downloadItem.url;
    if (!url || url.startsWith('blob:') || url.startsWith('data:')) return;

    const ext = getExtension(url);
    const extensions = (result.capturedExtensions || '').split(',').map(e => e.trim().toLowerCase());

    if (extensions.includes(ext)) {
        // Cancel Chrome's download and send to SpeedDL
        chrome.downloads.cancel(downloadItem.id);
        chrome.downloads.erase({ id: downloadItem.id });

        sendToNative({
            type: 'newDownload',
            url: url,
            fileName: downloadItem.filename ? downloadItem.filename.split('/').pop() : getFileNameFromUrl(url),
            pageUrl: downloadItem.referrer || '',
            pageTitle: '',
            referrer: downloadItem.referrer || '',
            fileSize: downloadItem.totalBytes || 0
        });

        chrome.action.setBadgeText({ text: '✓' });
        chrome.action.setBadgeBackgroundColor({ color: '#4CAF50' });
        setTimeout(() => chrome.action.setBadgeText({ text: '' }), 2000);
    }
});

function getFileNameFromUrl(url) {
    try {
        const pathname = new URL(url).pathname;
        const parts = pathname.split('/');
        const last = parts[parts.length - 1];
        return decodeURIComponent(last) || 'download';
    } catch {
        return 'download';
    }
}

function getExtension(url) {
    try {
        const pathname = new URL(url).pathname;
        const lastDot = pathname.lastIndexOf('.');
        if (lastDot === -1) return '';
        return pathname.substring(lastDot + 1).toLowerCase().split('?')[0];
    } catch {
        return '';
    }
}
