# IMWatching — Hệ thống Phân tích Hành vi Video AI & Giám sát Hệ điều hành

**IMWatching** là ứng dụng web phân tích hành vi video kết hợp **Trí tuệ nhân tạo Đa phương thức (Vision LLM)** và hiện thực hóa trực tiếp các nguyên lý cốt lõi của môn **Nguyên lý Hệ điều hành** (quản lý tiến trình con & bảng PCB, chống tiến trình Zombie bằng RAII, đồng bộ hóa Semaphore/Mutex chống Deadlock, giao tiếp IPC đường ống/tín hiệu, truy xuất phần cứng bằng Win32 API và đọc tệp ngẫu nhiên HTTP 206 / `lseek`).

---

## 1. Kiến trúc & Công nghệ

| Thành phần | Công nghệ / Phiên bản | Cổng mặc định | Vai trò |
| :--- | :--- | :---: | :--- |
| **Backend** | Rust (`rustc`/`cargo` >= 1.80, tested 1.98.1), Axum 0.7, Tokio 1.x, SQLx 0.8 | `8080` | REST API (JWT HS256), bộ điều phối HĐH (`OsRuntime`), giám sát phần cứng (`HardwareMonitor` Win32 FFI), pipeline xử lý video |
| **Frontend** | Node.js >= 20 (tested v24.19.0, npm 11.17.0), Svelte 4.2, Vite 5.4, TypeScript 5.x, Chart.js 4.x | `5173` | Giao diện người dùng (Sáng / Tối), quay webcam (`MediaRecorder`), tư vấn phần cứng, màn hình giám sát HĐH 2 chế độ |
| **Media Subprocesses** | FFmpeg & FFprobe >= 6.0 (tested 9.0, trong `PATH`) | — | Tiến trình con đọc metadata (`ffprobe`), chuyển mã H.264 (`ffmpeg:transcode`), tách khung hình theo FPS (`ffmpeg:extract_frames`) |
| **Cơ sở dữ liệu** | SQLite 3 (chế độ WAL, tự động migrate qua `backend/migrations/`) | — | Lưu `users`, `videos`, `video_frames`, `detected_events`, `event_attributes`, `chat_messages`, `settings` |

> **Lưu ý về `requirements.txt`:** Dự án **không yêu cầu Python**. Tệp [`requirements.txt`](requirements.txt) ở thư mục gốc chỉ lưu danh mục phiên bản môi trường và gói phụ thuộc để đối chiếu (toàn bộ dòng đều là comment `#`, nên nếu chạy `pip install -r requirements.txt` vẫn hoàn toàn an toàn và không báo lỗi).

### Tính năng nổi bật

- **Quản lý tiến trình & Hệ điều hành (`backend/src/os_runtime.rs`, `backend/src/hardware_monitor.rs`):**
  - **Bảng PCB thời gian thực (`PcbEntry`) & 0 Zombie Process:** Theo dõi PID thực của `ffprobe` / `ffmpeg`, thu hồi bằng `wait_with_output()` kết hợp `ProcessGuard` (RAII `Drop`) và đo CPU thực từng tiến trình con bằng Win32 `GetProcessTimes()`.
  - **Đồng bộ hóa & Tránh Deadlock:** Worker Pool dùng `tokio::sync::Semaphore` kết hợp `std::sync::Mutex` và `tokio::sync::Notify`, áp dụng thứ tự khóa 3 cấp (`pipeline_semaphore` → `subprocess_semaphore` → `critical_section Mutex`).
  - **Bộ lấy mẫu nền 500 ms & Lộ trình 3 giai đoạn:** Lưu vết đầy đủ `GĐ 1 (Khởi động) → GĐ 2.1 (ffprobe) → GĐ 2.2 (ffmpeg transcode) → GĐ 2.3 (ffmpeg extract) → GĐ 2.4 (AI Vision) → GĐ 3 (Thu hồi & Idle)` vào Ring Buffer có giới hạn, chống rò rỉ bộ nhớ.
  - **Màn hình Giám sát 2 chế độ (`Tài nguyên và hệ điều hành`):** *Chế độ người dùng* (4 đồng hồ CPU/RAM/Ổ đĩa/Mạng) và *Chế độ kỹ thuật* (Lộ trình 6 bước, biểu đồ tách riêng CPU ứng dụng + tiến trình con khỏi CPU tổng hệ thống, bảng PCB kèm cột `CPU (%)`, hàng đợi tác vụ và danh sách API/System Call).
