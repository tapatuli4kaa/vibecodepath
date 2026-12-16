import UIKit
// Telepath: "Show touches".
import Display

@objc(Application) class Application: UIApplication {
    override func sendEvent(_ event: UIEvent) {
        super.sendEvent(event)
        // Telepath: after delivery, so "Show touches" only observes: it never takes or delays a touch.
        TelepathTouchIndicators.handle(event)
    }
}
