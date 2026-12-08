# PhishGuardVN cho Chrome

Extension Manifest V3 kiểm tra link người dùng chọn qua cùng API Teacher với Web. Cần Chrome hoặc Chromium. Có thể dùng API HTTPS trên Render ngay sau khi cài.

## Cài và demo

1. Mở `chrome://extensions`, bật **Developer mode**, chọn **Load unpacked** rồi chọn thư mục `apps/extension` hoặc thư mục đã giải nén có `manifest.json`. Sau khi đổi source, dùng **Reload** ở trang này.
2. Trong **Details → Extension options**, nhập `https://phishguardvn-api.onrender.com`, chọn lưu và đồng ý quyền chỉ cho hostname đó.
3. Nhấn chuột phải vào một hyperlink và chọn **Kiểm tra bằng PhishGuardVN**. Cửa sổ hiển thị hostname, nhãn, phiên bản engine, score và threshold từ API.
4. Nếu Render vừa ngủ, Extension sẽ chờ máy chủ qua `/health`. Dùng **Thử lại** nếu kết nối hết thời gian chờ. Kiểm [trạng thái API](https://phishguardvn-api.onrender.com/health) trước khi demo.

Để phát triển local, giữ mặc định `http://127.0.0.1:8000` và [chạy FastAPI chế độ Teacher](../../docs/backend.md).

Dùng ca an toàn khi demo. Ví dụ dùng một trang HTML cục bộ chứa link `https://www.vietcombank.com.vn/` và link tổng hợp `https://vietcombank-verify.example.net/login/secure?mode=demo`. Chọn menu trên link và đối chiếu với POST `/predict`. Các ca 422, offline, 503, timeout và retry có trong checklist và biên bản kiểm thử. [Kết quả và ca demo](../../reports/week8_9_hung_verification.md)

## Quyền và dữ liệu

- `contextMenus` đăng ký menu riêng cho hyperlink. `storage` chỉ lưu địa chỉ backend do người dùng chọn.
- Quyền mặc định là HTTP tới `127.0.0.1` theo match pattern của Chrome. Tùy chọn HTTPS và `localhost` xin quyền theo hostname khi người dùng lưu. Chrome cấp quyền hostname trên các cổng của scheme tương ứng. Đổi backend sẽ thu hồi quyền tùy chọn cũ.
- URL được chuyển một lần qua bộ nhớ cho cửa sổ kết quả và lưu ở đó trong thời gian có thể thử lại. Chỉ `POST /predict` mang URL đã chọn. Probe `/health` không có body. Fetch bỏ credential tự động, cache và redirect. Cửa sổ chỉ hiển thị hostname. Extension dùng extension pages và service worker, không có content script, quyền lịch sử hay telemetry.
- Thiết lập địa chỉ backend tin cậy. Một link có thể mang thông tin riêng tư trong path, query hoặc userinfo.
- Score Teacher chưa hiệu chuẩn nguy cơ thực tế. Nhãn benign có nghĩa là mô hình chưa phát hiện dấu hiệu phishing ở ngưỡng đang phục vụ.

```sh
node --test apps/extension/tests/*.test.mjs
```

Bộ test Node kiểm manifest, quyền, URL/config boundary, schema, status lỗi và timeout. Kiểm native context menu dùng Chrome for Testing và backend Teacher thật. [Chi tiết thực thi](../../reports/week8_9_hung_verification.md)
