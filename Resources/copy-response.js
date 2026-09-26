(() => {
  'use strict';
  const host = location.hostname.toLowerCase();
  const belongs = root => host === root || host.endsWith('.' + root);
  const visible = node => node.getClientRects().length > 0;
  const selectedText = () => {
    // Web-only tabs deliberately read only the user's current selection. In
    // particular, Gmail must never fall back to scraping the page or inbox.
    const selection = typeof window !== 'undefined' && typeof window.getSelection === 'function'
      ? window.getSelection() : (document.getSelection ? document.getSelection() : null);
    if (!selection || selection.isCollapsed || !selection.anchorNode ||
        !document.documentElement.contains(selection.anchorNode)) return '';
    return selection.toString().trim();
  };
  const clean = node => {
    const copy = node.cloneNode(true);
    copy.querySelectorAll('button,script,style,svg,[aria-hidden="true"]').forEach(el => el.remove());
    // innerText on the original preserves rendered line breaks. A detached
    // clone has no layout, so use an explicit block-aware DOM walk instead.
    const blocks = new Set(['P','DIV','SECTION','ARTICLE','LI','H1','H2','H3','H4','PRE','BLOCKQUOTE','TR']);
    function text(el) {
      if (el.nodeType === 3) return el.nodeValue;
      if (el.nodeType !== 1) return '';
      if (el.tagName === 'BR') return '\n';
      const inner = Array.from(el.childNodes, text).join('');
      return blocks.has(el.tagName) ? inner + '\n' : inner;
    }
    return text(copy).replace(/\n[ \t]+/g, '\n').replace(/\n{3,}/g, '\n\n').trim();
  };
  if (belongs('chatgpt.com')) {
    const answers = Array.from(document.querySelectorAll('[data-message-author-role="assistant"]')).filter(visible);
    const last = answers[answers.length - 1];
    return last ? clean(last.querySelector('.markdown') || last) : '';
  }
  if (belongs('perplexity.ai')) {
    // Prefer explicit answer containers. The prose fallback is confined to
    // main and excludes questions/editable areas; never copy the whole page.
    const selectors = ['[data-testid="answer"]', '[data-testid="answer-content"]',
      '[data-message-author-role="assistant"]', 'main .prose'];
    for (const selector of selectors) {
      const answers = Array.from(document.querySelectorAll(selector)).filter(el => visible(el) &&
        !el.closest('[contenteditable="true"], [data-message-author-role="user"], [data-testid="query"]'));
      const last = answers[answers.length - 1];
      if (last) { const result = clean(last); if (result) return result; }
    }
  }
  if (belongs('github.com') || belongs('duck.ai') || belongs('duckduckgo.com') ||
      belongs('mail.google.com')) return selectedText();
  return '';
})()
