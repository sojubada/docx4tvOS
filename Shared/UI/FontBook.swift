import CoreText
import UIKit

/// 문서가 부르는 글꼴 이름 → 실제 글꼴. 번들에 Pretendard(고딕)·나눔명조(명조)를 넣어 두었다.
enum FontBook {
    private static var ready = false
    private static var cache: [String: CTFont] = [:]
    private static let lock = NSLock()

    static var files: [URL] {
        guard let dir = Bundle.main.url(forResource: "Fonts", withExtension: nil),
              let l = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return [] }
        return l.filter { ["otf", "ttf"].contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
    static func register() {
        guard !ready else { return }
        ready = true
        var ok = 0
        for f in files { if CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil) { ok += 1 } }
        DiagLog.info(.font, "fonts registered", detail: "ok=\(ok) of=\(files.count)")
    }

    static func isSerif(_ name: String?) -> Bool {
        guard let n = name?.lowercased() else { return false }
        return ["명조", "바탕", "궁서", "신명", "batang", "myeongjo", "myungjo", "times", "georgia", "cambria", "garamond", "serif", "song", "ming", "mincho"].contains { n.contains($0) }
            && !n.contains("sans")
    }

    static func font(_ s: CharStyle, scale: CGFloat = 1) -> CTFont {
        let size = CGFloat(s.size) * scale * (s.vert == 0 ? 1 : 0.65)
        let serif = isSerif(s.font)
        let key = "\(serif)|\(s.bold)|\(s.italic)|\(size)|\(s.scale)"
        lock.lock(); defer { lock.unlock() }
        if let f = cache[key] { return f }
        let name = serif ? (s.bold ? "NanumMyeongjoBold" : "NanumMyeongjo") : (s.bold ? "Pretendard-Bold" : "Pretendard-Regular")
        var m = CGAffineTransform(a: CGFloat(s.scale), b: 0, c: s.italic ? 0.2 : 0, d: 1, tx: 0, ty: 0)
        var f = CTFontCreateWithName(name as CFString, size, &m)
        if CTFontCopyPostScriptName(f) as String != name {
            // 번들 글꼴이 없으면(시험 등) 시스템 글꼴.
            f = CTFontCreateCopyWithAttributes(UIFont.systemFont(ofSize: size, weight: s.bold ? .bold : .regular) as CTFont, size, &m, nil)
        }
        if cache.count > 400 { cache.removeAll() }
        cache[key] = f
        return f
    }
}
