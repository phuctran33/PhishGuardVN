# PhishGuardVN — Báo cáo mô hình của nhóm 4

[Đọc báo cáo PDF](PhishGuardVN_Model_Report.pdf)

## Biên dịch

Dùng XeLaTeX với TeX Live, các phông Liberation Serif, Liberation Sans và Liberation Mono. Trong thư mục chứa main.tex, chạy lệnh sau để cập nhật mục lục, danh sách hình và tham chiếu.

    latexmk -xelatex -halt-on-error -interaction=nonstopmode main.tex

Tệp kết quả là main.pdf. Đổi tên thành PhishGuardVN_Model_Report.pdf khi cập nhật bản đọc trong kho mã nguồn. Các hình PDF trong img đã sẵn sàng cho việc biên dịch.

## Nguồn số liệu

- [Kết quả thực nghiệm tại cc6587f](https://github.com/phuctran33/PhishGuardVN/tree/cc6587fd894fccc26d556b64ca6f71c547ed9b2e/reports/tables)
- [Cấu hình tích hợp tại cce6946](https://github.com/phuctran33/PhishGuardVN/blob/cce694634ba78829a12c4d43957fdf3ac6278505/docs/product_acceptance.md)
- [Mẫu báo cáo HCMUS của Hoang-Quan Tran](https://www.overleaf.com/latex/templates/hcmus-report-template/zyrhmsxynwqs)
