import Foundation

// telepath: the words of the messages page's rows for seconds in times, message deletion effects and sending inline
// results without "via @bot".
extension TelepathStrings {
    // MARK: - Seconds in times

    /// the master switch (`TelepathFlags.secondsInTimes`).
    public var messagingSecondsInTimes: String { return self.text("Seconds in Times", "Секунды во времени") }
    public var messagingSecondsInBubbles: String { return self.text("In Message Bubbles", "В сообщениях") }
    public var messagingSecondsInChatList: String { return self.text("In the Chat List", "В списке чатов") }
    public var messagingSecondsInLastSeen: String { return self.text("In Last Seen", "В «был(а) в сети»") }
    public var messagingSecondsInOtherPlaces: String { return self.text("In Other Places", "В других местах") }
    /// the footer under the places, shown while the master is on.
    public var messagingSecondsInfo: String { return self.text("Choose where times show seconds. Last seen with seconds is the exact time instead of “5 minutes ago”. Other places: message info, read and reaction times, media dates and logs. Times you pick yourself, like schedules, never get seconds.", "Выберите, где время показывается с секундами. «Был(а) в сети» с секундами — точное время вместо «5 минут назад». Другие места: сведения о сообщении, время прочтения и реакций, даты медиа и журналы. Время, которое вы выбираете сами, например в расписании, секунд не получает.") }

    // MARK: - Deletion

    public var messagingDeletionEffects: String { return self.text("Message Deletion Effects", "Эффект удаления сообщений") }
    public var messagingDeletionEffectsInfo: String { return self.text("Deleted messages turn to dust. Off, they disappear at once.", "Удалённые сообщения рассыпаются в пыль. Если выключено, они просто исчезают.") }

    // MARK: - Inline bots

    public var messagingSendWithoutVia: String { return self.text("Send Without via @bot", "Отправлять без «via @bot»") }
    public var messagingSendWithoutViaInfo: String { return self.text("An inline bot's result is sent as your own message, without “via @bot”. Its buttons are not sent, and the bot cannot change the message later. Games, invoices and widgets are still sent through the bot.", "Результат инлайн-бота отправляется как ваше собственное сообщение, без «via @bot». Его кнопки не отправляются, и бот не сможет потом изменить сообщение. Игры, счета и виджеты по-прежнему отправляются через бота.") }
}
