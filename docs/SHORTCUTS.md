# Tài liệu Phím tắt & Thao tác — WezTerm + Herdr TUI + Shell

Hướng dẫn nhanh toàn bộ phím tắt và thao tác chuột cho hệ thống terminal **Graphite** (Windows 11 + WSL & Linux).

> **Nguyên tắc phân tầng (không đụng phím nhau):**
> - **WezTerm (cửa sổ ngoài):** `Ctrl+Shift+...` hoặc vào chế độ `Ctrl+Shift+A`
> - **Herdr TUI (workspace / agent):** `Ctrl+B ...`, `Alt+1..9`, `Ctrl+Alt+...`, `Ctrl+Shift+Alt+...`
> - **Herdr Desktop (`herdr-app` độc lập):** phím trực tiếp không dùng prefix (`Alt+1..9`, `Ctrl+1..9`, `Alt+H/J/K/L`, `Ctrl+Shift+...`)
> - **Shell (`pwsh` / `bash` / `zsh`):** `Ctrl+R`, `Ctrl+T`, `Tab`, `F2`, `↑`/`↓`

---

## 1. WezTerm (Cửa sổ, Tab ngoài, Giao diện)

Thanh bar trên cùng đặt danh sách **Tab** ở bên trái; góc phải ngay bên trái 3 nút cửa sổ `[—][□][×]` hiển thị icon gọn (không viền nền): *(badge đỏ **KEY** / workspace nếu có →)* **Pin** → **Ngày** → **Giờ**.

| Phím tắt / Chuột | Chức năng |
|---|---|
| `Ctrl+Shift+T` / `Ctrl+Shift+W` | Mở tab WezTerm mới / Đóng tab hiện tại |
| `Ctrl+Shift+E` | Đổi tên tab WezTerm |
| `Ctrl+Shift+L` | Mở Launch Menu (Herdr, AGM, PowerShell 7, WSL, Bash/Zsh...) |
| `Ctrl+Shift+P` | Mở Command Palette |
| `Ctrl+Shift+R` | Reload lại cấu hình `.wezterm.lua` |
| `Ctrl+Shift+O` | Bật/tắt nền trong suốt Acrylic (`0.92` ↔ `1.0`) |
| `F11` | Toàn màn hình (Fullscreen) |
| `Ctrl+=` / `Ctrl+-` / `Ctrl+0` | Phóng to / Thu nhỏ / Reset cỡ chữ terminal |
| `Ctrl+Shift+Alt+F` | Chuyển nhanh `JetBrains Mono` ↔ `JetBrains Mono NL` (tắt/bật ligatures) |
| `Ctrl+,` | Mở nhanh file `.wezterm.lua` |
| `Shift + Kéo chuột` | **Bypass Herdr**: chọn/bôi đen văn bản trực tiếp ở lớp WezTerm |
| `Ctrl + Click chuột trái` | Mở link URL tại vị trí con trỏ |
| `Chuột phải` | Copy nếu đang bôi đen, ngược lại Paste từ clipboard |

### Chế độ Host Pane của WezTerm (`Ctrl+Shift+A`)

Nhấn `Ctrl+Shift+A` (góc trái thanh bar hiện badge đỏ `KEY host_pane` trong 2 giây), rồi nhấn phím chức năng:

