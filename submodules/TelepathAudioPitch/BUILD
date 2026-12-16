load("@rules_cc//cc:objc_library.bzl", "objc_library")
load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

swift_library(
    name = "TelepathAudioPitch",
    module_name = "TelepathAudioPitch",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    copts = [
        "-warnings-as-errors",
        "-no-warnings-as-errors",
    ],
    deps = [
        ":TelepathAudioDSP",
    ],
    visibility = [
        "//visibility:public",
    ],
)

objc_library(
    name = "TelepathAudioDSP",
    enable_modules = True,
    module_name = "TelepathAudioDSP",
    srcs = ["Native/TelepathAudioDSP.cpp"],
    hdrs = ["PublicHeaders/TelepathAudioDSP/TelepathAudioDSP.h"],
    includes = ["PublicHeaders"],
    copts = ["-std=c++17", "-O2"],
    sdk_dylibs = ["c++"],
    visibility = ["//visibility:public"],
)