- **Xử lý video, AI & Giao diện (`backend/src/jobs.rs`, `backend/src/video.rs`, `backend/src/ai.rs`):**
  - **Tùy chọn FPS phân tích (`1–60 FPS`):** Chọn nhanh `2 FPS` (Nhanh), `15 FPS` (Cân bằng), `30 FPS` (Chi tiết) hoặc nhập tùy ý ngay trong *Thư viện video* để điều tiết tải CPU/Disk I/O của `ffmpeg`.
  - **Thuật toán gộp khung hình tất định (`SegmentMerger`):** Tách rõ vai trò Vision LLM (nhận diện từng khung hình tĩnh) và mã Rust tất định (tính `motion_score` lưới 24×24 Rec.601 phân biệt `standing`/`walking`, gộp đa tuyến khung hình liên tiếp theo `(behavior_name, severity, subject_signature)`).
  - **Quay Webcam & Tư vấn phần cứng (`UploadHardwareAdvisor`):** Bản ghi webcam lưu tạm trong RAM trình duyệt (`Blob URL`), hỗ trợ tải về máy hoặc hủy giải phóng RAM (`revokeObjectURL`); tự động đánh giá 4 trụ cột CPU/RAM/Mạng/Ổ đĩa trước khi tải lên.
  - **Trình phát video phân đoạn (HTTP 206 Partial Content / `lseek`), Dòng thời gian sự kiện, Tìm kiếm theo từ khóa, Tóm tắt AI & Chatbot hỏi đáp.**
  - **Trang Cài đặt (`Settings`):** Chọn mô hình AI Gemini (`gemini-3.5-flash-lite` mặc định nhanh & ổn định, hoặc tùy chọn `gemini-4-hydrogen`) và chuyển đổi **Giao diện Tối / Sáng** (lưu trong `localStorage`).

---

## 2. Yêu cầu Môi trường (Cho máy trắng)

### Trên Windows 10 / 11 (x64) — Khuyên dùng để chạy đầy đủ Win32 Hardware Telemetry
1. **Microsoft Visual Studio 2022 C++ Build Tools (MSVC v143 + Windows SDK)** — bắt buộc cho trình liên kết Rust MSVC và biên dịch SQLite.
2. **Rust stable** (`rustc` >= 1.80, `cargo` >= 1.80) — https://rustup.rs
3. **Node.js LTS** >= 20.0 (`node`, `npm` >= 10) — https://nodejs.org
4. **FFmpeg & FFprobe** >= 6.0 (đã thêm vào `PATH`) — https://www.gyan.dev/ffmpeg/builds/

*(Trên Windows, có thể cài tự động toàn bộ 4 thành phần trên bằng cách nhấp đúp **`INSTALL.bat`**, sử dụng `winget`.)*

### Hoặc dùng Docker (Windows / macOS / Linux)
- **Docker Desktop / Docker Engine** có hỗ trợ `docker compose`. *(Lưu ý: trên container Linux, phần đọc thông số phần cứng Win32 API tự chuyển sang nhánh Linux mặc định; mọi chức năng web, `ffprobe`/`ffmpeg`, PCB, Semaphore và AI hoạt động bình thường.)*

---

## 3. Hướng dẫn Cài đặt & Chạy trên Máy trắng

### Cách 1: Tự động trên Windows bằng `INSTALL.bat` & `START.bat` (Khuyên dùng)

