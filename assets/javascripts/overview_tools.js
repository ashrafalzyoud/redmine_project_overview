(() => {
  const wrap = document.getElementById('po-wrap');
  if (!wrap) return;
  const print = wrap.querySelector('[data-po-print]');
  const save = wrap.querySelector('[data-po-save]');
  print.onclick = () => window.print();
  const field = text => {
    const value = text.replace(/\s+/g, ' ').trim();
    return '"' + (/^[=+@-]/.test(value) && !/^-?\d+(\.\d+)?%?$/.test(value) ? "'" : '') +
      value.replace(/"/g, '""') + '"';
  };
  save.onclick = () => {
    const lines = [];
    const add = values => lines.push(values.map(field).join(','));
    wrap.querySelectorAll('.po-kpi').forEach(k => add(Array.from(k.children, c => c.textContent)));
    wrap.querySelectorAll('.poi h3, .po-counts>span, .poi summary, .poi-info, .poi-grid>div, .poi-bar, .poi-items>div, tr').forEach(row => {
      if (row.matches('h3,summary,.poi-info,.po-counts>span')) add([row.textContent]);
      else if (row.matches('.poi-grid>div')) add([row.firstChild.textContent, ...Array.from(row.children, c => c.textContent)]);
      else add(Array.from(row.children, c => c.textContent));
    });
    const blob = new Blob(['\ufeff', lines.join('\r\n')], {type:'text/csv;charset=utf-8'});
    const url = URL.createObjectURL(blob);
    const anchor = document.createElement('a');
    anchor.href = url;
    anchor.download = 'overview-' + (new URLSearchParams(location.search).get('ovtab') || 'overview') + '.csv';
    anchor.click();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  };
})();

(() => {
  // Open collapsed sections when their link or anchor is used.
  const openBatches = kind => {
    document.querySelectorAll('details[data-batch]').forEach(d => {
      d.open = kind === 'all' || d.hasAttribute('data-pending');
    });
  };
  const show = id => {
    if (id === 'poi-all-batches') openBatches('all');
    else if (id === 'poi-pending') openBatches('pending');
    else {
      const target = id && document.getElementById(id);
      if (target && target.tagName === 'DETAILS') target.open = true;
    }
  };
  const fromHash = () => show(decodeURIComponent(location.hash.slice(1)));
  fromHash();
  window.addEventListener('hashchange', fromHash);
  document.querySelectorAll('[data-po-open]').forEach(a => a.addEventListener('click', () => show(a.getAttribute('href').slice(1))));
})();
