# IMWatching

**Đề tài:** Phân loại video nguy hiểm thông qua nhận dạng hành vi  
**Học phần:** Hệ điều hành – `2611COMP133202`  
**Giảng viên hướng dẫn:** ThS Nguyễn Phương Nam  
**Nhóm thực hiện:** Nhóm 6

**IMWatching** là ứng dụng web phân tích hành vi trong video bằng AI, đồng thời minh họa các cơ chế cốt lõi của Hệ điều hành như quản lý tiến trình con (`ffprobe`/`ffmpeg`) qua bảng PCB, chống Zombie bằng RAII, đồng bộ Semaphore/Mutex, giám sát CPU/RAM theo thời gian thực và truyền phát video HTTP 206 (`lseek`). Backend viết bằng **Rust (Axum + SQLite)**, Frontend viết bằng **Svelte 4 + Vite**.

---

## 1. Yêu cầu môi trường

- **Windows 10/11 (x64)** *(khuyên dùng — có sẵn `INSTALL.bat` tự động cài)*:
  - Microsoft Visual Studio 2022 C++ Build Tools (MSVC v143)
  - Rust (`rustc` / `cargo` >= 1.80)
  - Node.js LTS >= 20 (`npm` >= 10)
  - FFmpeg & FFprobe >= 6.0 (đã thêm vào `PATH`)
- **Hoặc Docker Desktop** nếu chạy bằng Docker Compose.

> Dự án **không dùng Python**. Tệp [`requirements.txt`](requirements.txt) chỉ ghi danh sách phiên bản môi trường/thư viện để tham khảo.

---

## 2. Hướng dẫn cài đặt và chạy

### Cách 1: Tự động trên Windows *(Khuyên dùng)*

1. Giải nén thư mục dự án `IMWatching`.
2. Nhấp đúp **`INSTALL.bat`** để tự động cài đặt công cụ còn thiếu, tải thư viện, build Frontend/Backend và tạo tệp cấu hình `backend\.env`.
   - *Lần đầu biên dịch Rust mất khoảng 2–5 phút.*
   - *Nếu Windows yêu cầu khởi động lại sau khi cài C++ Build Tools, hãy khởi động lại máy rồi chạy lại `INSTALL.bat`.*
3. Nhấp đúp **`START.bat`** để chạy song song Backend (`:8080`) và Frontend (`:5173`). Khi cả hai sẵn sàng, trình duyệt sẽ tự mở.
4. Khi muốn dừng, nhấn `Ctrl+C` trong cửa sổ Backend rồi đóng 2 cửa sổ Backend/Frontend.

### Cách 2: Chạy thủ công bằng PowerShell (2 Terminal)

Thực hiện từ thư mục gốc `IMWatching`.

1. **Kiểm tra công cụ trong `PATH`:**
   ```powershell
   rustc --version
   cargo --version
   node -v
   npm -v
   ffmpeg -version
   ffprobe -version
   ```
2. **Tạo tệp biến môi trường:**
   ```powershell
   Copy-Item .\backend\.env.example .\backend\.env
   ```
3. **Terminal 1 — Chạy Backend (`http://localhost:8080`):**
   ```powershell
   cd backend
   cargo run
   ```
4. **Terminal 2 — Chạy Frontend (`http://localhost:5173`):**
   ```powershell
   cd frontend
   npm install
   npm run dev
   ```
   *(Có thể dùng `npm ci` thay cho `npm install` để cài đúng phiên bản trong `package-lock.json`.)*

### Cách 3: Chạy bằng Docker Compose (1 cổng `8080`)

```powershell
docker compose up --build
```
Sau khi build xong, mở **`http://localhost:8080`** (mặc định chạy offline `AI_ENABLED=false`, không cần API key).

---

## 3. Truy cập và chạy thử nhanh

| Mục | Hướng dẫn |
| :--- | :--- |
| **Giao diện Web (Dev)** | `http://localhost:5173` *(dùng đúng `localhost`, không dùng `127.0.0.1`)* |
| **Backend API / Docker Web** | `http://localhost:8080` |
| **Tài khoản** | Bấm **Đăng ký** ngay trên màn hình đầu tiên (email hợp lệ, mật khẩu >= 6 ký tự). |
| **Video mẫu có sẵn** | Sau khi đăng nhập, vào **Thư viện video** → bấm **Nhập video mẫu** để nạp **12 video** (`1.mp4`–`12.mp4`, nhẹ nhất là `2.mp4` ~1.7 MB). |

### Bật AI Vision & Chatbot *(tùy chọn)*

Mặc định `backend\.env.example` đặt `AI_ENABLED=false` để chạy mượt ngay không cần API key (toàn bộ luồng `ffprobe`/`ffmpeg`, bảng PCB, giám sát CPU/RAM và phát video HTTP 206 vẫn hoạt động bình thường). Nếu muốn bật nhận diện AI trực tiếp, mở `backend\.env` và sửa:

```env
AI_ENABLED=true
AI_BASE_URL=https://generativelanguage.googleapis.com/v1beta/openai
AI_API_KEY=<GEMINI_API_KEY_CUA_BAN>
AI_MODEL=gemini-3.5-flash-lite
CHAT_ENABLED=true
CHAT_MODEL=gemini-3.5-flash-lite
```

*(Sau đó khởi động lại Backend để áp dụng.)*

---

## 4. Xử lý nhanh lỗi thường gặp

| Lỗi / Triệu chứng | Cách khắc phục |
| :--- | :--- |
| `error: linker 'link.exe' not found` | Chạy `INSTALL.bat`, hoặc cài Visual Studio C++ Build Tools rồi khởi động lại máy. |
| Không tìm thấy `ffmpeg` / `ffprobe` | Đóng/mở lại PowerShell sau khi cài FFmpeg, hoặc điền đường dẫn tuyệt đối vào `FFMPEG_BIN` / `FFPROBE_BIN` trong `backend\.env`. |
| `JWT_SECRET must be set...` | Chạy `Copy-Item .\backend\.env.example .\backend\.env`. |
| Không mở được `http://127.0.0.1:5173` | Mở đúng địa chỉ **`http://localhost:5173`** (Vite bind IPv6 `::1`). |
| Cổng `8080` hoặc `5173` đã bị chiếm | Đóng cửa sổ Backend/Frontend cũ hoặc đổi `PORT` trong `backend\.env`. |
| Lỡ chạy `pip install -r requirements.txt` | Không lỗi nhưng không cần thiết vì dự án không dùng Python; hãy dùng `INSTALL.bat` / `START.bat`. |