1. **Tải mã nguồn** (hoặc giải nén thư mục dự án `IMWatching`).
2. **Chạy cài đặt lần đầu:** Nhấp đúp vào **`INSTALL.bat`** ở thư mục gốc.
   - Script tự kiểm tra và cài qua `winget`: *Visual Studio 2022 C++ Build Tools*, *Rust*, *Node.js LTS*, *FFmpeg/ffprobe*.
   - Tự chạy `npm install` + `npm run build` trong `frontend/` và `cargo build` trong `backend/`. *(Lần đầu biên dịch Rust có thể mất khoảng 2–5 phút.)*
   - Tự sao chép `backend\.env.example` → `backend\.env` (nếu chưa có) và tạo thư mục `backend\data\`, `backend\media\videos\`.
   - *(Nếu Windows yêu cầu khởi động lại sau khi cài C++ Build Tools, hãy khởi động lại máy rồi chạy lại `INSTALL.bat`.)*
3. **Khởi động hệ thống:** Nhấp đúp vào **`START.bat`** ở thư mục gốc.
   - Tự mở 2 cửa sổ terminal chạy **Backend (`http://localhost:8080`)** và **Frontend (`http://localhost:5173`)**.
   - Tự chờ cả Backend (`/api/health`) và Frontend (`http://localhost:5173`) sẵn sàng rồi tự mở trình duyệt.
4. **Dừng hệ thống:** Nhấn `Ctrl+C` trong cửa sổ Backend (kích hoạt *Graceful Shutdown* qua tín hiệu `SIGINT`, tự đóng SQLite WAL an toàn) và đóng 2 cửa sổ Backend/Frontend.

---

### Cách 2: Chạy thủ công bằng PowerShell (2 Terminal)

> Thực hiện từ thư mục gốc `IMWatching`.

#### Bước 1: Kiểm tra công cụ đã cài trong `PATH`
```powershell
rustc --version
cargo --version
node -v
npm -v
ffmpeg -version
ffprobe -version
```

#### Bước 2: Tạo tệp biến môi trường cho Backend (Bắt buộc trước khi chạy)
```powershell
Copy-Item .\backend\.env.example .\backend\.env
```
> **Quan trọng:** Backend kiểm tra `JWT_SECRET` phải có tối thiểu **32 ký tự**. Tệp `backend\.env.example` đã điền sẵn giá trị mặc định hợp lệ cho môi trường cục bộ và đặt `AI_ENABLED=false` để thầy/bạn có thể chạy ngay **không cần API key**.
> Nếu muốn bật nhận diện Vision AI & Chatbot live, hãy mở `backend\.env` và điền:
> ```env
> AI_ENABLED=true
> AI_BASE_URL=https://generativelanguage.googleapis.com/v1beta/openai
> AI_API_KEY=<GEMINI_API_KEY_CUA_BAN>
> AI_MODEL=gemini-3.5-flash-lite
> CHAT_ENABLED=true
> CHAT_MODEL=gemini-3.5-flash-lite
> ```
> *(Trang **Cài đặt** trên giao diện dùng để chọn model giữa các preset Gemini và đổi Giao diện Tối/Sáng — API key luôn đặt trong `backend\.env` để bảo mật.)*

#### Bước 3: Khởi động Backend (Terminal 1)
```powershell
cd backend
cargo run
```
- Backend lắng nghe tại: **`http://localhost:8080`**
- Khi khởi động, Backend tự tạo tệp SQLite `backend/data/imwatching.db` (chế độ WAL), chạy toàn bộ **11 tệp migration** trong `backend/migrations/` và tạo thư mục `backend/media/`.
- Kiểm tra nhanh API:
  - Health check: `http://localhost:8080/api/health`
  - OS Telemetry (PCB, Semaphore, Phase History): `http://localhost:8080/api/os/metrics`
  - Hardware Telemetry (CPU, RAM, Disk, Network): `http://localhost:8080/api/system/hardware`

#### Bước 4: Khởi động Frontend (Terminal 2)
```powershell
cd frontend
npm install
npm run dev
```
*(Có thể dùng `npm ci` thay cho `npm install` để cài đúng chính xác phiên bản trong `package-lock.json`.)*
- Mở trình duyệt tại: **`http://localhost:5173`**
- Vite tự động proxy mọi request `/api/*` sang `http://127.0.0.1:8080` (cấu hình trong `frontend/vite.config.ts`).

