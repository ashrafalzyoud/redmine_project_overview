(() => {
  const box = document.getElementById('po-status-groups');
  if (!box) return;
  const validate = () => {
    const seen = new Map();
    box.querySelectorAll('input[type=text]').forEach(input => {
      input.setCustomValidity('');
      const ids = input.value.split(/[,\s]+/).map(Number).filter(id => id > 0);
      for (const id of new Set(ids)) {
        if (seen.has(id)) input.setCustomValidity(box.dataset.error + ' #' + id);
        seen.set(id, input);
      }
    });
  };
  box.addEventListener('input', validate);
  validate();
})();
