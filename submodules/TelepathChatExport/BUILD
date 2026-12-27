load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

# telepath: the chat export (telepath ▸ messages ▸ chat export) and its exported chats screen. depends on nothing that
# depends on the profile screens, settings or TelegramUI, which all depend on it.
swift_library(
    name = "TelepathChatExport",
    module_name = "TelepathChatExport",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    deps = [
        "//submodules/SSignalKit/SwiftSignalKit",
        "//submodules/AsyncDisplayKit",
        "//submodules/Display",
        "//submodules/TelegramCore",
        "//submodules/TelegramPresentationData",
        "//submodules/TelegramStringFormatting",
        "//submodules/PresentationDataUtils",
        "//submodules/AccountContext",
        "//submodules/AppBundle",
        "//submodules/AvatarNode",
        "//submodules/ChatPresentationInterfaceState",
        "//submodules/ComponentFlow",
        "//submodules/ContextUI",
        "//submodules/GZip",
        "//submodules/ItemListPeerItem",
        "//submodules/ItemListUI",
        "//submodules/LottieBinding",
        "//submodules/OverlayStatusController",
        "//submodules/UndoUI",
        "//submodules/UrlHandling",
        "//submodules/WebPBinding",
        "//submodules/TelegramUI/Components/ChatTimerScreen",
        "//submodules/TelegramUI/Components/LegacyChatHeaderPanelComponent",
        "//submodules/TelegramUI/Components/SliderComponent",
        "//third-party/ZipArchive:ZipArchive",
    ],
    visibility = [
        "//visibility:public",
    ],
)
