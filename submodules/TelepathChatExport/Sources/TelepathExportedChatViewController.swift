import Foundation
import UIKit
import AsyncDisplayKit
import Display
import WebKit
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import UrlHandling

// telepath: an exported chat (index.html + media/) in a web view, with a share button in the navigation bar that hands
// the zipped archive to the system's share sheet.
public final class TelepathExportedChatViewController: ViewController {
    private let context: AccountContext
    private let entry: TelepathExportedChat
    private var presentationData: PresentationData

    private var controllerNode: TelepathExportedChatViewControllerNode {
        return self.displayNode as! TelepathExportedChatViewControllerNode
    }

    public init(context: AccountContext, entry: TelepathExportedChat) {
        self.context = context
        self.entry = entry
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }

        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: self.presentationData))
        self._hasGlassStyle = true

        self.statusBar.statusBarStyle = self.presentationData.theme.rootController.statusBarStyle.style
        self.title = entry.title.isEmpty ? TelepathStrings(self.presentationData.strings).exportSheetTitle : entry.title
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: PresentationResourcesRootController.navigationShareIcon(self.presentationData.theme),
            style: .plain,
            target: self,
            action: #selector(self.sharePressed)
        )
    }

    required public init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// a link tapped in the export. telegram's own links (t.me and friends, tg://, instant view
    /// pages) open inside the client, exactly as from a chat; everything else goes to the browser.
    /// neither replaces the export page.
    private func openLink(_ url: URL) {
        let string = url.absoluteString
        let host = url.host?.lowercased() ?? ""
        let scheme = url.scheme?.lowercased() ?? ""
        let isTelegramLink = scheme == "tg" || scheme == self.context.sharedContext.applicationBindings.appSpecificScheme.lowercased()
            || isTelegramMeLink(string)
            || isTelegraPhLink(string)
            || isTelegramWebShortLink(string)
            || host.hasSuffix(".t.me")
        if isTelegramLink {
            self.context.sharedContext.openExternalUrl(
                context: self.context,
                urlContext: .generic,
                url: string,
                forceExternal: false,
                presentationData: self.presentationData,
                navigationController: self.navigationController as? NavigationController,
                dismissInput: {}
            )
        } else {
            self.context.sharedContext.applicationBindings.openUrl(string)
        }
    }

    @objc private func sharePressed() {
        telepathShareExportedChatFile(context: self.context, entry: self.entry, from: self)
    }

    override public func loadDisplayNode() {
        self.displayNode = TelepathExportedChatViewControllerNode(presentationData: self.presentationData, entry: self.entry, openUrl: { [weak self] url in
            self?.openLink(url)
        })
        self.displayNodeDidLoad()
    }

    override public func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)

        self.controllerNode.containerLayoutUpdated(layout, navigationBarHeight: self.navigationLayout(layout: layout).navigationFrame.maxY, transition: transition)
    }
}

private final class TelepathExportedChatViewControllerNode: ViewControllerTracingNode, WKNavigationDelegate {
    private let entry: TelepathExportedChat
    private let openUrl: (URL) -> Void
    private var webView: WKWebView?
    private var didAppearContent = false

    init(presentationData: PresentationData, entry: TelepathExportedChat, openUrl: @escaping (URL) -> Void) {
        self.entry = entry
        self.openUrl = openUrl

        super.init()

        self.backgroundColor = presentationData.theme.list.plainBackgroundColor

        let configuration = WKWebViewConfiguration()
        let webView = WKWebView(frame: CGRect(), configuration: configuration)
        webView.allowsBackForwardNavigationGestures = false
        // long-pressing a message opens the export's own menu (sender, message and topic ids);
        // WebKit's link preview would take that gesture first.
        webView.allowsLinkPreview = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.alpha = 0.0
        webView.navigationDelegate = self
        webView.loadFileURL(entry.htmlURL, allowingReadAccessTo: entry.contentDirectory)
        self.view.addSubview(webView)
        self.webView = webView
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        // the export's own files (its page, media, in-page anchors) stay in the viewer; any other
        // address leaves it.
        if url.isFileURL || url.scheme?.lowercased() == "about" {
            decisionHandler(.allow)
            return
        }
        decisionHandler(.cancel)
        self.openUrl(url)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !self.didAppearContent else {
            return
        }
        self.didAppearContent = true
        UIView.animate(withDuration: 0.25, delay: 0.0, options: [.curveEaseOut], animations: {
            webView.alpha = 1.0
        })
    }

    func containerLayoutUpdated(_ layout: ContainerViewLayout, navigationBarHeight: CGFloat, transition: ContainedViewLayoutTransition) {
        if let webView = self.webView {
            webView.frame = CGRect(
                origin: CGPoint(x: 0.0, y: navigationBarHeight),
                size: CGSize(width: layout.size.width, height: max(1.0, layout.size.height - navigationBarHeight))
            )
        }
    }
}
