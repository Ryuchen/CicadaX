(async () => {
  // The parent supplies the diagram in a URL fragment, never in a server request.
  const sendRatio = value => parent.postMessage(value, 'http://127.0.0.1:8417');
  try {
    const source = decodeURIComponent(location.hash.slice(1));
    mermaid.initialize({
      startOnLoad: false, securityLevel: 'strict', suppressErrorRendering: true,
      maxTextSize: 50000, theme: 'neutral', htmlLabels: false,
      fontFamily: 'MiSans, system-ui, sans-serif'
    });
    const { svg } = await mermaid.render('study-diagram', source);
    const root = new DOMParser().parseFromString(svg, 'image/svg+xml').documentElement;
    if (root.localName !== 'svg') throw new Error('Invalid diagram');
    document.querySelector('main').replaceChildren(document.importNode(root, true));
    const box = document.querySelector('main > svg').viewBox.baseVal;
    sendRatio(box.width / box.height);
  } catch {
    sendRatio(0);
  }
})();