| Phím sau `Ctrl+Shift+A` | Chức năng |
|---|---|
| `\|` hoặc `\` | Chia đôi pane WezTerm theo chiều dọc (trái/phải) |
| `-` | Chia đôi pane WezTerm theo chiều ngang (trên/dưới) |
| `h j k l` hoặc `Mũi tên` | Di chuyển giữa các pane WezTerm |
| `H J K L` (`Shift`) | Chỉnh kích thước pane WezTerm |
| `z` | Phóng to/thu gọn pane hiện tại |
| `x` | Đóng pane WezTerm hiện tại |
| `p` / `s` / `n` | Chọn nhanh pane theo số / Chọn workspace WezTerm / Tạo workspace |
| `Esc` hoặc `Ctrl+G` | Thoát chế độ `host_pane` |

---

## 2. Herdr TUI (Spaces, Tabs, Panes, Agents)

Prefix mặc định là **`Ctrl+B`** (nhấn `Ctrl+B`, thả ra rồi nhấn phím tiếp theo).

| Phím tắt | Chức năng |
|---|---|
| `Ctrl+B b` | Ẩn/hiện sidebar `SPACES` & `AGENTS` bên trái |
| `Ctrl+B w` / `Ctrl+B g` | Mở Workspace Picker / Goto nhanh |
| `Ctrl+B Shift+N` / `Ctrl+B Shift+W` | Tạo Space mới / Đổi tên Space |
| `Ctrl+B Shift+G` | Tạo Git Worktree mới |
| `Ctrl+B Shift+D` | Đóng Space hiện tại |
| `Alt+1` … `Alt+9` | Nhảy thẳng tới Tab `1` … `9` của Herdr |
| `Ctrl+B c` / `Ctrl+B Shift+T` / `Ctrl+B Shift+X` | Tạo tab mới / Đổi tên tab / Đóng tab |
| `Ctrl+B p` / `Ctrl+B n` | Tab trước / Tab sau |
| `Ctrl+B v` / `Ctrl+B -` | Chia pane phải (`v`) / Chia pane dưới (`-`) |
| `Ctrl+B x` / `Ctrl+B Shift+P` | Đóng pane / Đổi tên pane |
| `Ctrl+Alt+Mũi tên` | Chuyển focus pane (Trái / Xuống / Lên / Phải) |
| `Ctrl+Shift+Alt+Mũi tên` | Chỉnh kích thước pane |
| `Ctrl+Alt+Z` | Zoom phóng to/thu nhỏ pane đang focus |
| `Ctrl+B Tab` / `Ctrl+B Shift+Tab` | Xoay vòng qua các pane trong tab |
| `Ctrl+Alt+P` / `Ctrl+Alt+N` | Nhảy sang Agent trước / Agent tiếp theo |
| `Ctrl+B Alt+1..9` | Nhảy trực tiếp tới Agent thứ `1..9` |
| `Ctrl+B a` | Mở popup **AGM TUI** (`85%` màn hình) |
| `Ctrl+B e` / `Ctrl+B Shift+R` | Mở scrollback trong editor / Reload `config.toml` của Herdr |

### Gắn Logo & Subagent cho Sidebar `AGENTS`

```powershell
# Gắn/cập nhật logo thương hiệu theo từng agent đang chạy (✦ agy, ❁ codex, ✺ claude, ▣ opencode...)
python ~/.config/herdr/herdr_agents.py sync        # Linux / WSL
python %APPDATA%\herdr\herdr_agents.py sync        # Windows

