Fixture ảnh QR cho qr_decoder_test.dart (sinh bằng OpenCV QRCodeEncoder; mỗi ảnh đã được giải mã
lại bằng bộ giải mã OpenCV độc lập để chắc chắn nội dung đúng).

- qr_url.{png,jpg,webp}: https://example.com/Login?Q=A
- qr_wifi.png: WIFI:S:cafe;T:WPA;P:12345678;;       (không phải URL)
- qr_bare_domain.png: example.com/login             (tên miền trần, không scheme)
- qr_ftp.png: ftp://files.example.com/a.zip         (scheme khác)
- qr_bad_port_url.png: https://example.com:99999/x  (URL http(s) nhưng cổng sai; do parser báo)
- qr_two_different.png: hai mã khác nội dung, cách xa nhau
- qr_two_same.png: hai mã cùng nội dung (coi là một)
- no_qr_noise.png, no_qr_blank.png: không có mã
- too_many_pixels.png: 2200x2000 = 4,4 triệu pixel (> 4*1024*1024)
- unsupported.bmp: định dạng không hỗ trợ
