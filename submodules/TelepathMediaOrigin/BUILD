load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library", "swift_test")

# telepath: which client's jpeg encoder wrote a file (messages ▸ show media origin), and what an outgoing jpeg's
# header should claim (messages ▸ spoof media origin). foundation only.
swift_library(
    name = "TelepathMediaOrigin",
    module_name = "TelepathMediaOrigin",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    copts = [
        "-warnings-as-errors",
    ],
    deps = [
    ],
    visibility = [
        "//visibility:public",
    ],
)

# host (macos) test: the module needs nothing but foundation.
# run with `./build-input/bazel-9.2.0-darwin-arm64 test //submodules/TelepathMediaOrigin:TelepathMediaOriginTests`.
swift_test(
    name = "TelepathMediaOriginTests",
    srcs = [
        "Tests/TelepathMediaOriginTests.swift",
    ],
    copts = [
        "-warnings-as-errors",
    ],
    deps = [
        ":TelepathMediaOrigin",
    ],
)
