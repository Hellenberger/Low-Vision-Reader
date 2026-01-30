//
//  SyncController.swift
//  Low Vision Reader
//
//  Enhanced two-pane sync engine for WKWebView:
//  - Scroll synchronization
//  - Link/navigation mirroring
//  - Form input mirroring
//  - Video playback synchronization (YouTube, HTML5)
//  - Click event propagation
//
//  iOS 15+
//

import Foundation
import WebKit

public final class SyncController: NSObject, WKScriptMessageHandler {
    
    // MARK: - Properties
    public var isEnabled: Bool = true

    /// When false, scroll messages from JS are ignored.
    /// Set to false when using UIScrollViewDelegate for scroll sync instead.
    public var scrollSyncEnabled: Bool = true

    private weak var leftWebView: WKWebView?
    private weak var rightWebView: WKWebView?

    // Video sync state
    private var videoSyncEnabled: Bool = false
    private var isUpdatingVideo: Bool = false

    // Message handler names
    private enum Msg {
        static let scroll = "sync_scroll"
        static let link   = "sync_link"
        static let input  = "sync_input"
        static let video  = "sync_video"
        static let ready  = "sync_ready"
    }
    
    // MARK: - Public API
    
    /// Attach sync controller to two web views
    public func attach(left: WKWebView, right: WKWebView) {
        self.leftWebView = left
        self.rightWebView = right
        
        prepareWebView(left)
        prepareWebView(right)
        
        // Inject scripts into already-loaded pages
        evaluateSyncScript(in: left)
        evaluateSyncScript(in: right)
    }
    
    /// Enable video playback synchronization
    public func enableVideoSync() {
        videoSyncEnabled = true
    }
    
    /// Disable video playback synchronization
    public func disableVideoSync() {
        videoSyncEnabled = false
    }
    
    /// Manually sync video playback between panes
    public func syncVideoPlayback() {
        guard let left = leftWebView else { return }
        
        // Get video state from left pane
        let getStateScript = """
        (function() {
            const video = document.querySelector('video');
            if (video) {
                return {
                    currentTime: video.currentTime,
                    paused: video.paused,
                    duration: video.duration
                };
            }
            return null;
        })();
        """
        
        left.evaluateJavaScript(getStateScript) { [weak self] result, error in
            guard let self = self,
                  let dict = result as? [String: Any],
                  let currentTime = dict["currentTime"] as? Double,
                  let paused = dict["paused"] as? Bool,
                  let right = self.rightWebView else { return }
            
            // Apply to right pane
            let syncScript = """
            (function() {
                const video = document.querySelector('video');
                if (video) {
                    video.currentTime = \(currentTime);
                    if (\(paused)) {
                        video.pause();
                    } else {
                        video.play();
                    }
                }
            })();
            """
            right.evaluateJavaScript(syncScript, completionHandler: nil)
        }
    }
    
    // MARK: - Private Setup
    
