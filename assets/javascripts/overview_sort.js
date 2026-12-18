document.querySelectorAll('.poi [data-sort]').forEach(btn => {
  btn.onclick = () => {
    const body = btn.closest('table').tBodies[0], col = Number(btn.dataset.sort);
    const dir = btn.dataset.dir === '1' ? -1 : 1;
    btn.dataset.dir = dir;
    Array.from(body.rows).sort((a,b) => dir * (col ?
      Number(a.cells[col].dataset.value) - Number(b.cells[col].dataset.value) :
      a.cells[0].textContent.localeCompare(b.cells[0].textContent)
    )).forEach(row => body.appendChild(row));
  };
});
document.querySelectorAll('.poi [data-open]').forEach(a => {
  a.onclick = () => { document.getElementById(a.dataset.open).querySelector('details').open = true; };
});
