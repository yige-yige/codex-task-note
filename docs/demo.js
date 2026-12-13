// Lucian UX/UI Prompt #416 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#416
const byId = (id) => document.getElementById(id);
const note = byId('note');
const count = byId('count');
const tablist = document.querySelector('[role=tablist]');
const thumb = tablist.querySelector('.u416-th');
const tabs = Array.from(tablist.querySelectorAll('[role=tab]'));
const panels = tabs.map((tab) => byId(tab.getAttribute('aria-controls')));
const scenes = tabs.map((tab) => byId(tab.dataset.scene));
const bookmark = document.querySelector('.save');
const parked = document.querySelector('.parked');
const review = document.querySelector('.fold');
let current = 0;

function disclose(button, target, open) {
  target.hidden = !open;
  button.setAttribute('aria-expanded', String(open));
}

count.addEventListener('click', () => disclose(count, note, note.hidden));

// Bookmarking moves one item without changing the pending count.
bookmark.addEventListener('click', () => {
  byId('unread-paper').hidden = true;
  parked.hidden = false;
  parked.focus({ preventScroll: true });
});
parked.addEventListener('click', () => {
  const target = byId('next-step');
  disclose(parked, target, target.hidden);
});

function expandReview(open) {
  disclose(review, byId('topics'), open);
  review.querySelector('.summary').hidden = open;
  review.querySelector('.arrow').textContent = open ? '⌃' : '⌄';
}
review.addEventListener('click', () => {
  review.querySelector('.unread')?.remove();
  expandReview(byId('topics').hidden);
});

function showScene(index) {
  disclose(count, note, true);
  scenes.forEach((scene, i) => {
    scene.hidden = i !== index;
  });
  const { time, count: pending } = scenes[index].dataset;
  byId('clock').textContent = time;
  count.textContent = pending + ' 项待处理';
  // Replay the bookmark demo on return, but keep the review marked as read.
  byId('unread-paper').hidden = false;
  parked.hidden = true;
  disclose(parked, byId('next-step'), false);
  expandReview(false);
}

function moveThumb(tab, direction) {
  thumb.style.setProperty('--tl', direction > 0 ? '.62s' : '.38s');
  thumb.style.setProperty('--tr', direction > 0 ? '.38s' : '.62s');
  thumb.style.setProperty('--l', tab.offsetLeft + 'px');
  thumb.style.setProperty('--r', tablist.clientWidth - tab.offsetLeft - tab.offsetWidth + 'px');
}

function select(index, focus = false) {
  const tab = tabs[index];
  if (index !== current) {
    const direction = index > current ? 1 : -1;
    const prior = panels[current],
      next = panels[index];
    prior.style.setProperty('--d', -direction);
    prior.classList.remove('is-on');
    next.style.transition = 'none';
    next.style.setProperty('--d', direction);
    void next.offsetWidth;
    next.style.transition = '';
    next.classList.add('is-on');
    tabs.forEach((item, i) => {
      item.setAttribute('aria-selected', String(index === i));
      item.tabIndex = index === i ? 0 : -1;
      panels[i].inert = index !== i;
    });
    moveThumb(tab, direction);
    showScene(index);
    current = index;
  }
  if (focus) tab.focus({ preventScroll: true });
}

tabs.forEach((tab, i) => tab.addEventListener('click', () => select(i)));
tablist.addEventListener('keydown', (event) => {
  const destination = {
    ArrowRight: (current + 1) % tabs.length,
    ArrowLeft: (current + tabs.length - 1) % tabs.length,
    Home: 0,
    End: tabs.length - 1,
  }[event.key];
  if (destination === undefined) return;
  event.preventDefault();
  select(destination, true);
});
thumb.style.transition = 'none';
moveThumb(tabs[current], 1);
void thumb.offsetWidth;
thumb.style.transition = '';

// Allow copying each installation step, even if clipboard access is denied.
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
    clearStatus = setTimeout(() => {
      status.textContent = '';
    }, 3000);
  });
}
