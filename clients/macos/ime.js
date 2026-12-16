(() => {
    let active=null, last, resizeTimer;
    window.positionCandidate=(x,y)=>{
        const host=document.getElementById('overlayInput');
        if(!active || !host || document.activeElement!==host) return;
        const box=host.getBoundingClientRect(), line=22;
        const left=x-box.left, top=y-line-4-box.top;
        if(left<0 || left>=box.width || top<0 || top+line>box.height) return;
        last={x,bottom:innerHeight-y};
        Object.assign(host.style,{boxSizing:'border-box',fontSize:'14px',
            lineHeight:line+'px',padding:top+'px 0 '+(box.height-top-line)+'px '+left+'px'});
    };
    function update(e) {
        if(e.type==='pointerup') active=e.target.id==='overlayInput' &&
            e.clientX>300 && e.clientY>innerHeight-300 && e.clientY<innerHeight-46;
        if(active || (active===null && e.target.id==='overlayInput')) {
            active=true;
            window.webkit.messageHandlers.cursor.postMessage(true);
        }
    }
    for(const name of ['pointerup','keyup','compositionupdate','compositionend'])
        document.addEventListener(name,update,true);
    window.addEventListener('resize',e=>{
        if(!active) return;
        // Keep the same line relative to the bottom until the remote layout settles.
        if(last) window.positionCandidate(last.x,innerHeight-last.bottom);
        clearTimeout(resizeTimer);
        resizeTimer=setTimeout(()=>window.webkit.messageHandlers.cursor.postMessage('resize'),180);
    });
})();
