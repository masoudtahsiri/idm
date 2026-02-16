// SpeedDL Content Script
// Detects download links and intercepts clicks to send to SpeedDL native app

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

    function getFileExtension(url) {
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
        const ext = getFileExtension(url);
        return DOWNLOAD_EXTENSIONS.has(ext);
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
        const link = event.target.closest('a[href]');
        if (!link) return;

        const href = link.href;
        if (!href || href.startsWith('javascript:') || href.startsWith('#')) return;

        // Check if user preference is to auto-capture
        browser.storage.local.get('autoCapture').then(result => {
            if (result.autoCapture === false) return;

            if (isDownloadLink(href)) {
                event.preventDefault();
                event.stopPropagation();

                // Send to native app via background script
                browser.runtime.sendMessage({
                    action: 'download',
                    url: href,
                    fileName: getFileName(href),
                    pageUrl: window.location.href,
                    pageTitle: document.title
                });

                // Show brief notification on page
                showCaptureNotification(getFileName(href));
            }
        });
    }, true);

    // Also intercept download attributes
    document.addEventListener('click', function(event) {
        const link = event.target.closest('a[download]');
        if (!link) return;

        const href = link.href;
        if (!href) return;

        browser.storage.local.get('autoCapture').then(result => {
            if (result.autoCapture === false) return;

            event.preventDefault();
            event.stopPropagation();

            browser.runtime.sendMessage({
                action: 'download',
                url: href,
                fileName: link.download || getFileName(href),
                pageUrl: window.location.href,
                pageTitle: document.title
            });

            showCaptureNotification(link.download || getFileName(href));
        });
    }, true);

    function showCaptureNotification(fileName) {
        const notification = document.createElement('div');
        notification.style.cssText = `
            position: fixed;
            bottom: 20px;
            right: 20px;
            background: rgba(0, 0, 0, 0.85);
            color: white;
            padding: 12px 20px;
            border-radius: 8px;
            font-family: -apple-system, BlinkMacSystemFont, sans-serif;
            font-size: 13px;
            z-index: 999999;
            backdrop-filter: blur(10px);
            box-shadow: 0 4px 12px rgba(0,0,0,0.3);
            display: flex;
            align-items: center;
            gap: 8px;
            transition: opacity 0.3s ease;
        `;
        notification.innerHTML = `
            <svg width="16" height="16" viewBox="0 0 16 16" fill="none">
                <circle cx="8" cy="8" r="7" stroke="#4CAF50" stroke-width="2"/>
                <path d="M5 8l2 2 4-4" stroke="#4CAF50" stroke-width="2" stroke-linecap="round"/>
            </svg>
            <span>Sent to SpeedDL: <strong>${fileName}</strong></span>
        `;

        document.body.appendChild(notification);

        setTimeout(() => {
            notification.style.opacity = '0';
            setTimeout(() => notification.remove(), 300);
        }, 2500);
    }
})();
