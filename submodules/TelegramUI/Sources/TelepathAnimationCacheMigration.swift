import Foundation

// Telepath: the animation cache once held every other frame of every lottie animation; LottieAnimationCache now keeps
// all of them for big ones and for 30 fps ones. cached items carry no frame-rate mark, so the old cache is cleared
// once per media folder: moved aside at once (cheap) and deleted in the background, so the new cache starts empty.
func telepathClearAnimationCacheIfNeeded(path: String) {
    let key = "telepath.animationCacheCleared.v1:" + path
    let defaults = UserDefaults.standard
    if defaults.bool(forKey: key) {
        return
    }
    defaults.set(true, forKey: key)

    let fileManager = FileManager.default
    guard fileManager.fileExists(atPath: path) else {
        return
    }
    let trashPath = path + "-telepath-old-" + UUID().uuidString
    do {
        try fileManager.moveItem(atPath: path, toPath: trashPath)
    } catch {
        return
    }
    DispatchQueue.global(qos: .utility).async {
        try? FileManager.default.removeItem(atPath: trashPath)
    }
}
