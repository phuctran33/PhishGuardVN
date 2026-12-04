// Adapt the handed-over browser harness's /tmp prefix on Windows, without editing it.
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const original = fs.mkdtempSync;
fs.mkdtempSync = function(prefix, ...rest) {
  return original.call(fs, prefix.startsWith('/tmp/') ? path.join(os.tmpdir(), path.basename(prefix)) : prefix, ...rest);
};
