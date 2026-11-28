import QuickLookUI
import AppKit
import UniformTypeIdentifiers

class PreviewProvider: QLPreviewProvider, QLPreviewingController {
    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        guard let data = ZipThumb.thumbnail(at: request.fileURL), let img = NSImage(data: data) else {
            throw NSError(domain: "3MFPreview", code: 1)
        }
        var size = img.size
        if size.width < 512 { let k = 512 / max(size.width, 1); size = CGSize(width: size.width * k, height: size.height * k) }
        return QLPreviewReply(dataOfContentType: .png, contentSize: size) { _ in data }
    }
}
