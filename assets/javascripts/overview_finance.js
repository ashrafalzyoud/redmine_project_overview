(() => {
  const box = document.querySelector('[data-po-finance]');
  if (!box) return;
  const start = box.querySelector('[data-start]');
  if (!start) return;
  const save = box.querySelector('[data-save]');
  const cancel = box.querySelector('[data-cancel]');
  const notice = box.querySelector('[role=status]');
  const inputs = Array.from(box.querySelectorAll('input[data-field]'));
  function editing(active) {
    box.classList.toggle('poi-editing', active);
    start.hidden = active;
    save.hidden = cancel.hidden = !active;
    notice.textContent = '';
    inputs.forEach(input => { input.value = input.defaultValue; input.hidden = !active; });
    if (active) inputs[0]?.focus({preventScroll:true});
  }
  start.onclick = () => editing(true);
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
    save.disabled = cancel.disabled = true;
    inputs.forEach(input => { input.readOnly = true; });
    notice.textContent = box.dataset.saving;
    try {
      const response = await fetch(box.dataset.poFinance, {
        method: 'POST', credentials: 'same-origin',
        headers: {'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]').content},
        body: new URLSearchParams({changes: JSON.stringify(changes)})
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
    save.disabled = cancel.disabled = false;
    inputs.forEach(input => { input.readOnly = false; });
  };
})();
