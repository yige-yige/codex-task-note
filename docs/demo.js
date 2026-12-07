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

const count = document.querySelector('#menu-count');
const preview = document.querySelector('#preview-note');
count.addEventListener('click', () => {
  preview.hidden = !preview.hidden;
  count.setAttribute('aria-expanded', String(!preview.hidden));
});

const track = document.querySelector('.feature-track');
const tabs = [...document.querySelectorAll('[role=tab]')];
const panels = [...track.children];
const touchLayout = matchMedia('(pointer: coarse)');
function selectTab(index) {
  tabs.forEach((tab, i) => {
    const selected = i === index;
    tab.setAttribute('aria-selected', String(selected));
    tab.tabIndex = selected ? 0 : -1;
    panels[i].inert = !selected;
    panels[i].dataset.side = selected ? 'current' : i < index ? 'before' : 'after';
  });
}
function goToTab(index) {
  if (!touchLayout.matches) track.scrollLeft = panels[index].offsetLeft - panels[0].offsetLeft;
  selectTab(index);
}
tabs.forEach((tab, index) => {
  tab.addEventListener('click', () => goToTab(index));
  tab.addEventListener('keydown', event => {
    const dest = { ArrowRight: (index + 1) % tabs.length,
      ArrowLeft: (index + tabs.length - 1) % tabs.length,
      Home: 0, End: tabs.length - 1 }[event.key];
    if (dest === undefined) return;
    event.preventDefault();
    goToTab(dest);
    tabs[dest].focus({preventScroll:true});
  });
});
track.addEventListener('scroll', () => {
  if (touchLayout.matches) return;
  const index = Math.round(track.scrollLeft / track.clientWidth);
  selectTab(Math.max(0, Math.min(index, tabs.length - 1)));
}, {passive:true});
selectTab(0);

const bookmark = document.querySelector('#bookmark');
const group = document.querySelector('#parked-group');
bookmark.addEventListener('click', () => {
  document.querySelector('#bookmark-example').hidden = true;
  document.querySelector('#parked-example').hidden = false;
  group.focus({preventScroll:true});
});
group.addEventListener('click', () => {
  const task = document.querySelector('#parked-task');
  task.hidden = !task.hidden;
  group.setAttribute('aria-expanded', String(!task.hidden));
});

// On touchscreens let the browser own vertical panning, including over buttons.
let gesture;
let suppressClick = false;
track.addEventListener('pointerdown', event => {
  suppressClick = false;
  if (event.pointerType === 'touch' && event.isPrimary && touchLayout.matches) {
    gesture = {x: event.clientX, y: event.clientY, id: event.pointerId};
  }
});
track.addEventListener('pointercancel', () => { gesture = undefined; });
track.addEventListener('pointerup', event => {
  if (gesture?.id !== event.pointerId) return;
  const dx = event.clientX - gesture.x;
  const dy = event.clientY - gesture.y;
  gesture = undefined;
  if (Math.abs(dx) < 40 || Math.abs(dx) <= Math.abs(dy)) return;
  suppressClick = true;
  const current = tabs.findIndex(tab => tab.getAttribute('aria-selected') === 'true');
  goToTab(Math.max(0, Math.min(current - Math.sign(dx), tabs.length - 1)));
});
track.addEventListener('click', event => {
  if (!suppressClick || event.detail === 0) return;
  event.preventDefault();
  event.stopPropagation();
  suppressClick = false;
}, true);
