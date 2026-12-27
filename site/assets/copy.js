for (const block of document.querySelectorAll('.snippet')) {
  const code = block.querySelector('code');
  const button = document.createElement('button');
  button.type = 'button';
  button.innerHTML = `<svg class="icon" viewBox="0 0 24 24" aria-hidden="true">
    <rect x="8" y="8" width="13" height="13" rx="2"/>
    <path d="M15 5V4a2 2 0 0 0-2-2H4a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h1"/>
  </svg><span aria-live="polite">复制</span>`;
  const label = button.querySelector('span');
  let reset;
  button.addEventListener('click', async () => {
    try {
      await navigator.clipboard.writeText(code.textContent);
      label.textContent = '已复制';
    } catch {
      const range = document.createRange();
      range.selectNodeContents(code);
      const selection = window.getSelection();
      selection.removeAllRanges();
      selection.addRange(range);
      label.textContent = '请手动复制';
    }
    clearTimeout(reset);
    reset = setTimeout(() => { label.textContent = '复制'; }, 3000);
  });
  block.querySelector('.code-head').append(button);
}
