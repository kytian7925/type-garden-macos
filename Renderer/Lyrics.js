  lyricsForMusic(music) {
    const yaml = music.timedLyrics;
    if (!yaml || !window.jsyaml) return music.lines || [];
    if (this.lyricsSource !== yaml) {
      this.lyricsSource = yaml;
      this.lyricsParsed = null;
      try {
        const document = window.jsyaml.load(yaml, {schema:window.jsyaml.JSON_SCHEMA});
        const lines = Array.isArray(document?.lines) ? document.lines : [];
        const isTime = value => Number.isFinite(value) && value >= 0;
        const parsed = lines.filter(line => isTime(line?.start_ms) && typeof line.text === 'string').map(line => ({
          time: line.start_ms/1000,
          end: isTime(line.end_ms) && line.end_ms >= line.start_ms ? line.end_ms/1000 : null,
          text: line.text,
          words: Array.isArray(line.words) ? line.words.filter(word => isTime(word?.start_ms) && typeof word.text === 'string').map(word => ({
            time:word.start_ms/1000, text:word.text,
            end:isTime(word.end_ms) && word.end_ms >= word.start_ms ? word.end_ms/1000 : null
          })).sort((a,b) => a.time-b.time) : []
        })).sort((a,b) => a.time-b.time);
        if (parsed.length) this.lyricsParsed = parsed;
      } catch { /* Records with invalid YAML keep their synchronized LRC lines. */ }
    }
    return this.lyricsParsed || music.lines || [];
  }

  activeMusicLine(lines, seconds) {
    let lo=0, hi=lines.length;
    while (lo<hi) {
      const mid=(lo+hi)>>1;
      if (lines[mid].time <= seconds) lo=mid+1;
      else hi=mid;
    }
    for (let index=lo-1;index>=0;index--) {
      const line=lines[index];
      const end=line.end ?? (lines[index+1]?.time ?? Infinity);
      if (seconds<end) return line;
    }
    return null;
  }

  drawMusicLyrics(g, music) {
    const elapsed = music.playing ? Math.max(0, (Date.now()-music.stamp)/1000) : 0;
    const seconds = music.position + elapsed + (Number(music.offset) || 0);
    const current = this.activeMusicLine(this.lyricsForMusic(music), seconds);
    const H=this.H, W=this.W, fontSize=Math.max(15, Math.min(25,H*0.027));
    const ease = current ? 1-Math.pow(1-Math.min(1, Math.max(0, (seconds-current.time)/0.19)),3) : 1;
    g.save();
    g.textAlign='center'; g.textBaseline='middle'; g.fillStyle=this.pal().C.text;
    g.font=`700 ${fontSize}px ${this.F}`;
    if (current?.text) {
      const y=H*0.825+4*(1-ease);
      const words=current.words || [];
      const joined=words.map(word=>word.text).join('');
      if (words.length && joined.trim()===current.text.trim()) {
        const width=g.measureText(joined).width;
        const scale=Math.min(1,W*.78/Math.max(1,width));
        g.save(); g.translate(W/2,y); g.scale(scale,1);
        g.globalAlpha=0.61+0.22*ease;
        g.fillText(joined,0,0);
        let before='';
        for (const [index,word] of words.entries()) {
          const end=word.end ?? words[index+1]?.time ?? current.end ?? (word.time+0.5);
          if (seconds>=word.time && seconds<end) {
            const left=g.measureText(before).width-width/2;
            const right=g.measureText(before+word.text).width-width/2;
            g.beginPath(); g.rect(left,-fontSize*1.5,Math.max(0,right-left),fontSize*3); g.clip();
            g.globalAlpha=1; g.fillText(joined,0,0);
            break;
          }
          before+=word.text;
        }
        g.restore();
      } else {
        // LRC only specifies when the line starts; highlight the line as a whole.
        g.globalAlpha=0.72+0.28*ease;
        g.fillText(current.text,W/2,y,W*.78);
      }
    }
    g.globalAlpha=0.48;
    g.font=`400 ${Math.max(10, Math.min(12,H*0.013))}px 'DM Mono', sans-serif`;
    g.fillText(music.title+'  ·  '+music.artist,W/2,H*.88,W*.76);
    g.restore();
  }