    private func prepareWebView(_ webView: WKWebView) {
        let controller = webView.configuration.userContentController
        
        // Remove existing handlers to avoid duplicates
        [Msg.scroll, Msg.link, Msg.input, Msg.video, Msg.ready].forEach {
            controller.removeScriptMessageHandler(forName: $0)
        }

        // Add handlers
        controller.add(self, name: Msg.scroll)
        controller.add(self, name: Msg.link)
        controller.add(self, name: Msg.input)
        controller.add(self, name: Msg.video)
        controller.add(self, name: Msg.ready)
        
        // Add user script
        let script = WKUserScript(
            source: Self.syncJavaScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        controller.removeAllUserScripts()
        controller.addUserScript(script)
    }
    
    public func evaluateSyncScript(in webView: WKWebView?) {
        guard let webView = webView else { return }
        webView.evaluateJavaScript(Self.syncJavaScript, completionHandler: nil)
    }
    
    // MARK: - WKScriptMessageHandler
    
    public func userContentController(_ userContentController: WKUserContentController,
                                      didReceive message: WKScriptMessage) {
        
        guard isEnabled, let sender = message.webView else { return }
        
        // Determine peer web view
        let peer: WKWebView?
        if sender === leftWebView {
            peer = rightWebView
        } else if sender === rightWebView {
            peer = leftWebView
        } else {
            peer = nil
        }
        
        guard let peerView = peer else { return }
        
        // Handle message
        switch message.name {
        case Msg.ready:
            handleReady(sender: sender)
            
        case Msg.scroll:
            handleScroll(message: message, peer: peerView)
            
        case Msg.link:
            handleLink(message: message, peer: peerView)
            
        case Msg.input:
            handleInput(message: message, peer: peerView)
            
        case Msg.video:
            handleVideo(message: message, peer: peerView)

        default:
            break
        }
    }
    
    // MARK: - Message Handlers
    
    private func handleReady(sender: WKWebView) {
        evaluateSyncScript(in: sender)
    }
    
    private func handleScroll(message: WKScriptMessage, peer: WKWebView) {
        guard scrollSyncEnabled,
              let dict = message.body as? [String: Any],
              let x = dict["x"] as? Double,
              let y = dict["y"] as? Double else { return }

        let scrollScript = """
        (function(){
            if (typeof window.__lowVisionSyncScrollTo === 'function') {
                window.__lowVisionSyncScrollTo(\(x), \(y));
            } else {
                window.scrollTo(\(x), \(y));
            }
        })();
        """

        peer.evaluateJavaScript(scrollScript, completionHandler: nil)
    }
    
    private func handleLink(message: WKScriptMessage, peer: WKWebView) {
        guard let dict = message.body as? [String: Any],
              let href = dict["href"] as? String,
              let url = URL(string: href) else { return }
        
        peer.load(URLRequest(url: url))
    }
    
    private func handleInput(message: WKScriptMessage, peer: WKWebView) {
        guard let dict = message.body as? [String: Any],
              let value = dict["value"] as? String else { return }
        
        let id = (dict["id"] as? String) ?? ""
        let name = (dict["name"] as? String) ?? ""
        
        let escapedValue = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "`", with: "\\`")
            .replacingOccurrences(of: "\n", with: "\\n")
        
        let inputScript = """
        (function(){
            function setVal(el, v){
                if(!el) return;
                const old = el.value;
                if(old === v) return;
                el.value = v;
                el.dispatchEvent(new Event('input', {bubbles:true}));
                el.dispatchEvent(new Event('change', {bubbles:true}));
            }
            
            let el = null;
            if ('\(id)'.length) {
                el = document.getElementById('\(id)');
            }
            if (!el && '\(name)'.length) {
                const candidates = document.querySelectorAll('[name="\(name)"]');
                if (candidates.length) el = candidates[0];
            }
            if (!el) {
                el = document.querySelector('input[type="text"], input[type="search"], input:not([type]), textarea');
            }
            setVal(el, `\(escapedValue)`);
        })();
        """
        
        peer.evaluateJavaScript(inputScript, completionHandler: nil)
    }
    
    private func handleVideo(message: WKScriptMessage, peer: WKWebView) {
        guard videoSyncEnabled,
              !isUpdatingVideo,
              let dict = message.body as? [String: Any],
              let action = dict["action"] as? String else { return }
        
        isUpdatingVideo = true
        
        let time = (dict["time"] as? Double) ?? 0.0
        
        let videoScript: String
        switch action {
        case "play":
            videoScript = """
            (function() {
                const videos = document.querySelectorAll('video');
                videos.forEach(v => {
                    v.currentTime = \(time);
                    v.play();
                });
                
                // YouTube iframe API support
                if (window.YT && window.YT.Player) {
                    const iframes = document.querySelectorAll('iframe[src*="youtube.com"]');
                    iframes.forEach(iframe => {
                        try {
                            const player = new YT.Player(iframe);
                            player.seekTo(\(time), true);
                            player.playVideo();
                        } catch(e) {}
                    });
                }
            })();
            """
            
        case "pause":
            videoScript = """
            (function() {
                const videos = document.querySelectorAll('video');
                videos.forEach(v => {
                    v.pause();
                });
                
                // YouTube iframe API support
                if (window.YT && window.YT.Player) {
                    const iframes = document.querySelectorAll('iframe[src*="youtube.com"]');
                    iframes.forEach(iframe => {
                        try {
                            const player = new YT.Player(iframe);
                            player.pauseVideo();
                        } catch(e) {}
                    });
                }
            })();
            """
            
        case "seeked":
            videoScript = """
            (function() {
                const videos = document.querySelectorAll('video');
                videos.forEach(v => {
                    if (Math.abs(v.currentTime - \(time)) > 0.5) {
                        v.currentTime = \(time);
                    }
                });
                
                // YouTube iframe API support
                if (window.YT && window.YT.Player) {
                    const iframes = document.querySelectorAll('iframe[src*="youtube.com"]');
                    iframes.forEach(iframe => {
                        try {
                            const player = new YT.Player(iframe);
                            player.seekTo(\(time), true);
                        } catch(e) {}
                    });
                }
            })();
            """
            
        default:
            isUpdatingVideo = false
            return
        }
        
        peer.evaluateJavaScript(videoScript) { [weak self] _, _ in
            self?.isUpdatingVideo = false
        }
    }
    
