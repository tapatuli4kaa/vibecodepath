import Foundation

// Telepath: buying from telegram.
extension TelepathFlags {
    /// Nothing is bought for real money: an app signed again has no working in-app purchases. The buttons that lead to
    /// premium or to more stars are left out, and a premium gift is paid for with stars only.
    public static var disableTelegramPurchases: Bool {
        return true
    }
}
