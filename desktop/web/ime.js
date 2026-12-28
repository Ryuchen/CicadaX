// Run before Flutter's capture listener. Keep the browser's default editing action.
window.addEventListener('keydown', (event) => {
  if (event.key !== 'Enter' && event.code !== 'Enter' && event.code !== 'NumpadEnter') return;
  const field = event.composedPath()[0];
  const composing = (event.isComposing || event.keyCode === 229) &&
    field?.matches?.('input, textarea, [contenteditable="true"]');
  const lineBreak = event.shiftKey && !event.ctrlKey && !event.metaKey &&
    !event.altKey && field instanceof HTMLTextAreaElement;
  if (composing || lineBreak) event.stopImmediatePropagation();
}, true);
