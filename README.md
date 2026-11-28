<p align="center"><img src="assets/icon.png" width="160" alt="3MF Preview icon"></p>

# 3MF Preview

Quick Look extension cho macOS: hiện **thumbnail trong Finder** và **xem trước 3D xoay được khi bấm Space** (chọn được từng plate) cho file `.3mf` (Bambu Studio, OrcaSlicer, PrusaSlicer, MakerWorld, Printables…), giống như macOS làm sẵn với file STL.

*A tiny macOS Quick Look extension that shows Finder thumbnails and Space-bar previews for `.3mf` 3D-printing files.*

- **Space → mô hình 3D**: kéo để xoay, cuộn để zoom, chọn plate ở thanh phía trên. Màu theo filament của từng object/part.
- Thumbnail Finder nhẹ: chỉ đọc ảnh PNG có sẵn trong file. Không chạy nền, không sửa file.
- Hoạt động ở mọi thư mục, ổ ngoài, USB.
- Universal: Apple Silicon và Intel, macOS 13 trở lên.

## Cài đặt

1. Tải **`3MF-Preview.zip`** ở trang [Releases](../../releases/latest).
2. Giải nén, kéo **`3MF Preview.app`** vào thư mục **Applications**.
3. App chưa được Apple ký/notarize, nên macOS sẽ chặn lần đầu. Mở **Terminal** và chạy:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/3MF Preview.app"
   ```
   (Hoặc: mở app → bị chặn → **System Settings → Privacy & Security** → kéo xuống bấm **Open Anyway**.)
4. Mở **3MF Preview** một lần (sẽ hiện thông báo đã cài) để macOS đăng ký extension.
5. Vào **System Settings → General → Login Items & Extensions → Quick Look**, đảm bảo **3MF Preview** đang bật.
6. Nếu Finder chưa hiện hình ngay, chạy:
   ```bash
   qlmanage -r && qlmanage -r cache && killall Finder
   ```

> File 3MF không có ảnh xem trước bên trong (ví dụ xuất thẳng từ phần mềm CAD) sẽ vẫn hiện icon mặc định. Mở và lưu lại bằng Bambu Studio / OrcaSlicer / PrusaSlicer là có ảnh.

## Gỡ cài đặt

Xoá `3MF Preview.app` khỏi Applications, rồi chạy `qlmanage -r`.

## Tự build

Cần Xcode (hoặc Command Line Tools có Swift 5.9+):

```bash
./build.sh
cp -R "build/3MF Preview.app" /Applications/
```

`build.sh` tạo app universal, ký ad-hoc và đóng gói `build/3MF-Preview.zip`.

## Cấu trúc

| File | Vai trò |
|---|---|
| `src/ZipThumb.swift` | Đọc ZIP tối giản, lấy PNG thumbnail trong file 3MF |
| `src/ThumbnailProvider.swift` | Extension thumbnail cho Finder |
| `src/ThreeMF.swift` | Đọc mesh, component, plate và màu filament trong 3MF |
| `src/PreviewViewController.swift` | Xem trước 3D (SceneKit) khi bấm Space |
| `src/App.swift` | App chứa extension |

## License

MIT
