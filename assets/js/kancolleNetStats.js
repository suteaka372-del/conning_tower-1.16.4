// ゲームの通信の待ち時間と、画像・音などを端末に残っていたもので済ませたかを測る (測るだけで、ゲームの動きは変えない)。
// ブラウザが自分で付けている記録 (Resource Timing) を読んで、5秒分ずつまとめてアプリに送る。
// 送るのはファイルの場所 (? より後ろは除く)・時間・大きさと、同じファイルかを見分けるための数字だけ
(() => {
    if (!location.pathname.startsWith('/kcs2/') || !window.PerformanceObserver) return;

    const SLOW_ASSET_MS = 1000;
    const SEND_AFTER_MS = 5000;
    const seen = new Set();
    let batch = null;
    let timer = null;
    let lastVisibleAt = -1;

    const empty = () => ({
        type: 'net',
        api: [], // [場所, 送るまで, 返事待ち, 受け取り, 全体, 何ミリ秒前に始まったか]
        cached: 0, cachedMs: 0, cachedSlow: 0,
        got: [], // [見分ける数字, 大きさ, 時間, この画面のあいだに取ったことがあるか]
        slow: [], // [場所, 大きさ, 時間, 何ミリ秒前に始まったか]
        unknown: 0,
        skipped: 0,
    });

    const hash = (text) => {
        let h = 0x811c9dc5;
        for (let i = 0; i < text.length; i++) h = Math.imul(h ^ text.charCodeAt(i), 0x01000193);
        return h >>> 0;
    };

    const ms = (value) => Math.max(0, Math.round(value));

    const flush = () => {
        clearTimeout(timer);
        timer = null;
        const data = batch;
        batch = null;
        if (!data || !window.kcMessage) return;
        const now = performance.now();
        for (const row of data.api) row[5] = ms(now - row[5]);
        for (const row of data.slow) row[3] = ms(now - row[3]);
        kcMessage.postMessage(JSON.stringify(data));
    };

    const add = (entry) => {
        batch = batch || empty();
        // アプリが裏にある間は時間が止まったり延びたりするので、数に入れない
        if (document.visibilityState === 'hidden' || entry.startTime < lastVisibleAt) {
            batch.skipped++;
            return;
        }
        const url = new URL(entry.name, location.href);
        const size = entry.encodedBodySize || 0;
        if (url.pathname.startsWith('/kcsapi/')) {
            const asked = entry.requestStart || entry.startTime;
            const answered = entry.responseStart || entry.responseEnd;
            batch.api.push([url.pathname.slice(7), ms(asked - entry.startTime), ms(answered - asked),
                ms(entry.responseEnd - answered), ms(entry.duration), entry.startTime]);
        } else if (url.origin !== location.origin) {
            batch.unknown++; // ほかのサーバーのものは、ブラウザが大きさを教えない
        } else if (size === 0) {
            // 受け取った量が 0 = 端末に残っていたもの (サーバーに「変わっていないか」だけ聞いた場合も含む)
            batch.cached++;
            batch.cachedMs += ms(entry.duration);
            if (entry.duration >= SLOW_ASSET_MS) batch.cachedSlow++;
        } else {
            const id = hash(url.pathname + url.search);
            batch.got.push([id, size, ms(entry.duration), seen.has(id) ? 1 : 0]);
            seen.add(id);
            if (entry.duration >= SLOW_ASSET_MS) batch.slow.push([url.pathname, size, ms(entry.duration), entry.startTime]);
        }
    };

    document.addEventListener('visibilitychange', () => {
        if (document.visibilityState === 'hidden') flush();
        else lastVisibleAt = performance.now();
    });

    try {
        new PerformanceObserver((list) => {
            for (const entry of list.getEntries()) {
                try {
                    add(entry);
                } catch (_) {
                }
            }
            if (batch && !timer) timer = setTimeout(flush, SEND_AFTER_MS);
        }).observe({type: 'resource', buffered: true});
    } catch (_) {
    }
})();