    // MARK: - JavaScript Code
    
    private static let syncJavaScript: String = """
    (function(){
        if (window.__LowVisionSyncInstalled__) { return; }
        window.__LowVisionSyncInstalled__ = true;
        
        function post(name, body){
            try {
                window.webkit.messageHandlers[name].postMessage(body);
            } catch(e) {
                console.error('Failed to post message:', name, e);
            }
        }
        
        // Ready signal
        post('sync_ready', { ok: true });

        // ----- SCROLL SYNC -----
        var _isSyncScrolling = false;

        // Called from Swift to scroll without triggering a feedback loop
        window.__lowVisionSyncScrollTo = function(x, y) {
            _isSyncScrolling = true;
            window.scrollTo(x, y);
            requestAnimationFrame(function(){
                _isSyncScrolling = false;
            });
        };

        let scrollTimer = null;
        window.addEventListener('scroll', function(){
            if (_isSyncScrolling) { return; }
            if (scrollTimer) { cancelAnimationFrame(scrollTimer); }
            scrollTimer = requestAnimationFrame(function(){
                if (_isSyncScrolling) { return; }
                const x = window.scrollX || window.pageXOffset || 0;
                const y = window.scrollY || window.pageYOffset || 0;
                const maxX = Math.max(0, document.documentElement.scrollWidth - window.innerWidth);
                const maxY = Math.max(0, document.documentElement.scrollHeight - window.innerHeight);
                post('sync_scroll', { x:x, y:y, maxX:maxX, maxY:maxY });
            });
        }, { passive: true });
        
        // ----- LINK CLICK MIRRORING -----
        // Track touch movement to distinguish taps from scroll gestures.
        // Without this guard, short scroll gestures on large <a>-wrapped
        // elements (e.g. Google result cards) can register as taps and
        // trigger unintended navigation to YouTube etc.
        var _touchMoved = false;
        document.addEventListener('touchstart', function(){ _touchMoved = false; },
            { passive: true, capture: true });
        document.addEventListener('touchmove', function(){ _touchMoved = true; },
            { passive: true, capture: true });

        document.addEventListener('click', function(ev){
            if (_touchMoved) return;
            if (ev.defaultPrevented) return;
            if (ev.button !== 0) return;
            if (ev.metaKey || ev.ctrlKey || ev.shiftKey || ev.altKey) return;

            let target = ev.target;
            while (target && target.tagName !== 'A') {
                target = target.parentElement;
            }
            if (!target) return;

            const href = target.getAttribute('href') || '';
            if (!href || href.startsWith('#') || href.startsWith('javascript:')) return;

            try {
                const url = new URL(href, window.location.href).toString();
                post('sync_link', { href: url });
            } catch(e) {}
        }, true);
        
        // ----- INPUT MIRRORING -----
        function handleInput(ev){
            const el = ev.target;
            if (!el) return;
            
            const tag = (el.tagName || '').toLowerCase();
            const type = (el.getAttribute('type') || '').toLowerCase();
            
            const isTextish = tag === 'textarea' || 
                (tag === 'input' && (!type || 
                    ['text','search','email','url','tel','password','number'].includes(type)
                ));
            
            if (!isTextish) return;
            
            post('sync_input', {
                id: el.id || '',
                name: el.name || '',
                type: type || tag,
                value: el.value || ''
            });
        }
        document.addEventListener('input', handleInput, true);
        document.addEventListener('change', handleInput, true);
        
        // ----- VIDEO SYNC -----
        function setupVideoSync() {
            const videos = document.querySelectorAll('video');
            videos.forEach(video => {
                if (video.__syncListenersInstalled) return;
                video.__syncListenersInstalled = true;
                
                video.addEventListener('play', function() {
                    post('sync_video', {
                        action: 'play',
                        time: this.currentTime
                    });
                });
                
                video.addEventListener('pause', function() {
                    post('sync_video', {
                        action: 'pause',
                        time: this.currentTime
                    });
                });
                
                video.addEventListener('seeked', function() {
                    post('sync_video', {
                        action: 'seeked',
                        time: this.currentTime
                    });
                });
            });
        }
        
        // Initial setup
        setupVideoSync();
        
        // Re-setup on DOM changes (for YouTube/dynamic content)
        const observer = new MutationObserver(function() {
            setupVideoSync();
        });
        observer.observe(document.body, {
            childList: true,
            subtree: true
        });
        
        console.log('Low Vision Sync installed');
    })();
    """
}
