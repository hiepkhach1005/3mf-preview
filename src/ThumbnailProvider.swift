import QuickLookThumbnailing
import AppKit

class ThumbnailProvider: QLThumbnailProvider {
    override func provideThumbnail(for request: QLFileThumbnailRequest,
                                   _ handler: @escaping (QLThumbnailReply?, Error?) -> Void) {
        guard let data = ZipThumb.thumbnail(at: request.fileURL),
              let img = NSImage(data: data), img.size.width > 0, img.size.height > 0 else {
            handler(nil, NSError(domain: "3MFPreview", code: 1)); return
        }
        let m = request.maximumSize
        let s = min(m.width / img.size.width, m.height / img.size.height)
        let size = CGSize(width: img.size.width * s, height: img.size.height * s)
        handler(QLThumbnailReply(contextSize: size, currentContextDrawing: {
            img.draw(in: CGRect(origin: .zero, size: size))
            return true
        }), nil)
    }
}
