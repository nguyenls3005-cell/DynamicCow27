//
//  NeoRespring.swift
//  DynamicCow
//
//  Neospring-style respring (WebKit perspective + share spam).
//  Based on neospring by @skadz108 / jailbreak.party
//  Web approach by @neonmodder123.
//
//  Original backboard XPC respring removed — this is the only respring path.
//

import Foundation
import SwiftUI
import UIKit
import WebKit

private let neoRespringHTML = """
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

/// Full-screen WKWebView that runs the Neospring crash HTML.
struct NeoRespringView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.preferences.javaScriptEnabled = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        webView.loadHTMLString(neoRespringHTML, baseURL: nil)
    }
}

enum NeoRespring {
    /// Present a full-screen black overlay hosting the Neospring WebKit payload.
    /// Matches the official neospring app behaviour (overlay + brightness -1).
    static func perform() {
        DispatchQueue.main.async {
            print("[NeoRespring] presenting full-screen WebKit payload…")

            guard let scene = UIApplication.shared.connectedScenes
                    .compactMap({ $0 as? UIWindowScene })
                    .first(where: { $0.activationState == .foregroundActive })
                    ?? UIApplication.shared.connectedScenes
                    .compactMap({ $0 as? UIWindowScene }).first
            else {
                print("[NeoRespring] no window scene — cannot present")
                return
            }

            let window = UIWindow(windowScene: scene)
            window.windowLevel = .alert + 1
            window.backgroundColor = .black

            let host = UIHostingController(rootView:
                ZStack {
                    Color.black.ignoresSafeArea()
                    NeoRespringView()
                        .brightness(-1.0)
                        .ignoresSafeArea()
                    ProgressView()
                        .tint(.white)
                }
            )
            host.view.backgroundColor = .black
            window.rootViewController = host
            window.makeKeyAndVisible()

            // Retain the window for the lifetime of the crash attempt
            objc_setAssociatedObject(
                UIApplication.shared,
                "NeoRespringWindow",
                window,
                .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            )
        }
    }
}
