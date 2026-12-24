//
//  NeoRespring.swift
//  Splork / DynamicCow
//
//  Neospring-style respring (WebKit / perspective + share spam).
//  Based on neospring by @skadz108 / jailbreak.party (web approach by @neonmodder123).
//

import Foundation
import UIKit
import WebKit

enum NeoRespring {
    private static let html = """
    <!DOCTYPE html>
    <html>
        <body>
            <!-- big credit to @neonmodder123 -->
            <iframe id="frame" srcdoc="" sandbox="allow-forms allow-modals allow-orientation-lock allow-pointer-lock allow-popups allow-presentation allow-scripts"></iframe>
            <script>
                const frame = document.getElementById('frame');
                const funfun = `
                    <html>
                    <body>
                        <script>
                            const container = document.createElement('div');
                            container.style.cssText = 'perspective: 1px; perspective-origin: 9999999% 9999999%;';
                            document.body.appendChild(container);

                            for (let i = 0; i < 500; i++) {
                                let d = document.createElement('div');
                                d.style.cssText = 'position: absolute; width: 100vw; height: 100vh; backdrop-filter: blur(100px); -webkit-backdrop-filter: blur(100px); transform: translate3d(100000px, 100000px, ' + i + 'px) rotateY(90deg);';
                                container.appendChild(d);
                            }

                            setInterval(() => {
                                navigator.share({ title: 'R', text: 'R'.repeat(100000) }).catch(() => {});
                                let x = new Uint8Array(1024 * 1024 * 10);
                                crypto.getRandomValues(x);
                            }, 0);
                        <\\/script>
                    </body>
                    </html>
                `;
                frame.srcdoc = funfun;
            </script>
        </body>
    </html>
    """

    /// Perform a respring using the Neospring WebKit technique.
    /// Falls back to the classic backboard XPC crash if WebKit path fails.
    static func perform() {
        DispatchQueue.main.async {
            print("[NeoRespring] starting…")
            let webView = WKWebView(frame: .zero)
            // Keep a strong reference while the crash is in flight
            objc_setAssociatedObject(UIApplication.shared,
                                     "NeoRespringWebView",
                                     webView,
                                     .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            webView.loadHTMLString(html, baseURL: nil)

            // Safety: if the WebKit path doesn't take the process down quickly,
            // fall back to the classic backboard crash after a short delay.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                print("[NeoRespring] fallback → respringBackboard()")
                respringBackboard()
            }
        }
    }
}
