import 'package:flutter_test/flutter_test.dart';
import 'package:phishguard_android/src/shared_url_extractor.dart';

/// Phần đầu URL dùng để dựng chuỗi đúng giới hạn: đúng 20 code point.
const String _prefix = 'https://example.com/';

void main() {
  group('tách URL http(s)', () {
    test('văn bản rỗng hoặc null: không có URL', () {
      expect(extractHttpUrls(null).urls, isEmpty);
      expect(extractHttpUrls('').urls, isEmpty);
      expect(extractHttpUrls('   \n  ').urls, isEmpty);
    });

    test('một URL trong câu, cắt dấu chấm cuối', () {
      final r = extractHttpUrls('Xem trang này https://example.com/a.');
      expect(r.urls, ['https://example.com/a']);
    });

    test('dấu câu và ngoặc bao quanh', () {
      expect(extractHttpUrls('(https://example.com/a)').urls,
          ['https://example.com/a']);
      expect(extractHttpUrls('<https://example.com/a>').urls,
          ['https://example.com/a']);
      expect(extractHttpUrls('"https://example.com/a", rồi sao?').urls,
          ['https://example.com/a']);
      expect(extractHttpUrls('https://example.com/a!?').urls,
          ['https://example.com/a!?']);
    });

    test('ngoặc đóng thuộc về URL được giữ lại', () {
      expect(
        extractHttpUrls('https://en.wikipedia.org/wiki/Foo_(bar)').urls,
        ['https://en.wikipedia.org/wiki/Foo_(bar)'],
      );
      expect(
        extractHttpUrls('(xem https://en.wikipedia.org/wiki/Foo_(bar))').urls,
        ['https://en.wikipedia.org/wiki/Foo_(bar)'],
      );
    });

    test('xuống dòng: tách thành nhiều URL, giữ thứ tự, bỏ trùng', () {
      final r = extractHttpUrls(
        'https://a.example.com/x\nhttps://b.example.com/y\r\nhttps://a.example.com/x\n',
      );
      expect(r.urls, ['https://a.example.com/x', 'https://b.example.com/y']);
    });

    test('tiêu đề cộng URL (kiểu chia sẻ từ trình duyệt)', () {
      final r = extractHttpUrls('Trang chủ Ví dụ\nhttps://example.com/\n');
      expect(r.urls, ['https://example.com/']);
    });

    test('scheme không phân biệt hoa thường, nội dung URL không bị sửa', () {
      expect(extractHttpUrls('HTTPS://EXAMPLE.COM/Path?Q=1').urls,
          ['HTTPS://EXAMPLE.COM/Path?Q=1']);
    });

    test('dính liền sau dấu hai chấm vẫn nhận', () {
      expect(extractHttpUrls('Xem:https://example.com/x').urls,
          ['https://example.com/x']);
    });

    test('URL lỗi về nội dung vẫn được chuyển nguyên vẹn (engine báo lỗi sau)',
        () {
      expect(extractHttpUrls('https://example.com:99999/').urls,
          ['https://example.com:99999/']);
    });

    test('ký tự điều khiển cắt URL tại chỗ đó', () {
      expect(extractHttpUrls('https://example.com/a\u0000b').urls,
          ['https://example.com/a']);
    });

    test('URL chứa ký tự ngoài BMP được giữ nguyên', () {
      expect(extractHttpUrls('https://example.com/\u{1F642}').urls,
          ['https://example.com/\u{1F642}']);
    });
  });

  group('không phải URL http(s)', () {
    test('tên miền trần và URL thiếu scheme không được tự coi là URL', () {
      expect(extractHttpUrls('example.com').urls, isEmpty);
      expect(extractHttpUrls('www.example.com/path').urls, isEmpty);
      expect(extractHttpUrls('//example.com/path').urls, isEmpty);
    });

    test('scheme khác bị bỏ qua và được đếm', () {
      final r = extractHttpUrls('ftp://example.com/file');
      expect(r.urls, isEmpty);
      expect(r.unsupportedSchemeCount, 1);
    });

    test('javascript: và mailto: không phải URL', () {
      expect(extractHttpUrls('javascript:alert(1)').urls, isEmpty);
      expect(extractHttpUrls('mailto:a@example.com').urls, isEmpty);
    });

    test('lẫn ftp và https: chỉ nhận https', () {
      final r = extractHttpUrls('ftp://a.com https://b.com/');
      expect(r.urls, ['https://b.com/']);
      expect(r.unsupportedSchemeCount, 1);
    });

    test('scheme gắn liền chữ khác (nohttps://) không được nhận', () {
      final r = extractHttpUrls('nohttps://example.com');
      expect(r.urls, isEmpty);
      expect(r.unsupportedSchemeCount, 1);
    });

    test('chỉ có scheme, không có host', () {
      expect(extractHttpUrls('https://').urls, isEmpty);
      expect(extractHttpUrls('https:///x').urls, isEmpty);
    });

    test('scheme nằm bên trong query của URL http(s) không bị đếm riêng', () {
      final r = extractHttpUrls('https://example.com/r?u=ftp://b.com');
      expect(r.urls, ['https://example.com/r?u=ftp://b.com']);
      expect(r.unsupportedSchemeCount, 0);
    });
  });

  group('nhiều URL trong một nội dung chia sẻ', () {
    test('hai URL dính liền bằng dấu phẩy (ca lỗi từ emulator)', () {
      final r = extractHttpUrls(
          'https://example.com/one,https://phish.example.org/two');
      expect(r.urls, [
        'https://example.com/one',
        'https://phish.example.org/two',
      ]);
      // Không bao giờ ghép hai URL thành một chuỗi.
      expect(r.urls.any((u) => u.contains(',')), isFalse);
    });

    test('dấu phẩy kèm khoảng trắng', () {
      expect(
        extractHttpUrls('https://a.example.com/x, https://b.example.com/y').urls,
        ['https://a.example.com/x', 'https://b.example.com/y'],
      );
    });

    test('dấu chấm phẩy, gạch đứng và dấu phẩy toàn chiều rộng', () {
      expect(
        extractHttpUrls('https://a.example.com/x;https://b.example.com/y').urls,
        ['https://a.example.com/x', 'https://b.example.com/y'],
      );
      expect(
        extractHttpUrls('https://a.example.com/x|https://b.example.com/y').urls,
        ['https://a.example.com/x', 'https://b.example.com/y'],
      );
      expect(
        extractHttpUrls('https://a.example.com/x\uFF0Chttps://b.example.com/y')
            .urls,
        ['https://a.example.com/x', 'https://b.example.com/y'],
      );
    });

    test('ba URL phân cách bằng dấu phẩy', () {
      expect(
        extractHttpUrls('https://a.com/1,https://b.com/2,https://c.com/3').urls,
        ['https://a.com/1', 'https://b.com/2', 'https://c.com/3'],
      );
    });

    test('hai URL phân cách bằng khoảng trắng', () {
      expect(
        extractHttpUrls('https://a.example.com/x https://b.example.com/y').urls,
        ['https://a.example.com/x', 'https://b.example.com/y'],
      );
    });

    test('hai URL phân cách bằng văn bản', () {
      expect(
        extractHttpUrls('Xem https://a.example.com/x và https://b.example.com/y nhé')
            .urls,
        ['https://a.example.com/x', 'https://b.example.com/y'],
      );
    });

    test('hai URL trong ngoặc, dính liền', () {
      expect(
        extractHttpUrls('(https://a.com/x,https://b.com/y)').urls,
        ['https://a.com/x', 'https://b.com/y'],
      );
    });

    test('dấu phẩy nằm trong path không bị tách', () {
      expect(extractHttpUrls('https://example.com/a,b').urls,
          ['https://example.com/a,b']);
      expect(
        extractHttpUrls('https://example.com/one,phish.example.org/two').urls,
        ['https://example.com/one,phish.example.org/two'],
      );
    });

    test('URL nằm trong tham số của URL khác không bị tách', () {
      expect(
        extractHttpUrls('https://example.com/r?u=https://b.com/x').urls,
        ['https://example.com/r?u=https://b.com/x'],
      );
    });

    test('giữ dấu phẩy của URL được chia sẻ nguyên văn', () {
      expect(extractHttpUrls('https://example.com/one,').urls,
          ['https://example.com/one,']);
    });
  });

  group('URL trùng lặp', () {
    test('trùng khi dính liền bằng dấu phẩy: chỉ giữ một', () {
      expect(extractHttpUrls('https://a.com/x,https://a.com/x').urls,
          ['https://a.com/x']);
    });

    test('trùng khi cách nhau bằng văn bản: chỉ giữ một, giữ thứ tự', () {
      expect(
        extractHttpUrls('https://a.com/x và lại https://b.com/y rồi https://a.com/x.')
            .urls,
        ['https://a.com/x', 'https://b.com/y'],
      );
    });
  });

  group('URL sai định dạng', () {
    test('chỉ có scheme: không có URL, được đếm là sai định dạng', () {
      final r = extractHttpUrls('https://');
      expect(r.urls, isEmpty);
      expect(r.malformedCount, 1);
    });

    test('scheme rồi khoảng trắng', () {
      final r = extractHttpUrls('https:// foo');
      expect(r.urls, isEmpty);
      expect(r.malformedCount, 1);
    });

    test('host rỗng hoặc bắt đầu bằng dấu hai chấm', () {
      for (final bad in [
        'https:///x',
        'https://?q=1',
        'https://:8080/',
        'http://@/',
      ]) {
        final r = extractHttpUrls(bad);
        expect(r.urls, isEmpty, reason: bad);
        expect(r.malformedCount, 1, reason: bad);
      }
    });

    test('một URL hợp lệ và một URL sai định dạng: chỉ giữ URL hợp lệ', () {
      var r = extractHttpUrls('https://example.com/ok https://');
      expect(r.urls, ['https://example.com/ok']);
      expect(r.malformedCount, 1);

      r = extractHttpUrls('https://example.com/ok https://:8080/');
      expect(r.urls, ['https://example.com/ok']);
      expect(r.malformedCount, 1);
    });

    test('sai định dạng dính liền với URL hợp lệ bằng dấu phẩy', () {
      var r = extractHttpUrls('https://,https://example.com/ok');
      expect(r.urls, ['https://example.com/ok']);
      expect(r.malformedCount, 1);

      r = extractHttpUrls('https://example.com/ok,https://');
      expect(r.urls, ['https://example.com/ok']);
      expect(r.malformedCount, 1);
    });

    test('sai về nội dung (cổng 99999) vẫn được trả về để engine báo lỗi', () {
      final r =
          extractHttpUrls('https://example.com/ok https://example.com:99999/');
      expect(r.urls, ['https://example.com/ok', 'https://example.com:99999/']);
      expect(r.malformedCount, 0);
    });

    test('scheme khác http dính liền bằng dấu phẩy: chỉ nhận https', () {
      var r = extractHttpUrls('https://a.com/x,ftp://b.com/y');
      expect(r.urls, ['https://a.com/x']);
      expect(r.unsupportedSchemeCount, 1);

      r = extractHttpUrls('ftp://a.com,https://b.com/');
      expect(r.urls, ['https://b.com/']);
      expect(r.unsupportedSchemeCount, 1);
    });

    test('URL quá dài dính liền với URL hợp lệ: chỉ giữ URL hợp lệ', () {
      final tooLong = _prefix + 'a' * maxSharedUrlCodePoints;
      final r = extractHttpUrls('$tooLong,https://ok.example.com/');
      expect(r.urls, ['https://ok.example.com/']);
      expect(r.tooLongCount, 1);
    });
  });

  group('giới hạn $maxSharedUrlCodePoints code point', () {
    test('hằng số và cách đếm: code point, không phải đơn vị UTF-16', () {
      expect(maxSharedUrlCodePoints, 4096);
      expect('\u{1F642}'.length, 2);
      expect(urlCodePointLength('\u{1F642}'), 1);
      expect(urlCodePointLength(_prefix), 20);
    });

    test('đúng giới hạn thì chấp nhận', () {
      final url = _prefix + 'a' * (maxSharedUrlCodePoints - 20);
      expect(urlCodePointLength(url), maxSharedUrlCodePoints);
      final r = extractHttpUrls(url);
      expect(r.urls, [url]);
      expect(r.tooLongCount, 0);
    });

    test('vượt một code point thì từ chối và được đếm', () {
      final url = _prefix + 'a' * (maxSharedUrlCodePoints - 20 + 1);
      expect(urlCodePointLength(url), maxSharedUrlCodePoints + 1);
      final r = extractHttpUrls(url);
      expect(r.urls, isEmpty);
      expect(r.tooLongCount, 1);
    });

    test('dấu câu ngay sau URL đúng giới hạn không làm URL bị loại', () {
      final url = _prefix + 'a' * (maxSharedUrlCodePoints - 20);
      expect(extractHttpUrls('Xem $url.').urls, [url]);
      expect(extractHttpUrls('$url.').tooLongCount, 1);
      expect(extractHttpUrls('($url)').urls, [url]);
    });

    test('ký tự ngoài BMP: đúng 4096 code point vẫn chấp nhận dù String.length lớn hơn',
        () {
      final url = _prefix + '\u{1F642}' * (maxSharedUrlCodePoints - 20);
      expect(urlCodePointLength(url), maxSharedUrlCodePoints);
      expect(url.length, greaterThan(maxSharedUrlCodePoints));
      final r = extractHttpUrls(url);
      expect(r.urls, [url]);
      expect(r.tooLongCount, 0);
    });

    test('ký tự ngoài BMP: 4097 code point bị từ chối', () {
      final url = _prefix + '\u{1F642}' * (maxSharedUrlCodePoints - 20 + 1);
      expect(urlCodePointLength(url), maxSharedUrlCodePoints + 1);
      final r = extractHttpUrls(url);
      expect(r.urls, isEmpty);
      expect(r.tooLongCount, 1);
    });

    test('chữ Việt dạng dựng sẵn và dạng tách dấu được đếm theo code point',
        () {
      // 'ă' dựng sẵn là 1 code point; 'a' + U+0306 là 2 code point.
      final composed = _prefix + '\u0103' * (maxSharedUrlCodePoints - 20);
      expect(extractHttpUrls(composed).urls, [composed]);

      final decomposedOk =
          _prefix + 'a\u0306' * ((maxSharedUrlCodePoints - 20) ~/ 2);
      expect(urlCodePointLength(decomposedOk), maxSharedUrlCodePoints);
      expect(extractHttpUrls(decomposedOk).urls, [decomposedOk]);

      final decomposedTooLong =
          _prefix + 'a\u0306' * ((maxSharedUrlCodePoints - 20) ~/ 2 + 1);
      expect(urlCodePointLength(decomposedTooLong),
          greaterThan(maxSharedUrlCodePoints));
      final r = extractHttpUrls(decomposedTooLong);
      expect(r.urls, isEmpty);
      expect(r.tooLongCount, 1);
    });

    test('một URL hợp lệ và một URL quá dài: chỉ giữ URL hợp lệ', () {
      final tooLong = _prefix + 'a' * maxSharedUrlCodePoints;
      final r = extractHttpUrls('https://ok.example.com/ $tooLong');
      expect(r.urls, ['https://ok.example.com/']);
      expect(r.tooLongCount, 1);
    });
  });
}
