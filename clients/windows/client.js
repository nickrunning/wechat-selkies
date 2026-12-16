if (window === top)
{
    Object.defineProperty(window, 'devicePixelRatio', {get : () => 1});
    document.addEventListener('DOMContentLoaded', () => {
        const css = document.createElement('style');
        css.textContent = '.toggle-handle,aside.sidebar{display:none!important;pointer-events:none!important}';
        document.head.append(css);
    });
    for (const name of ['dragover', 'drop'])
        window.addEventListener(name, e => {
            if (!e.dataTransfer.types.includes('Files'))
                return;
            e.preventDefault();
            e.stopImmediatePropagation();
            if (name === 'drop')
                chrome.webview.postMessageWithAdditionalObjects('drop,' + e.clientX + ',' + e.clientY,
                                                                Array.from(e.dataTransfer.files));
        }, true);
    let start;
    window.addEventListener(
        'pointerdown', e => { start = e.button === 0 && e.clientX > 300 ? [ e.clientX, e.clientY ] : null; }, true);
    window.addEventListener('pointerup', () => start = null, true);
    window.addEventListener('pointermove', e => {
        if (start && e.buttons === 1 && Math.hypot(e.clientX - start[0], e.clientY - start[1]) > 8)
        {
            start = null;
            chrome.webview.postMessage('drag');
        }
    }, true);
    let tracking = true;
    window.placeCaret = (x, y) => {
        const host = document.querySelector('#overlayInput');
        if (!tracking || !host || document.activeElement !== host)
            return;
        const box = host.getBoundingClientRect(), left = x - box.left, t = y - 42 - box.top;
        if (t >= 0 && left >= 0)
            Object.assign(host.style, {
                boxSizing : 'border-box',
                fontSize : '14px',
                lineHeight : '22px',
                padding : t + 'px 0 ' + Math.max(0, box.height - t - 22) + 'px ' + left + 'px'
            });
    };
    for (const event of ['resize', 'compositionend', 'keyup', 'pointerup'])
        window.addEventListener(event, e => {
            if (event === 'pointerup')
                tracking = e.clientX >= 300 && e.clientY >= innerHeight - 300;
            if (tracking)
                chrome.webview.postMessage('caret');
        }, true);
}
window.addEventListener('keydown', e => {
    if (e.ctrlKey && !e.altKey && !e.shiftKey && [ 'KeyR', 'Comma' ].includes(e.code))
    {
        e.preventDefault();
        e.stopImmediatePropagation();
        chrome.webview.postMessage(e.code === 'KeyR' ? 'reconnect' : 'settings');
    }
}, true);
window.wakeRemote = async () => {
    const desktop = () => fetch('/api/pelorus/desktop', {cache : 'no-store'}).then(r => r.json());
    const tool = (name, args) => fetch('/api/pelorus/tool', {
                                     method : 'POST',
                                     headers : {'Content-Type' : 'application/json'},
                                     body : JSON.stringify({name, arguments : args})
                                 }).then(r => r.json());
    const d = await desktop();
    if (d.windows.length)
        return;
    const panel = d.surfaces.find(v => v.title === '面板');
    if (panel && (await tool('look', {window : panel.id})).text.includes('button "wechat"') &&
        !(await desktop()).windows.length)
        await tool('key', {keys : 'ctrl+alt+w'});
};