---

### Cách 3: Chạy bằng Docker Compose (1 cổng duy nhất `8080`)

```powershell
docker compose up --build
```
- Mặc định container chạy ở chế độ **`AI_ENABLED=false`** nên **khởi chạy được ngay không cần API key**.
- Sau khi build xong, truy cập trực tiếp cả giao diện web lẫn API tại: **`http://localhost:8080`** (Axum phục vụ sẵn bản build tĩnh của Frontend từ `STATIC_DIR=/app/dist`).
- Muốn bật AI trong Docker, đặt biến môi trường `AI_ENABLED=true` và `AI_API_KEY=<key>` trước khi chạy `docker compose up --build`. *(Tệp `.dockerignore` đã loại trừ `backend/.env`, `frontend/.npm-cache`, `backend/media/videos` và các file quay demo nên không bao giờ rò rỉ khóa bí mật vào image.)*

---

## 4. URL truy cập, Tài khoản & Dữ liệu mẫu

| Hạng mục | Thông tin |
| :--- | :--- |
| **Giao diện Web (Dev)** | `http://localhost:5173` *(dùng `localhost`, không dùng `127.0.0.1` vì Vite dev server bind IPv6 `::1`)* |
| **Backend REST API / Docker Web** | `http://localhost:8080` |
| **API Giám sát HĐH (JSON)** | `http://localhost:8080/api/os/metrics` và `http://localhost:8080/api/system/hardware` |
| **Tài khoản đăng nhập** | Hệ thống **không hardcode mật khẩu mặc định**. Ở màn hình đầu tiên, bấm **Đăng ký** và tạo tài khoản bất kỳ với email hợp lệ và mật khẩu >= 6 ký tự (nếu email đã tồn tại trên bản CSDL mẫu thì chọn một email khác). Muốn gán quyền `admin`, thêm email đó vào `ADMIN_EMAILS` trong `backend/.env` trước khi đăng ký. |
| **Bộ dữ liệu video mẫu** | Đã đi kèm **12 video mẫu** (`1.mp4` – `12.mp4`) trong `backend/media/vid_lib/`. Sau khi đăng nhập, ở trang **Thư viện video**, bấm nút **Nhập video mẫu** để nạp nhanh toàn bộ vào tài khoản mà không cần tải file ngoài. Video nhẹ nhất để test nhanh: `2.mp4` (~1.7 MB) hoặc `9.mp4` (~1.7 MB). |
| **Chạy không cần AI API key** | Khi `AI_ENABLED=false` (mặc định trong `.env.example` và `docker-compose.yml`), toàn bộ pipeline HĐH (`ffprobe` → `ffmpeg` transcode/extract frames, bảng PCB, Semaphore, biểu đồ CPU 3 giai đoạn, HTTP 206 streaming, tóm tắt cục bộ) vẫn hoạt động **100% bình thường**; các khung hình được lưu trạng thái `unanalyzed`. |

---

## 5. Bảng Biến môi trường (`backend/.env`)

Mẫu đầy đủ không chứa key thật nằm tại [`backend/.env.example`](backend/.env.example):

