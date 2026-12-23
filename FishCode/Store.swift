import Foundation

/// 資料存在 app 自己的資料夾，不連網，也不放進 iCloud 備份。
final class Store {
    private let dir: URL
    private var file: URL { dir.appendingPathComponent("data.json") }

    init(dir: URL) {
        self.dir = dir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        #if canImport(UIKit)
        var d = dir
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? d.setResourceValues(v)
        #endif
    }

    /// 還沒有資料時回傳空字串；檔案在但讀不出來時回傳 "unreadable"，頁面會先保留壞檔再載入原始資料。
    func load() -> String {
        guard FileManager.default.fileExists(atPath: file.path) else { return "" }
        guard let d = try? Data(contentsOf: file), let s = String(data: d, encoding: .utf8) else { return "unreadable" }
        return s
    }

    func save(_ s: String) -> Bool {
        do { try Data(s.utf8).write(to: file, options: .atomic); return true } catch { return false }
    }

    func keepBad() {
        let name = "data-bad-\(Int(Date().timeIntervalSince1970 * 1000)).json"
        try? FileManager.default.moveItem(at: file, to: dir.appendingPathComponent(name))
    }
}
