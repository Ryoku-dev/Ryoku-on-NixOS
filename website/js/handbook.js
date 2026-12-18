document.body.classList.add('has-js');

const topicToggle = document.querySelector('.handbook-nav-toggle');
topicToggle?.addEventListener('click', () => {
  const side = topicToggle.closest('.handbook-sidebar');
  const open = side.classList.toggle('is-open');
  topicToggle.setAttribute('aria-expanded', String(open));
  topicToggle.textContent = open ? 'Hide topics −' : 'Browse topics +';
});

const searchBase = new URL('../docs/', import.meta.url);
let searchData;
function loadIndex() {
  return searchData ??= fetch(new URL('search.json', searchBase)).then(response => {
    if (!response.ok) throw new Error('Handbook index unavailable');
    return response.json();
  }).catch(error => {
    searchData = undefined;
    throw error;
  });
}
const normalize = value => value.toLowerCase().normalize('NFKD').replace(/\p{Diacritic}/gu, '');
function searchTopics(entries, query) {
  const phrase = normalize(query.trim());
  const terms = phrase.split(/\s+/).filter(Boolean);
  return entries.map(entry => {
    const title = normalize(entry.title), section = normalize(entry.section), text = normalize(entry.text);
    const keywords = normalize(entry.keywords ?? '');
    const all = title + ' ' + section + ' ' + text + ' ' + keywords;
    if (!terms.every(term => all.includes(term))) return null;
    const score = terms.reduce((n, term) => n + (title.includes(term) ? 8 : 0) +
      (section.includes(term) ? 6 : 0) + (keywords.includes(term) ? 5 : 0) + (text.includes(term) ? 2 : 0), 0) +
      (title.includes(phrase) ? 16 : 0) + (section.includes(phrase) ? 12 : 0) +
      (text.includes(phrase) ? 5 : 0);
    return { entry, score };
  }).filter(Boolean).sort((a, b) => b.score - a.score);
}
function excerpt(text, query) {
  const normalized = normalize(text), term = normalize(query).split(/\s+/)[0];
  const at = normalized.indexOf(term);
  const start = at > 38 ? Math.max(0, text.lastIndexOf(' ', at - 35)) : 0;
  const end = Math.min(text.length, start + 145);
  return (start ? '…' : '') + text.slice(start, end).trim() + (end < text.length ? '…' : '');
}

document.querySelectorAll('.handbook-search').forEach(search => {
  const input = search.querySelector('.handbook-query');
  const form = search.querySelector('form');
  const results = search.querySelector('.handbook-results');
  const status = results.querySelector('.search-status');
  const list = results.querySelector('.search-results');
  let request = 0;
  function close() {
    request++;
    results.hidden = true;
  }
  async function update() {
    const query = input.value.trim();
    const id = ++request;
    if (!query) return close();
    results.hidden = false;
    status.textContent = 'Searching…';
    list.replaceChildren();
    try {
      const entries = await loadIndex();
      if (id !== request) return;
      const ranked = searchTopics(entries, query);
      const counts = new Map();
      const matches = [];
      for (const { entry } of ranked) {
        const path = entry.url.split('#')[0];
        const count = counts.get(path) ?? 0;
        if (count >= 2) continue;
        counts.set(path, count + 1);
        matches.push(entry);
        if (matches.length === 8) break;
      }
      status.textContent = matches.length ? ranked.length + ' matching section' + (ranked.length === 1 ? '' : 's') : 'No matching guides. Try another term.';
      for (const entry of matches) {
        const li = document.createElement('li');
        const link = document.createElement('a');
        const title = document.createElement('strong');
        title.textContent = entry.title;
        link.href = new URL(entry.url, searchBase);
        link.append(title);
        if (entry.section) {
          const section = document.createElement('span');
          section.className = 'result-section';
          section.textContent = entry.section;
          link.append(section);
        }
        const snippet = document.createElement('span');
        snippet.textContent = excerpt(entry.text, query);
        link.append(snippet);
        li.append(link);
        list.append(li);
      }
    } catch {
      if (id === request) status.textContent = 'Search is unavailable. Browse the topics below.';
    }
  }
  input.addEventListener('input', update);
  input.addEventListener('focus', () => {
    if (input.value.trim()) update();
    else loadIndex().catch(() => {});
  });
  form.addEventListener('submit', event => {
    event.preventDefault();
    list.querySelector('a')?.click();
  });
  search.addEventListener('keydown', event => {
    if (event.key === 'Escape') {
      input.focus();
      close();
    } else if (event.key === 'ArrowDown' && event.target === input) {
      const first = list.querySelector('a');
      if (first && !results.hidden) {
        event.preventDefault();
        first.focus();
      }
    }
  });
  document.addEventListener('pointerdown', event => {
    if (!search.contains(event.target)) close();
  });
  document.addEventListener('keydown', event => {
    if (event.key === '/' && !event.ctrlKey && !event.altKey && !event.metaKey &&
      !event.target.closest('input,textarea,select,[contenteditable]')) {
      event.preventDefault();
      input.focus();
    }
  });
});

const toc = [...document.querySelectorAll('.handbook-outline nav a')];
if (toc.length) {
  const headings = toc.map(a => document.getElementById(decodeURIComponent(a.hash.slice(1))));
  let scheduled = false;
  function active() {
    scheduled = false;
    let current = -1;
    for (let i = 0; i < headings.length; i++) {
      if (headings[i]?.getBoundingClientRect().top <= 135) current = i;
    }
    toc.forEach((a, i) => {
      if (i === current) a.setAttribute('aria-current', 'location');
      else a.removeAttribute('aria-current');
    });
  }
  window.addEventListener('scroll', () => {
    if (!scheduled) {
      scheduled = true;
      requestAnimationFrame(active);
    }
  }, { passive: true });
  active();
}
