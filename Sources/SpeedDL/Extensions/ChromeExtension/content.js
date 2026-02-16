// SpeedDL Chrome Extension - Content Script
// Detects and intercepts download links on web pages

(function() {
    'use strict';

    const DOWNLOAD_EXTENSIONS = new Set([
        'zip', 'rar', '7z', 'tar', 'gz', 'bz2', 'xz',
        'dmg', 'pkg', 'iso', 'img',
        'mp4', 'mkv', 'avi', 'mov', 'wmv', 'flv', 'webm',
        'mp3', 'flac', 'aac', 'wav', 'ogg', 'm4a',
        'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx',
        'exe', 'msi', 'deb', 'rpm', 'appimage',
        'bin', 'dat', 'torrent'
    ]);

    let autoCapture = true;
    let customExtensions = [];

    // Load settings
    chrome.storage.local.get(['autoCapture', 'capturedExtensions'], (result) => {
        autoCapture = result.autoCapture !== false;
        if (result.capturedExtensions) {
            customExtensions = result.capturedExtensions.split(',').map(e => e.trim().toLowerCase());
        }
    });

    // Listen for settings changes
    chrome.storage.onChanged.addListener((changes) => {
        if (changes.autoCapture) {
            autoCapture = changes.autoCapture.newValue !== false;
        }
        if (changes.capturedExtensions) {
            customExtensions = (changes.capturedExtensions.newValue || '').split(',').map(e => e.trim().toLowerCase());
        }
    });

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

    function isDownloadLink(url) {
        const ext = getExtension(url);
        return DOWNLOAD_EXTENSIONS.has(ext) || customExtensions.includes(ext);
    }

    function getFileName(url) {
        try {
            const pathname = new URL(url).pathname;
            const parts = pathname.split('/');
            const last = parts[parts.length - 1];
            return decodeURIComponent(last) || 'download';
        } catch {
            return 'download';
        }
    }

    // Intercept clicks on download links
    document.addEventListener('click', function(event) {
        if (!autoCapture) return;

        const link = event.target.closest('a[href]');
        if (!link) return;

        const href = link.href;
        if (!href || href.startsWith('javascript:') || href.startsWith('#') || href.startsWith('mailto:')) return;

        // Check if it's a download link (by extension or download attribute)
        const hasDownloadAttr = link.hasAttribute('download');
        const isDownload = isDownloadLink(href) || hasDownloadAttr;

        if (isDownload) {
            event.preventDefault();
            event.stopPropagation();

            const fileName = hasDownloadAttr
                ? (link.getAttribute('download') || getFileName(href))
                : getFileName(href);

            chrome.runtime.sendMessage({
                action: 'download',
                url: href,
                fileName: fileName,
                pageUrl: window.location.href,
                pageTitle: document.title
            });

            showNotification(fileName);
        }
    }, true);

    function showNotification(fileName) {
        const notification = document.createElement('div');
        notification.id = 'speeddl-notification';
        notification.style.cssText = `
            position: fixed;
            bottom: 20px;
            right: 20px;
            background: linear-gradient(135deg, #1a1a2e 0%, #16213e 100%);
            color: #e0e0e0;
            padding: 14px 20px;
            border-radius: 10px;
            font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif;
            font-size: 13px;
            z-index: 2147483647;
            box-shadow: 0 8px 32px rgba(0,0,0,0.4);
            display: flex;
            align-items: center;
            gap: 10px;
            transition: all 0.3s cubic-bezier(0.4, 0, 0.2, 1);
            transform: translateY(100px);
            opacity: 0;
            border: 1px solid rgba(123, 127, 218, 0.2);
        `;
        notification.innerHTML = `
            <svg width="20" height="20" viewBox="0 0 24 24" fill="none" style="flex-shrink: 0">
                <circle cx="12" cy="12" r="10" stroke="#7b7fda" stroke-width="2"/>
                <path d="M12 7v6m0 0l3-3m-3 3l-3-3" stroke="#7b7fda" stroke-width="2" stroke-linecap="round"/>
                <line x1="8" y1="17" x2="16" y2="17" stroke="#7b7fda" stroke-width="2" stroke-linecap="round"/>
            </svg>
            <div>
                <div style="font-weight: 600; color: #fff; margin-bottom: 2px;">Sent to SpeedDL</div>
                <div style="font-size: 11px; color: #aaa; max-width: 200px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap;">${fileName}</div>
            </div>
        `;

        // Remove existing notification
        const existing = document.getElementById('speeddl-notification');
        if (existing) existing.remove();

        document.body.appendChild(notification);

        // Animate in
        requestAnimationFrame(() => {
            notification.style.transform = 'translateY(0)';
            notification.style.opacity = '1';
        });

        // Animate out and remove
        setTimeout(() => {
            notification.style.transform = 'translateY(100px)';
            notification.style.opacity = '0';
            setTimeout(() => notification.remove(), 300);
        }, 3000);
    }
})();