| Biến môi trường | Bắt buộc | Giá trị mặc định | Mô tả |
| :--- | :---: | :--- | :--- |
| `PORT` | Không | `8080` | Cổng lắng nghe HTTP của Backend |
| `DATABASE_URL` | Không | `sqlite://./data/imwatching.db?mode=rwc` | Đường dẫn CSDL SQLite (tự tạo nếu chưa có) |
| `JWT_SECRET` | **Có** | *(>= 32 ký tự)* | Khóa ký token JWT HS256 (bắt buộc tối thiểu 32 ký tự) |
| `MEDIA_DIR` | Không | `./media` | Thư mục lưu video tải lên, `vid_lib/` và khung hình trích xuất |
| `MAX_UPLOAD_BYTES` | Không | `209715200` | Dung lượng tối đa 1 tệp video tải lên (mặc định 200 MiB) |
| `ADMIN_EMAILS` | Không | *(rỗng)* | Danh sách email phân cách bởi dấu phẩy được cấp vai trò `admin` khi đăng ký |
| `FFMPEG_BIN` / `FFPROBE_BIN` | Không | `ffmpeg` / `ffprobe` | Tên hoặc đường dẫn tệp thực thi FFmpeg & FFprobe |
| `FRAME_FPS` | Không | `1` | FPS tách khung hình mặc định (có thể chọn lại `1–60 FPS` trên giao diện) |
| `MAX_CONCURRENT_JOBS` | Không | `clamp(cores/2, 2, 4)` | Số permit tối đa của `pipeline_semaphore` (Worker Pool) |
| `STATIC_DIR` | Không | `../frontend/dist` | Thư mục chứa bản build tĩnh Frontend để Axum phục vụ trực tiếp |
| `AI_ENABLED` | Không | `false` | Bật/tắt gọi Vision LLM (`true` / `false`) |
| `AI_BASE_URL` / `AI_API_KEY` / `AI_MODEL` | Khi bật AI | `gemini-3.5-flash-lite` | Endpoint OpenAI-compatible, API key và model Vision (mặc định `gemini-3.5-flash-lite`, có tùy chọn `gemini-4-hydrogen` trong Cài đặt) |
| `AI_TIMEOUT_SECS` | Không | `60` | Thời gian chờ tối đa (giây) mỗi request Vision API |
| `CHAT_ENABLED` / `CHAT_BASE_URL` / `CHAT_API_KEY` / `CHAT_MODEL` | Không | `gemini-3.5-flash-lite` | Cấu hình kênh Chatbot & Tóm tắt (để trống `URL`/`KEY`/`MODEL` sẽ tự kế thừa kênh Vision) |
| `RUST_LOG` | Không | `info,sqlx=warn,tower_http=info` | Mức log `tracing` của Backend |

---

## 6. Kiểm thử Tự động & Đo lường Hiệu năng HĐH

### 6.1. Chạy bộ Unit Test & Stress Test Hệ điều hành (Rust)
```powershell
cd backend
cargo test -- --nocapture
```
Bộ kiểm thử gồm **9 test case** (`9 passed; 0 failed`):
- `os_runtime::tests::stress_test_semaphore_and_critical_section`: 20 tác vụ chạy đồng thời tranh chấp Semaphore 2 permit (chứng minh bounded concurrency, không Deadlock/Starvation).
- `os_runtime::tests::test_pcb_lifecycle_and_raii_cleanup`: Kiểm chứng vòng đời PCB và RAII `Drop` (0 Zombie Process).
- `os_runtime::tests::test_three_phase_transitions`: Kiểm chứng chuyển dịch 3 giai đoạn và lưu vết `phase_history` (GĐ 1, 2.1, 2.2, 3).
- `jobs::tests::*` (3 test): Kiểm chứng hàm `subject_signature` và thuật toán gộp khung hình đa tuyến `SegmentMerger`.
- `hardware_monitor::tests::*` (3 test): Kiểm chứng đọc thông số phần cứng Win32 API, card mạng và bộ đánh giá phần cứng trước tải lên.

### 6.2. Kiểm tra kiểu dữ liệu & Build Frontend
```powershell
cd frontend
npm run check
npm run build
```

### 6.3. Chạy Script Benchmark CPU 3 Giai đoạn (`500 ms`/mẫu)
Sau khi Backend đã chạy tại cổng `8080`, mở một cửa sổ PowerShell mới tại thư mục gốc:
```powershell
.\scripts\benchmark_cpu_phases.ps1
```
- Script lấy mẫu mỗi **500 ms** qua `/api/os/metrics` và `/api/system/hardware`, hiển thị màu theo từng giai đoạn (Xanh lá: GĐ 1 Idle · Vàng: GĐ 2 Xử lý video · Xanh lam: GĐ 3 Thu hồi, Zombie = 0).
- Tự động xuất dữ liệu chi tiết ra tệp `benchmark_cpu_results.csv`.

---

## 7. Xử lý sự cố thường gặp

