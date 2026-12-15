document.querySelectorAll('[data-med-open]').forEach(button => {
  button.addEventListener('click', () => {
    const dialog = document.getElementById(button.dataset.medOpen);
    if (!dialog || dialog.open) return;
    dialog.addEventListener('close', () => button.focus(), {once:true});
    dialog.showModal();
  });
});
