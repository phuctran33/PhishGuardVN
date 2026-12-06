# Bàn giao tài nguyên thực nghiệm ML

Phạm vi bàn giao là PhishGuardVN `main` tại commit `16c9c24072bc73628eae905256021eb24dfb4aa4`. Quy trình Official Test được khóa trong commit `c589c441657b02d0c848468635f4893d01e26bd3` trước lần chấm cuối. Trạng thái lần chấm nằm trong `evaluation.json`. Trường `official_test_evaluated` trong các lock phát hành mô tả trạng thái tại thời điểm đóng gói. [Commit nguồn](https://github.com/phuctran33/PhishGuardVN/commit/16c9c24072bc73628eae905256021eb24dfb4aa4) · [Freeze](../reports/tables/official_test/freeze.json) · [Kết quả đánh giá](../reports/tables/official_test/evaluation.json)

## Đối chiếu với yêu cầu của giảng viên

Nguồn là `ml-model.pdf`, 3 trang, SHA-256 `68939a1618c3a4263300f13d08cda9001a7c4bfdae1abc476a3ff2c21ca39a53`.

| Yêu cầu | Tài nguyên và phạm vi |
| --- | --- |
| Giới thiệu bài toán | Phát hiện phishing nhị phân từ văn bản URL. E1 dùng 12 đặc trưng lexical. E2 bổ sung tám đặc trưng thương hiệu. Teacher v2 kết hợp nhánh URL text và nhánh E2. [Bài toán và bối cảnh dữ liệu](../README.md) · [Teacher v2](teacher_v2_release.md) |
| Train, Validation, Test và lý do chia | Chia chính thức theo thời gian và nhóm domain từ PhishVN. Tập CSV gốc chia 69,49% / 13,68% / 16,83%. Cohort Gold/Silver đủ điều kiện chia 68,85% / 8,34% / 22,81%. Phần chọn cấu hình dùng Group CV trên Train vì Validation có 24 mẫu dương. [Tỷ lệ và số mẫu](../reports/tables/ml_evidence/split_populations.csv) · [Datasheet](datasheet.md) |
| Tiền xử lý | Parser offline, dữ liệu thiếu và bất hợp lệ, E1/E2, scaler hoặc vocabulary fit trong fitting partition. BERT dùng tokenizer của checkpoint công khai. Bronze chỉ góp soft targets cho Student. [Quy trình dữ liệu](../reports/data_report_final.md) · [Cấu hình thực nghiệm](../reports/tables/ml_evidence/training_config.json) |
| Ít nhất ba mô hình và lý do lựa chọn | Dummy là mốc lớp đa số. LR kiểm tra tín hiệu lexical tuyến tính. SVM text đo tín hiệu character n-gram. Mô hình cây và MLP đo đóng góp của E2 và tương tác phi tuyến. Stacking kết hợp hai loại tín hiệu. Student đo trade-off đối với inference offline. [Các giai đoạn benchmark](#chỉ-mục-benchmark) |
| Kiến trúc, tham số và activation | Sơ đồ các họ neural và bảng tham số theo fold, gồm input, output, layer, hidden units, embedding, kernel, attention, activation, dropout, tham số trainable/frozen và kích thước theo loại artifact. [Sơ đồ SVG](../reports/figures/ml_evidence/architectures.svg) · [Bảng kiến trúc](../reports/tables/ml_evidence/architecture.csv) |
| Loss, optimizer, LR, scheduler, hyperparameters và tuning | Cấu hình thực thi, grid và cấu hình đã chọn, seed, thư viện, thời lượng có sẵn. MLP sklearn dùng Adam, neural URL dùng AdamW và Student dùng Adam. Stacking dùng SVM, gradient boosting và logistic regression với cơ chế tối ưu tương ứng. [Bảng cấu hình](../reports/tables/ml_evidence/training_config.json) |
| Learning curves và nhận xét về hội tụ | 41 replay fits. CSV theo epoch hoặc bước optimizer có BCE, accuracy, AP hai partition, learning rate và thời lượng. Đường KD objective nằm trên panel riêng với hard-label BCE. [Nguồn CSV](../reports/tables/learning_curves/) · [Hình SVG](../reports/figures/learning_curves/) · [Mức dao động và gap](../reports/tables/learning_curves/gap_by_run.csv) |
| Đánh giá Test và confusion matrix | Sáu mô hình trên cùng 4.332 URL Gold/Silver. Predictions, nhãn, ngưỡng và scores đầy đủ để tái tính. [Metrics](../reports/tables/official_test/metrics.csv) · [Predictions](../reports/tables/official_test/predictions.csv.gz) · [Confusion matrices](../reports/figures/official_test/confusion_matrices.svg) · [PR](../reports/figures/official_test/pr.svg) · [ROC](../reports/figures/official_test/roc.svg) |
| Overfitting, underfitting và so sánh | So sánh trong từng partition, độ phân tán giữa các fold, kết quả Train resubstitution và Test, thay đổi prevalence, nguồn và định dạng. [Train và Test](../reports/tables/ml_evidence/frozen_train_test_comparison.csv) · [Gap giữa các fold](../reports/tables/learning_curves/group_cv_spread.csv) · [Nhãn theo nguồn và định dạng](../reports/tables/ml_evidence/source_format_label.csv) |
| Trường hợp dự đoán sai | FP/FN theo nguồn, định dạng, loại URL, tier và tín hiệu thương hiệu. Ví dụ có ID, host đã defang, score, ngưỡng và đặc trưng quan sát được. [Nhóm lỗi](../reports/tables/official_test/error_strata.csv) · [Ví dụ](../reports/tables/official_test/error_examples.csv) · [Phân bố score](../reports/figures/official_test/score_distribution.svg) |
| Chú thích, đơn vị và trích dẫn | Các SVG có chú thích nguồn, trục và đơn vị. Tài liệu tham khảo kiến trúc và dữ liệu ở cuối trang. Yêu cầu trình bày bản nộp được xử lý ở giai đoạn viết báo cáo. |

## Chỉ mục benchmark

| Giai đoạn | Tài nguyên hiện có | Scope |
| --- | --- | --- |
| Baseline Dummy/LR | [Week 4 CV](../reports/tables/04_cv_summary.csv) · [Validation](../reports/tables/04_validation_metrics.csv) | Group CV Train và Official Validation |
| Advanced E1, E1/E2 ablation | [E1](../reports/tables/05_readable_comparison.csv) · [Ablation](../reports/tables/06_comparison.csv) · [So sánh từng fold](../reports/tables/06_paired_folds.csv) | Nested Group CV. E2 v0 dùng reference lịch sử |
| Benchmark E2 v1 và URL text | [Week 6](../reports/tables/week6/comparison.csv) · [Tham số](../reports/tables/week6/parameters.csv) | Nested Group CV. E2 v1 dùng reference đã xác minh |
| Biểu diễn URL và neural | [So sánh](../reports/tables/url_research/comparison.csv) · [325 fits](../reports/tables/url_research/fit_ledger.csv) · [Diagnostic replays](../reports/tables/learning_curves/) | Nested Group CV tái sử dụng các fold phát triển |
| Stacking và Teacher | [So sánh stacking](../reports/tables/stacking/summary.csv) · [Quyết định chọn Teacher](../reports/tables/stacking/promotion.json) · [Operating point](../reports/tables/stacking/candidate/metadata.json) | Chọn mô hình và ngưỡng theo Train. Các cohort external là bằng chứng bổ sung |
| KD và các nhánh Student | [Hard-only, Core KD và Bronze KD](../reports/tables/student_kd/historical_kd_effect.csv) · [Mã nguồn và các đối chứng lịch sử](https://github.com/phuctran33/PhishGuardVN/tree/8389b371728d4aab8246c0cf9606eb788a8e0365/reports/tables/student_bronze_kd) | Group CV Train và các seed kiểm tra đã đăng ký |
| Student int8 | [Manifest phát hành](../artifacts/student_mlp_android/manifest.json) · [Quantization OOF](../reports/tables/student_kd/quantization_oof.csv) · [Replay Validation](../reports/tables/student_kd/quantization_validation.json) | Cùng trọng số float32/int8 trong từng phép đo. Gói Android phát hành được chấm riêng bằng trọng số sẵn có |
| Official Test | [Freeze](../reports/tables/official_test/freeze.json) · [Data audit](../reports/tables/official_test/data_audit.json) · [Kết quả cuối](../reports/tables/official_test/metrics.csv) | Cùng cohort cuối kỳ, mỗi mô hình dùng operating point đã khóa |

## Bằng chứng để phân tích

- Official Test có 8.941 dòng, gồm 4.332 Gold/Silver và 4.609 Bronze ngoài phạm vi nhãn của benchmark. 3.845 mẫu benign và 487 mẫu phishing được chấm với coverage 100% cho sáu mô hình. Số ID và URL thô trùng lặp đều bằng 0. Bốn dòng thuộc hai nhóm trùng sau canonicalization vẫn được giữ. Số mẫu overlap theo ID, URL, URL chuẩn hóa và registrable domain đều bằng 0 khi đối chiếu với Train, Validation hoặc 8.192 mẫu Bronze dùng để fit Student. [Kiểm định dữ liệu](../reports/tables/official_test/data_audit.json) · [Đối chiếu overlap](../reports/tables/official_test/overlap.csv)
- Teacher v2 có 24 FP và 317 FN tại ngưỡng 0,6945740700635259. 19 FP thuộc Tranco. Trong lớp phishing, FNR là 32/92 với tín hiệu thương hiệu và 285/395 khi thiếu tín hiệu đó. Hai nhóm khác nhau về loại URL và thành phần mẫu. Ví dụ Teacher v2 bỏ sót mẫu `77cc44d3…` có hostname đơn giản và sáu đặc trưng từ brand reference đều bằng 0. Mẫu `fb7d8b0c…` có brand và domain mismatch nhưng score chỉ 0,156. Các ví dụ gợi ý kiểm tra mức tín hiệu của hostname và các nhóm điểm ở từng nhánh. [Lỗi theo nhóm](../reports/tables/official_test/error_strata.csv) · [Ví dụ có ID](../reports/tables/official_test/error_examples.csv)
- Phishing prevalence trong Gold/Silver đủ điều kiện là 15,86% Train, 1,51% Validation và 11,24% Test. Tất cả mẫu dương của ba partition đều từ `tinnhiemmang`. Ở Test, cả 487 mẫu dương có dạng host-only. Kết quả phù hợp để mô tả PhishVN và cách lấy mẫu hiện tại. [Số lượng theo split](../reports/tables/ml_evidence/split_populations.csv) · [Bằng chứng theo source và format](../reports/tables/ml_evidence/source_format_label.csv)
- FastText-style kết thúc với Train AP 0,364–0,410 và held-fold AP 0,330–0,360 sau bốn epoch. Cả hai cùng thấp hơn Char-CNN trên các fold này, phù hợp với dấu hiệu học chưa đủ trong ngân sách đã chạy. BERT-tiny có hard-label BCE gap cuối 0,092–0,107 nats/URL sau hai epoch. Learning curves cho phép phân tích chênh lệch và dao động trong từng fold. Các ngân sách ngắn hạn chế nhận định về hội tụ. [Chỉ số theo run](../reports/tables/learning_curves/gap_by_run.csv) · [Biểu đồ gap](../reports/figures/learning_curves/terminal_cv_gaps.svg)
- Student phát hành dùng 4.096 n-gram, hidden width 64, 262.273 tham số, Adam LR 0,003, batch 128, 384 bước và seed 49. Core dùng đích `q = (1 − α)y + αp_teacher` với α = 0,9. Bronze dùng `q = p_teacher` và trọng số mỗi mẫu `λ × N_core / N_bronze` với λ = 0,25. Objective là weighted BCE chia cho tổng trọng số. Teacher theo từng outer fitting fold tạo targets cho nghiên cứu Group CV. Teacher phát hành full-Train tạo targets cho lần fit full-Train. [Handoff Student](week7_android_mlp_handoff.md) · [Provenance của các replay](../reports/tables/learning_curves/student.json)
- Đối chiếu lịch sử ở cùng width và seed cho thấy mean-fold AP tăng 0,00504 từ hard-only sang Core KD và tăng thêm 0,00858 khi dùng Bronze soft targets. So sánh Core KD với hard-only giữ nguyên fitting Core và kiến trúc. So sánh Bronze KD với Core KD thay đổi cả nguồn và số mẫu. [Bảng đối chiếu KD](../reports/tables/student_kd/historical_kd_effect.csv)
- Lượng tử hóa riêng ma trận trọng số đầu tiên theo từng hidden unit bằng `scale = max(abs(weight)) / 127`. Các gói OOF giảm 69,65%–70,39%, với agreement tại cùng ngưỡng từ 99,98% đến 100%. Gói Android phát hành có 283.334 byte gzip. Replay có vocabulary phát hành đạt agreement giữa float32 và int8 là 100% trên 1.585 mẫu Validation, với max score delta 0,00149. [Quantization OOF](../reports/tables/student_kd/quantization_oof.csv) · [Quantization Validation](../reports/tables/student_kd/quantization_validation.json)

## Giới hạn của bằng chứng

- Các learning curves đến từ diagnostic replay. MLP E1/E2 tái lập scores lịch sử gần sai số số học. FT-Transformer và BERT-tiny có chênh lệch so với scores lịch sử trong môi trường macOS ARM, dù đã đối chiếu cấu hình, fold, seed và checkpoint. Manifest ghi cả độ lệch loss và scores. Các benchmark gốc vẫn là căn cứ cho so sánh lịch sử. [FT-Transformer](../reports/tables/learning_curves/ft_transformer.json) · [BERT-tiny](../reports/tables/learning_curves/pretrained_url_transformer.json)
- Bản dựng Student với vocabulary refit có 78 thuật ngữ trong hiệu đối xứng với vocabulary phát hành. Dùng vocabulary phát hành trong replay chẩn đoán làm max score delta so với Student phát hành giảm từ 0,24222 xuống 0,00073 và khớp cả 1.585 quyết định Validation. Byte của trọng số vẫn khác. Phép so sánh float32/int8 dùng trọng số của từng replay hoặc từng fold đã lưu. Official Test dùng nguyên gói int8 phát hành. [Kiểm tra lượng tử hóa](../reports/tables/student_kd/quantization_validation.json)
- Nhánh Tiny MLP và nghiên cứu mở rộng byte CNN được lưu trong commit nghiên cứu riêng. Chúng cung cấp kết quả CV và trade-off cho những cấu hình mở rộng. Những replay ở đây bao phủ các họ neural trên `main`, Student phát hành và hai profile byte CNN của archive mà Student phát hành tham chiếu. [Archive Tiny MLP](https://github.com/phuctran33/PhishGuardVN/tree/73610c4f2d085cdeb9002ca8cf84b5a697f4409a/reports/tables/student_tiny_mlp)

## Tái kiểm chứng

Các lệnh dùng CPython 3.11 và `requirements-teacher.txt`. Các phần bổ sung cài được từ extras `research`, `teacher`, `api` và `test`. Tên đường dẫn `../ml-student-source` chỉ worktree của commit Student đã khóa.

```sh
git worktree add --detach ../ml-student-source 8389b371728d4aab8246c0cf9606eb788a8e0365
python scripts/verify_ml_evidence.py --research-root ../ml-student-source
python -m pytest -q --teacher-root=. --teacher-api
git diff --name-status 16c9c24072bc73628eae905256021eb24dfb4aa4...HEAD
```

Tái chạy các chẩn đoán Train/Validation và dựng lại biểu đồ từ dữ liệu đã lưu bằng các lệnh sau.

```sh
python scripts/prepare_url_research.py
python scripts/replay_ml_learning_curves.py numeric-mlp
python scripts/replay_ml_learning_curves.py url
python scripts/replay_student_learning_curves.py --research-root ../ml-student-source
python scripts/summarize_ml_evidence.py --research-root ../ml-student-source
python scripts/render_ml_evidence.py all
```

Vòng kỹ thuật tái tính metrics từ 25.992 dòng predictions, kiểm 165 kết quả fold lịch sử, 3.762 điểm quan sát trên đường cong, số tham số, 19 hình và hash của bằng chứng. Regression suite có 646 pass và một bộ parametrization Brand rỗng được skip. Các CSV handoff cục bộ dùng cho test split nằm dưới `data/interim`. Vòng đối chiếu giảng viên nằm trong bảng đầu trang. [Kết quả kiểm chứng](../reports/tables/ml_evidence/verification.json)

Các script bổ sung gồm `evaluate_official_test.py`, `ml_evidence_data.py`, `replay_ml_learning_curves.py`, `replay_student_learning_curves.py`, `kd_bronze_observer.patch`, `render_ml_evidence.py`, `summarize_ml_evidence.py` và `verify_ml_evidence.py`. Pipeline neural có thêm instrumentation đọc metric và test hồi quy kiểm tra tính bất biến của lần fit. `artifacts/official_test_controls` lưu đúng ba đối chứng fit từ Train đã được khóa. Danh sách file đầy đủ có trong [manifest bàn giao](../reports/tables/ml_evidence/changed_files.txt).

## Nguồn trích dẫn học thuật

- PhishVN v3.1.0 và định nghĩa nhãn, tier, split. [Dataset và DOI](https://doi.org/10.17632/b97hxbxtpd.4)
- Devlin và cộng sự, BERT. Checkpoint BERT-tiny được pin tại revision ghi trong manifest. [Bài báo](https://aclanthology.org/N19-1423/) · [Checkpoint](https://huggingface.co/google/bert_uncased_L-2_H-128_A-2)
- Gorishniy và cộng sự, FT-Transformer dùng cho tabular data. [Bài báo](https://arxiv.org/abs/2106.11959)
- Bojanowski và cộng sự, biểu diễn subword được tham chiếu cho FastText-style. [Bài báo](https://aclanthology.org/Q17-1010/)
- Hinton, Vinyals và Dean, mô hình Teacher–Student và distillation. [Bài báo](https://arxiv.org/abs/1503.02531)