| Triệu chứng | Nguyên nhân | Cách khắc phục |
| :--- | :--- | :--- |
| `error: linker 'link.exe' not found` | Chưa cài Visual Studio C++ Build Tools (MSVC) | Chạy `INSTALL.bat`, hoặc cài thủ công *Desktop development with C++* rồi khởi động lại máy |
| `ffprobe: failed to spawn` / `ffmpeg` không tìm thấy | FFmpeg/ffprobe chưa có trong `PATH` | Đóng/mở lại PowerShell sau khi cài FFmpeg, hoặc điền đường dẫn tuyệt đối vào `FFMPEG_BIN` / `FFPROBE_BIN` trong `backend\.env` |
| `JWT_SECRET must be set to a random string of at least 32 chars` | Chưa tạo `backend\.env` hoặc khóa quá ngắn | Chạy `Copy-Item .\backend\.env.example .\backend\.env` |
| Không mở được `http://127.0.0.1:5173` | Vite dev server bind IPv6 `::1` | Truy cập đúng **`http://localhost:5173`** |
| Cổng `8080` hoặc `5173` đã bị chiếm | Đang còn tiến trình cũ chạy nền | Đóng cửa sổ Backend/Frontend cũ hoặc đổi `PORT` trong `backend\.env` |
| Chạy `pip install -r requirements.txt` | Thói quen với dự án Python | Không lỗi, nhưng dự án không dùng Python — hãy chạy `INSTALL.bat` & `START.bat` |
| Phân tích AI trả về `Chưa phân tích` (`AI disabled`) | `AI_ENABLED=false` (chế độ mặc định offline) | Đặt `AI_ENABLED=true`, điền `AI_BASE_URL` và `AI_API_KEY` trong `backend\.env` rồi khởi động lại Backend |

---

## 8. Cấu trúc Thư mục Dự án

```text
IMWatching/
├── INSTALL.bat                      # Cài đặt tự động môi trường & build trên máy Windows trắng
├── START.bat                        # Khởi chạy song song Backend (:8080) & Frontend (:5173)
├── Dockerfile                       # Multi-stage build (Frontend + Backend)
├── docker-compose.yml               # Triển khai 1 lệnh bằng Docker (mặc định offline không cần key)
├── requirements.txt                 # Bảng đối chiếu phiên bản công cụ & thư viện
├── scripts/
│   └── benchmark_cpu_phases.ps1     # Script đo CPU 3 giai đoạn xuất CSV
├── backend/
│   ├── .env.example                 # Mẫu biến môi trường (không chứa key thật)
│   ├── Cargo.toml                   # Cấu hình & crates Rust
│   ├── Cargo.lock                   # Khóa phiên bản crates Rust
│   ├── migrations/                  # 11 tệp SQL migration (SQLite WAL)
│   ├── media/vid_lib/               # 12 video mẫu (1.mp4 – 12.mp4)
│   └── src/
│       ├── os_runtime.rs            # Bảng PCB, RAII ProcessGuard, Semaphore/Mutex, Phase History
│       ├── hardware_monitor.rs      # Win32 FFI (GetSystemTimes/GetProcessTimes), Sampler 500ms
│       ├── jobs.rs                  # Pipeline đa tiến trình, Motion Score, SegmentMerger
│       ├── video.rs                 # Wrapper tiến trình con ffprobe / ffmpeg
│       ├── ai.rs & chatbot.rs       # Tích hợp Vision LLM & Chatbot
│       ├── ai_config.rs             # Quản lý preset model Gemini (mặc định gemini-3.5-flash-lite)
│       └── handlers/                # REST API (auth, videos, events, media HTTP 206, stats, chat, ai_config)
└── frontend/
    ├── package.json & package-lock.json
    ├── vite.config.ts               # Proxy /api -> http://127.0.0.1:8080
    └── src/
        ├── lib/                     # api.ts, authStore.ts, format.ts, themeStore.ts, UploadHardwareAdvisor.svelte
        └── routes/                  # Login, Register, VideoLibrary, Recorder, VideoPlayer, Chatbot, SystemMonitor, Dashboard, Settings
```
