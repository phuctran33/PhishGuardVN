// Adapt the handed-over browser harness's /tmp prefix on Windows, without editing it.
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const original = fs.mkdtempSync;
fs.mkdtempSync = function(prefix, ...rest) {
  return original.call(fs, prefix.startsWith('/tmp/') ? path.join(os.tmpdir(), path.basename(prefix)) : prefix, ...rest);
};
// Chỉ cho phép harness xóa thư mục tạm thật, không theo liên kết ra ngoài.
const remove = fs.rmSync;
fs.rmSync = function(target, options) {
  if (options && options.recursive && fs.existsSync(target)) {
    const temp = fs.realpathSync(os.tmpdir());
    const resolved = fs.realpathSync(target);
    const relative = path.relative(temp, resolved);
    if (!relative || relative.startsWith('..' + path.sep) || relative === '..' || path.isAbsolute(relative)) {
      throw new Error(`Refusing to remove directory outside temp: ${resolved}`);
    }
  }
  return remove.call(fs, target, options);
};
