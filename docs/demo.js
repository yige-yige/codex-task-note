const demo = document.querySelector('#demo');
let reset;
demo.addEventListener('click', () => {
  clearTimeout(reset);
  const image = demo.querySelector('img');
  const caption = demo.querySelector('span');
  image.src = 'media/parked.png';
  image.alt = '待推进下一步分组已收起这轮任务';
  caption.textContent = '待推进下一步 · 1';
  reset = setTimeout(() => {
    image.src = 'media/hover.png';
    image.alt = '任务行悬停后显示空心书签和结束按钮';
    caption.textContent = '播放操作演示 ▸';
  }, 2600);
});

const controls = document.querySelector('#copy-control');
for (const block of document.querySelectorAll('.command-block')) {
  block.append(controls.content.cloneNode(true));
  const button = block.querySelector('button');
  const code = block.querySelector('code');
  const status = block.querySelector('[role="status"]');
  const step = block.closest('li').querySelector('strong').textContent;
  button.setAttribute('aria-label', '复制“' + step + '”命令');
  let clearStatus;
  button.addEventListener('click', async () => {
    clearTimeout(clearStatus);
    try {
      await navigator.clipboard.writeText(code.textContent);
      status.textContent = '已复制';
    } catch {
      const range = document.createRange();
      range.selectNodeContents(code);
      const selection = window.getSelection();
      selection.removeAllRanges();
      selection.addRange(range);
      status.textContent = '已选中命令，请手动复制';
    }
    clearStatus = setTimeout(() => { status.textContent = ''; }, 3000);
  });
}

for (const control of document.querySelectorAll('.download-control')) {
  const link = control.querySelector('a');
  const toggle = control.querySelector('button');
  const card = control.querySelector('[role="tooltip"]');
  function show(open) {
    card.hidden = !open;
    toggle.setAttribute('aria-expanded', String(open));
  }
  control.addEventListener('pointerenter', event => {
    if (event.pointerType === 'mouse') show(true);
  });
  control.addEventListener('pointerleave', event => {
    if (event.pointerType === 'mouse' && !link.matches(':focus-visible')) show(false);
  });
  link.addEventListener('focus', () => {
    if (link.matches(':focus-visible')) show(true);
  });
  control.addEventListener('focusout', event => {
    if (!control.contains(event.relatedTarget)) show(false);
  });
  toggle.addEventListener('click', () => show(card.hidden));
  document.addEventListener('pointerdown', event => {
    if (!control.contains(event.target)) show(false);
  });
  document.addEventListener('keydown', event => {
    if (event.key === 'Escape') show(false);
  });
}
