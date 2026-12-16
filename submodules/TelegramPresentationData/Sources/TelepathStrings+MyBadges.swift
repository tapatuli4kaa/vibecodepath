import Foundation

// Telepath: the "my badges" page (settings ▸ telepath ▸ appearance ▸ badges).
extension TelepathStrings {
    public var myBadges: String { return self.text("My Badges", "Мои значки") }
    public var myBadgesHeader: String { return self.text("YOUR BADGES", "ВАШИ ЗНАЧКИ") }
    public var myBadgesHiddenTitle: String { return self.text("Hidden", "Скрытые") }
    public var myBadgesHiddenPlaceholder: String { return self.text("Drop a badge here to hide it", "Перетащите значок сюда, чтобы скрыть его") }
    public var myBadgesInfo: String { return self.text("Press and hold a badge, then drag it: across your name to move it to the other side, between other badges to change their order, or down onto the shelf to hide it. Holding a badge without moving it also hides it. Tap a hidden badge to show it again. Everyone sees your badges the way you arrange them here.", "Нажмите на значок и удерживайте, затем перетащите: через имя — чтобы перенести на другую сторону, между другими значками — чтобы изменить порядок, вниз на полку — чтобы скрыть. Если удерживать значок, не двигая его, он тоже скроется. Нажмите на скрытый значок, чтобы вернуть его. Все видят ваши значки так, как вы их расставите здесь.") }
    public var myBadgesNone: String { return self.text("You have no badges yet.", "У вас пока нет значков.") }
    public var myBadgesDescriptionHeader: String { return self.text("DESCRIPTION FROM BADGE", "ОПИСАНИЕ ОТ ЗНАЧКА") }
    public var myBadgesDescriptionInfo: String { return self.text("Your profile shows the description of the badge chosen here.", "В вашем профиле показывается описание выбранного здесь значка.") }
    public var myBadgesLoadFailed: String { return self.text("Could not load your badges. Try again later.", "Не удалось загрузить ваши значки. Попробуйте позже.") }
    public var myBadgesSaveFailed: String { return self.text("Could not save. Check your connection and try again.", "Не удалось сохранить. Проверьте соединение и попробуйте ещё раз.") }
    public var myBadgesOtherDevice: String { return self.text("Could not confirm this account with Telegram. Try again in a minute.", "Не удалось подтвердить аккаунт через Telegram. Попробуйте ещё раз через минуту.") }
    public var myBadgesRetry: String { return self.text("Try Again", "Повторить") }
}
