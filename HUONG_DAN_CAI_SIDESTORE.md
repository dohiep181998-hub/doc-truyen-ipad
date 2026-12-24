# Hướng dẫn Build file `.ipa` và cài **Đọc Truyện** lên iPad bằng **SideStore**

Vì máy tính hiện tại dùng Windows (Apple chỉ cho phép biên dịch app iOS/iPadOS gốc trên macOS), mình đã đóng gói sẵn toàn bộ mã nguồn + **GitHub Actions** để máy chủ macOS miễn phí của GitHub tự build ra file **`DocTruyenIPad.ipa`** cho bạn.

---

## Phần 1: Build file `DocTruyenIPad.ipa` bằng GitHub (khoảng 3–5 phút)

> Không cần cài Git trên Windows — có thể kéo thả trực tiếp trên trình duyệt!

1. Đăng nhập tài khoản tại **https://github.com** → bấm **New repository** (đặt tên ví dụ `doc-truyen-ipad`, chọn **Public** hoặc **Private**, bấm **Create repository**).
2. Vào repo vừa tạo → bấm **uploading an existing file** (hoặc **Add file → Upload files**).
3. Mở thư mục `comic-reader-ipad-native` trên PC, chọn **TẤT CẢ** file và thư mục bên trong gồm:
   - `project.yml`
   - `README.md`
   - `HUONG_DAN_CAI_SIDESTORE.md`
   - Thư mục `Sources`
   - Thư mục `Resources`
   - **Thư mục ẩn `.github`** *(lưu ý bật **View → Show → Hidden items** trong File Explorer nếu bạn không thấy `.github`, hoặc tải file zip rồi giải nén kiểm tra kỹ có `.github/workflows/build-ipa.yml`!)*
   - *(Lưu ý: GitHub web kéo thả không upload được thư mục quá sâu nếu bấm kéo thiếu `.github` — mẹo chắc ăn nhất: bấm vào repo → **Add file → Create new file**, gõ đường dẫn `.github/workflows/build-ipa.yml` rồi dán nội dung file `build-ipa.yml` vào, bấm **Commit changes**!)*
4. Sau khi upload xong toàn bộ lên nhánh **`main`**, bấm sang tab **Actions** trên GitHub.
5. Chờ khoảng **2–4 phút** cho tới khi dòng **Build DocTruyenIPad IPA** hiện tích xanh ✅.
6. Bấm sang mục **Releases** (cột phải trang chủ repo) → bạn sẽ thấy bản **`Đọc Truyện iPad v1.0.0`** kèm file **`DocTruyenIPad.ipa`** để tải trực tiếp về iPad!

*(Nếu không thấy trong Releases, bấm thẳng vào lượt chạy xanh trong tab **Actions** → kéo xuống **Artifacts** → tải `DocTruyenIPad-ipa.zip` rồi giải nén lấy `DocTruyenIPad.ipa`.)*

---

## Phần 2: Cài **SideStore** lên iPad bằng máy Windows (chỉ làm 1 lần duy nhất)

1. **Trên Windows:**
   - Cài **iTunes** (bản trực tiếp từ Apple/Microsoft Store) hoặc **Apple Devices** để PC nhận diện iPad qua cáp USB.
   - Tải **iloader** (công cụ cài SideStore chính thức khuyên dùng) từ trang hướng dẫn chính thức: **https://sidestore.io**.
2. **Trên iPad:**
   - Cắm cáp USB nối iPad với PC → mở khóa màn hình → bấm **Tin cậy (Trust)** và nhập mật mã.
   - Vào **Cài đặt → Quyền riêng tư & Bảo mật → Chế độ nhà phát triển (Developer Mode)** → **Bật** và khởi động lại iPad.
3. **Cài SideStore:**
   - Mở **iloader** trên Windows → đăng nhập Apple ID *(nên dùng Apple ID phụ nếu muốn tách biệt)* → chọn iPad của bạn → bấm **Install SideStore**.
   - Khi xong, trên iPad vào **Cài đặt → Cài đặt chung → Quản lý VPN & Thiết bị** → chọn Apple ID dưới mục *Ứng dụng nhà phát triển* → bấm **Tin cậy (Trust)**.
4. **Bật VPN cục bộ & Pair file (theo hướng dẫn trực tiếp của SideStore):**
   - Tải app VPN mà phiên bản SideStore yêu cầu từ App Store (thường là **LocalDevVPN** / **StosVPN** hoặc **WireGuard** kèm profile của SideStore).
   - Nạp file pairing (`.plist` nếu công cụ hỏi) và **BẬT VPN** mỗi khi mở SideStore để cài hoặc gia hạn app.

> Từ lần sau trở đi: **không cần cắm PC nữa!** Chỉ cần iPad có Wi-Fi + bật VPN cục bộ → mở **SideStore** → bấm **Refresh All** là app gia hạn thêm 7 ngày ngay trên iPad.

---

## Phần 3: Cài `DocTruyenIPad.ipa` vào SideStore

1. Trên iPad, mở **Safari**, vào link **Releases** trên GitHub của bạn → tải **`DocTruyenIPad.ipa`** (lưu trong app **Tệp / Downloads**).
2. Bật **VPN cục bộ của SideStore**.
3. Mở **SideStore** → chuyển sang tab **My Apps** → bấm nút **`+`** ở góc trên trái.
4. Chọn file **`DocTruyenIPad.ipa`** vừa tải → chờ vài chục giây để SideStore ký & cài.
5. Biểu tượng **Đọc Truyện** sẽ hiện ngay trên màn hình chính iPad!

---

## Phần 4: Chép 184 tập truyện PDF vào iPad (siêu nhanh, không cần Safari)

App đã bật sẵn `UIFileSharingEnabled = true`, nên có 2 cách chép siêu tiện:

### Cách A: Chép qua cáp USB bằng **3uTools** / **Apple Devices** (Nhanh nhất cho 184 tập ~4.5 GB)
1. Cắm iPad vào PC → mở **3uTools** (hoặc **Apple Devices / iTunes → Tệp chia sẻ**).
2. Vào **Apps → File Sharing → chọn Đọc Truyện**.
3. Kéo thả toàn bộ **184 file `Tap 01.pdf` – `Tap 184.pdf`** từ thư mục `C:\Users\Hoang Hiep\Documents\Thần đồng đất việt - PDF` vào.
4. Mở app **Đọc Truyện** trên iPad (kéo xuống để làm mới nếu đang mở) → cả **184 tập** hiện đủ bìa ngay!

### Cách B: Mở từ app **Tệp (Files)** / USB / iCloud Drive
- Chép thư mục truyện vào **Tệp (Files) → Trên iPad của tôi → Đọc Truyện**, **HOẶC** mở app **Đọc Truyện** → bấm **`+`** → **Liên kết cả thư mục truyện** để đọc thẳng không tốn thêm dung lượng nhân đôi file!
