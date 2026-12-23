// 讓同一份畫面（web/index.html）在 iPhone 上使用 app 的存檔、語音和檔案功能
(function () {
  var post = function (m) { window.webkit.messageHandlers.app.postMessage(m); };
  // prompt 會等 app 回答才繼續，所以能確定有沒有存成功
  var ask = function (what, s) { return window.prompt('fishcode:' + what, s || ''); };
  window.Native = {
    load: function () { return ask('load') || ''; },
    save: function (s) { return ask('save', s) === 'ok:' + s.length; },
    keepBad: function () { ask('keepBad'); },
    ready: function () { post({ act: 'ready' }); },
    exportFile: function (name, mime, text) { post({ act: 'export', name: name, text: text }); },
    importFile: function () { post({ act: 'import' }); },
    voice: function () {
      var w = [];
      try { // 給語音辨識參考的名稱，最多 100 個
        w = Array.from(new Set(rows.filter(function (r) { return r.t === 'fish'; })
          .map(function (r) { return main(r).replace(/[（(].*?[)）]/g, ''); }))).filter(Boolean).slice(0, 100);
      } catch (e) {}
      post({ act: 'voice', words: w });
    }
  };
  // 畫面主題改變時，狀態列、鍵盤和選檔畫面一起跟著變
  var tell = function () { post({ act: 'theme', theme: document.documentElement.dataset.theme || '' }); };
  document.addEventListener('DOMContentLoaded', function () {
    tell();
    new MutationObserver(tell).observe(document.documentElement, { attributes: true, attributeFilter: ['data-theme'] });
  });
})();
