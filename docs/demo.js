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
