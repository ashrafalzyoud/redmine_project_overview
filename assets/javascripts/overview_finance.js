(() => {
  const box = document.querySelector('[data-po-finance]');
  if (!box) return;
  const start = box.querySelector('[data-start]');
  const refresh = box.querySelector('[data-refresh]');
  if (!refresh) return;
  const save = box.querySelector('[data-save]');
  const cancel = box.querySelector('[data-cancel]');
  const notice = box.querySelector('[role=status]');
  const inputs = Array.from(box.querySelectorAll('input[data-field]'));
  function editing(active) {
    box.classList.toggle('poi-editing', active);
    start.hidden = refresh.hidden = active;
    save.hidden = cancel.hidden = !active;
    notice.textContent = '';
    inputs.forEach(input => { input.value = input.defaultValue; input.hidden = !active; });
    if (active) inputs[0]?.focus({preventScroll:true});
  }
  if (start) start.onclick = () => editing(true);
  refresh.onclick = () => {
    const changes = {};
    box.querySelectorAll('[data-refresh-id]').forEach(row => {
      changes[row.dataset.refreshId] = {version: row.dataset.version};
    });
    return submit(changes, 'refresh');
  };
  cancel.onclick = () => editing(false);
  save.onclick = async () => {
    const changes = {};
    for (const input of inputs) {
      if (!input.validity.valid) {
        input.reportValidity();
        return;
      }
      if (input.value === input.defaultValue) continue;
      const {issue,version,field} = input.dataset;
      const row = changes[issue] ||= {version, values:{}};
      row.values[field] = input.value;
    }
    if (!Object.keys(changes).length) { editing(false); return; }
    return submit(changes, 'edit');
  };
  async function submit(changes, operation) {
    refresh.disabled = save.disabled = cancel.disabled = true;
    if (start) start.disabled = true;
    inputs.forEach(input => { input.readOnly = true; });
    notice.textContent = box.dataset.saving;
    try {
      const response = await fetch(box.dataset.poFinance, {
        method: 'POST', credentials: 'same-origin',
        headers: {'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]').content},
        body: new URLSearchParams({operation, changes: JSON.stringify(changes)})
      });
      const data = await response.json();
      if (response.ok && data.saved === Object.keys(changes).length) {
        window.location.reload();
        return;
      }
      notice.textContent = data.error || box.dataset.failed;
    } catch {
      notice.textContent = box.dataset.failed;
    }
    refresh.disabled = save.disabled = cancel.disabled = false;
    if (start) start.disabled = false;
    inputs.forEach(input => { input.readOnly = false; });
  };
})();
