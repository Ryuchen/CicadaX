(async () => {
  // The parent supplies the diagram in a URL fragment, never in a server request.
  const appOrigin = 'http://127.0.0.1:8417';
  const sendRatio = value => parent.postMessage(value, appOrigin);
  try {
    const source = decodeURIComponent(location.hash.slice(1));
    const darkMode = new URLSearchParams(location.search).get('theme') === 'dark';
    document.documentElement.dataset.theme = darkMode ? 'dark' : 'light';
    const tokens = getComputedStyle(document.documentElement);
    const color = name => tokens.getPropertyValue(name).trim();
    const background = color('--diagram-bg');
    const ink = color('--ux-ink');
    const muted = color('--ux-ink-2');
    const surface = color('--ux-surface-2');
    const raised = color('--ux-surface-3');
    const accent = color('--ux-accent');
    const fontFamily = 'MiSans, sans-serif';
    if (parent !== window) {
      const font = await new Promise(resolve => {
        function receive(event) {
          if (event.source !== parent || event.origin !== appOrigin) return;
          if (!(event.data instanceof Blob) && event.data !== 'font-unavailable') return;
          removeEventListener('message', receive);
          resolve(event.data);
        }
        addEventListener('message', receive);
        parent.postMessage('diagram-font', appOrigin);
      });
      if (font instanceof Blob) {
        const face = new FontFace('MiSans', await font.arrayBuffer());
        document.fonts.add(await face.load());
      }
    }
    mermaid.initialize({
      startOnLoad: false, securityLevel: 'strict', suppressErrorRendering: true,
      maxTextSize: 50000, theme: 'base', look: 'classic', htmlLabels: false,
      fontFamily,
      themeVariables: {
        darkMode, background, fontFamily, fontSize: '14px',
        primaryColor: raised, primaryTextColor: ink, primaryBorderColor: accent,
        secondaryColor: surface, secondaryTextColor: ink, secondaryBorderColor: muted,
        tertiaryColor: surface, tertiaryTextColor: ink, tertiaryBorderColor: muted,
        noteBkgColor: raised, noteTextColor: ink, noteBorderColor: muted,
        textColor: ink, lineColor: muted, edgeLabelBackground: surface,
        defaultLinkColor: muted, actorTextColor: ink, labelTextColor: ink,
        signalColor: muted, signalTextColor: ink
      }
    });
    const { svg } = await mermaid.render('study-diagram', source).catch(async error => {
      // An iframe can load before Flutter paints its platform view.
      if (error?.message !== 'svg element not in render tree') throw error;
      await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
      return mermaid.render('study-diagram', source);
    });
    const root = new DOMParser().parseFromString(svg, 'image/svg+xml').documentElement;
    if (root.localName !== 'svg') throw new Error('Invalid diagram');
    document.querySelector('main').replaceChildren(document.importNode(root, true));
    const box = document.querySelector('main > svg').viewBox.baseVal;
    sendRatio(box.width / box.height);
  } catch {
    sendRatio(0);
  }
})();
