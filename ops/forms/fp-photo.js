/* fp-photo.js - a photo from the camera (or a file) made small enough for the database. Browser only.
 *   FpPhoto.shrink(file, { maxEdge: 640, maxKB: 40 }) -> Promise<"data:image/jpeg;base64,...">
 * The longest side is brought down to maxEdge, then the JPEG quality (and if needed the size) is lowered until the picture fits in maxKB.
 * Photos are not saved inside the form's entry: the page saves each one as its own entry in the stream "form:<id>:photo" and the form's entry holds only
 * that entry's id, so terminals filling the form in never download photos; only a page that shows them does. */
(function (root) {
  'use strict';
  function load(file) {
    return new Promise(function (ok, bad) {
      var url = URL.createObjectURL(file), img = new Image();
      img.onload = function () { URL.revokeObjectURL(url); ok(img); }; img.onerror = function () { URL.revokeObjectURL(url); bad(new Error('That file is not a picture.')); }; img.src = url;
    });
  }
  async function shrink(file, o) {
    o = o || {}; var maxKB = o.maxKB || 40, edge = o.maxEdge || 640, img = await load(file), w = img.naturalWidth || img.width, h = img.naturalHeight || img.height;
    for (var attempt = 0; attempt < 6; attempt++) {
      var k = Math.min(1, edge / Math.max(w, h)), c = document.createElement('canvas'); c.width = Math.max(1, Math.round(w * k)); c.height = Math.max(1, Math.round(h * k));
      var g = c.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, c.width, c.height); g.drawImage(img, 0, 0, c.width, c.height);
      for (var q = 0.7; q >= 0.3; q -= 0.1) { var url = c.toDataURL('image/jpeg', q); if (kb(url) <= maxKB) return url; }
      edge = Math.round(edge * 0.75);
    }
    throw new Error('The picture could not be made small enough.');
  }
  function kb(dataUrl) { return Math.ceil((dataUrl.length - dataUrl.indexOf(',') - 1) * 0.75 / 1024); }
  root.FpPhoto = { shrink: shrink, kb: kb };
})(typeof window !== 'undefined' ? window : globalThis);
