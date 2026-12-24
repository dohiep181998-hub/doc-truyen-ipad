# Đọc Truyện iPad (Native iPadOS)

Ứng dụng đọc truyện tranh **Native iPadOS** viết hoàn toàn bằng **SwiftUI + UIKit + PDFKit + CoreImage** (không dùng thư viện ngoài, tương thích iPadOS / iOS 16+).

## Tính năng nổi bật
- **Hiệu ứng lật sách 3D gốc của Apple (`UIPageViewController .pageCurl`)**, hỗ trợ thêm chế độ **Lướt ngang** và **Cuộn dọc**.
- **Tối ưu riêng cho iPad:** Xoay ngang tự động mở **2 trang đôi** có bóng gáy sách ở giữa (`spineLocation: .mid`), xoay dọc hiển thị **1 trang toàn màn hình**, hỗ trợ Split View & Slide Over.
- **Đọc trực tiếp PDF, CBZ/ZIP & thư mục ảnh** — không bị giới hạn bộ nhớ Safari.
- **Tự động nhận diện `Trên iPad của tôi → Đọc Truyện`** trong app **Tệp (Files)** và **3uTools** (`UIFileSharingEnabled = true`).
- **Tối ưu chất lượng mực in & bảo vệ mắt:** Chỉnh độ đậm mực (`Contrast`), độ sắc nét (`Sharpness`), nền `Tối / OLED / Giấy ấm / Sáng` và ánh sáng ấm theo thời gian thực.
- **Phóng to 2 ngón & chạm đúp zoom** mượt mà (tự khóa cuộn khi ở mức 1× để vuốt lật trang không bị khựng).
- **Hỗ trợ bàn phím rời (Magic Keyboard):** `←` / `→` / `Space` lật trang, `Esc` về kệ sách.
- **Lưu tiến trình đọc tự động** + banner **Đọc tiếp** + lọc `Tất cả / Đang đọc / Chưa đọc / Đã xong`.

## Build file `.ipa` tự động trên GitHub Actions
Push mã nguồn lên repository GitHub (nhánh `main`) → tab **Actions** tự động chạy trên `macos-15` với XcodeGen và xuất file **`DocTruyenIPad.ipa`** tại mục **Releases** và **Artifacts**.

Xem chi tiết hướng dẫn cài bằng **SideStore** tại [HUONG_DAN_CAI_SIDESTORE.md](./HUONG_DAN_CAI_SIDESTORE.md).