# Gắn hoặc xóa dòng subagent thụt lề dưới agent đang focus
python %APPDATA%\herdr\herdr_agents.py subagent set "research"
python %APPDATA%\herdr\herdr_agents.py subagent clear
```

---

## 3. Drawer Files & Git Changes (`right_drawer.py`)

Mở ghép ở cạnh phải tab hiện tại (`FILES` ở trên, `CHANGES` ở dưới) và tương tác được bằng cả **chuột** lẫn **bàn phím**.

### Mở / Điều hướng chung

| Phím / Chuột | Chức năng |
|---|---|
| `Ctrl+B f` | Bật/tắt drawer (focus vào `FILES`) |
| `Ctrl+B d` | Bật/tắt drawer (focus vào `CHANGES`) |
| `Tab` | Chuyển qua lại giữa `FILES` và `CHANGES` |
| `↑` / `↓` hoặc `j` / `k` hoặc `Cuộn chuột` | Di chuyển / Cuộn danh sách |
| `Click [x]` hoặc `q` | Đóng drawer |

### Trong panel `FILES` & `CHANGES`

| Phím / Chuột | Chức năng |
|---|---|
| **Click vào thư mục** (hoặc `Enter`) | Mở/gập thư mục (thư mục có thay đổi đánh dấu chấm vàng `•`) |
| **Click vào file thay đổi** (hoặc `Enter`) | Mở thẳng chế độ **Diff xanh/đỏ** (chỉ hiện các đoạn thay đổi) |
| **Click `[+]` / `[-]`** hoặc nhấn `s` | Stage / Unstage file đang chọn |
| `S` (`Shift+S`) | Stage all / Unstage all toàn repo |
| `c` | Nhập commit message trực tiếp và `Enter` để commit (`Esc` để hủy) |
| `u` | Discard (hoàn tác) thay đổi unstaged — có hỏi xác nhận `y/N` |
| `f` | Chạy `git fetch` |
| `g` | Xem `git log` trực quan |

### Khi đang xem Diff / File Preview

| Phím / Chuột | Chức năng |
|---|---|
| `d` hoặc **Click `[File]` / `[Diff]`** | Chuyển giữa chế độ **Diff** và **File đầy đủ** (có cột lề xanh/đỏ theo Git) |
| `n` / `N` | Nhảy tới hunk thay đổi tiếp theo / trước đó |
| `Esc` hoặc **Click `[<- Back]`** | Quay lại danh sách `FILES` & `CHANGES` |

---

## 4. Herdr Desktop App (`herdr-app`)

Ứng dụng desktop GPUI độc lập (đi kèm `herdr-core` / `hc`), có sẵn sidebar `Spaces` & `Agents` (kèm sub-agent helpers) và panel `Files` / `Changes` tích hợp. Khác với Herdr TUI, `herdr-app` dùng phím tắt trực tiếp, **không cần prefix `Ctrl+B`**.

### Spaces, Tabs & Panes

| Phím tắt | Chức năng |
|---|---|
| `Alt+1` … `Alt+9` | Chuyển Space `1` … `9` |
| `Ctrl+Shift+N` / `Shift+F2` | Tạo Space mới / Đổi tên Space |
| `Ctrl+Shift+PgUp` / `Ctrl+Shift+PgDn` | Chuyển Space trước / sau |
| `Ctrl+1` … `Ctrl+9` | Chuyển Tab `1` … `9` |
| `Ctrl+Shift+T` / `Ctrl+Shift+W` | Tạo Tab mới / Đóng Tab hiện tại |
| `F2` | Đổi tên Tab |
| `Ctrl+Tab` / `Ctrl+Shift+Tab` | Tab sau / Tab trước |
| `Ctrl+PgUp` / `Ctrl+PgDn` *(hoặc `Alt+[` / `Alt+]`)* | Tab trước / Tab sau |
| `Alt+H` / `Alt+J` / `Alt+K` / `Alt+L` *(hoặc `Alt+←` / `Alt+→`)* | Chuyển focus pane (Trái / Xuống / Lên / Phải) |
| `Alt+Shift+H` / `J` / `K` / `L` | Hoán đổi vị trí pane |
| `Ctrl+Shift+O` / `Ctrl+Shift+E` | Chia pane phải (`right`) / chia pane dưới (`down`) |
| `Ctrl+Shift+X` / `Ctrl+Shift+Z` | Đóng pane / Zoom pane |

### Agents, Giao diện & Terminal

| Phím tắt | Chức năng |
|---|---|
| `Alt+↑` / `Alt+↓` | Nhảy tới Agent trước / sau |
| `Ctrl+Shift+B` | Ẩn/hiện sidebar |
| `Ctrl+Shift+K` | Mở Picker |
| `Ctrl+Shift+L` | Chuyển Layout (`Herdr`, `Terminals`, `Herdr 98`, ...) |
| `Ctrl+Shift+P` | Mở Command Palette |
| `Ctrl+,` | Mở Settings |
| `Ctrl+?` / `Ctrl+Shift+/` / `Ctrl+Shift+?` | Mở Help |
| `Ctrl++` / `Ctrl+=` / `Ctrl+-` / `Ctrl+0` | Phóng to / Thu nhỏ / Reset zoom toàn app |
| `Ctrl+Shift+C` / `Ctrl+Shift+V` *(hoặc `Ctrl+Insert` / `Shift+Insert`)* | Copy / Paste |
| `Ctrl+Shift+F` | Tìm kiếm trong terminal đang focus |
| `Ctrl+V` | Paste ảnh từ clipboard (`terminal.paste_image`) |
| `Ctrl+Backspace` | Xóa từ phía trước (`Ctrl+W`) |
| `Ctrl+←` / `Ctrl+→` | Di chuyển con trỏ theo từ (`Esc+b` / `Esc+f`) |

> **Lưu ý cho `herdr-app` (`~/.config/herdr-app` hoặc `$HERDR_APP_HOME`):**
> - Sửa `settings.json` hoặc `keys.json` có hiệu lực **ngay lập tức** (live reload); nếu có lỗi cú pháp, ứng dụng giữ bản hợp lệ cuối và ghi chi tiết ra `settings.error` / `keys.error` / `layout.error` (kiểm tra nhanh bằng `herdr-app status`).
> - Các layout & mod mặc định được ghi lại mỗi lần mở app — hãy dùng `herdr-app do layout.clone` hoặc `mod.clone` trước khi tùy biến.
> - File `keys.json` chỉ được tự động nâng cấp phím mặc định mới khi còn nguyên bản gốc; chỉ dùng `-InstallHerdrAppKeys` / `--install-herdr-app-keys` khi bạn chủ động tự quản lý toàn bộ phím tắt.
> - **`Ctrl+Alt+Shift+Esc`**: Phím khẩn cấp không thể gán lại — sao lưu layout hiện tại & `keys.json` thành `*.reset-<time>` và khôi phục về layout `main` mặc định.

---

## 5. Shell CLI (`PowerShell 7` & `WSL / Linux Bash / Zsh`)

| Phím / Lệnh | Chức năng |
|---|---|
| `z <từ_khóa>` | Nhảy nhanh tới thư mục từng truy cập (`zoxide`) |
| `Ctrl+R` | Tìm mờ lịch sử lệnh (`fzf`) |
| `Ctrl+T` | Tìm mờ file trong thư mục hiện tại và chèn đường dẫn (`fzf` + `fd`) |
| `↑` / `↓` | Lọc lịch sử theo phần đầu lệnh đang gõ *(PowerShell 7)* |
| `Tab` / `F2` | Menu gợi ý chọn lệnh / Chuyển chế độ `InlineView` ↔ `ListView` *(PowerShell 7)* |
| `l` / `ll` / `la` / `lt` | Liệt kê file có icon, trạng thái Git và cây thư mục (`eza`) |
| `bat <file>` | Xem nội dung file có highlight cú pháp & số dòng |
| `rg <từ_khóa>` / `fd <tên>` | Tìm text siêu nhanh / Tìm file (tự bỏ qua `.git`, `node_modules`) |
| `gs` / `gl` / `..` | `git status -sb` / `git log --graph` (20 commit gần nhất) / `cd ..` |

---

## 6. Lưu ý nhanh khi thao tác

- **Gõ tiếng Việt với EVKey64 / UniKey trong Herdr:**
  - **WezTerm (Windows):** đặt `use_ime = false` (tránh chữ ảo) và `allow_win32_input_mode = true` (để khớp `CSI ?9001h` / `windows_vti.rs` của Herdr; dùng `use_ime = true` trên Linux/macOS); Launch Menu tự chạy `chcp 65001` trước khi vào `herdr.exe`.
  - **EVKey64 (`Hệ thống` & `Trường hợp đặc biệt`):** **BỎ TÍCH** *Sử dụng Clipboard để gửi phím* (tránh EVKey bắn `Ctrl+V` làm agent báo `no image or video found in the clipboard`); trong *Trường hợp đặc biệt* đặt `wezterm-gui.exe` ở **Bảng mã: Mặc định/Unicode**, **Kiểu gõ: Telex** và **Cơ chế: Keyboard Hook** (không tạo chữ ảo, gõ `/` ăn ngay). Giữ bàn phím Windows ở `ENG - US`. Nếu vẫn sót phím khi gõ nhanh, bật thêm **Gửi phím kiểu chuẩn**.
- **Reload nhanh sau khi chỉnh config:**
  - WezTerm: `Ctrl+Shift+R`
  - Herdr TUI: `Ctrl+B Shift+R` (hoặc chạy `herdr server reload-config` — không cần tắt `herdr server`).
  - Herdr Desktop (`herdr-app`): tự động reload live sau khi lưu `settings.json` / `keys.json` (kiểm tra trạng thái bằng `herdr-app status`).
