// The NDS link-sent page is a design-system modal over the scrim (Figma 84:14918). The view
// renders the dialog open so the page works without JavaScript; this reopens it as a modal so
// the DS scrim (::backdrop) shows and focus stays in the dialog. The page has nothing behind
// the dialog to return to, so it is not dismissible.
export function initialize(root: ParentNode = document) {
  const dialog = root.querySelector<HTMLDialogElement>('dialog[data-nds-link-sent-dialog]');
  if (!dialog || typeof dialog.showModal !== 'function') {
    return;
  }

  dialog.close();
  dialog.showModal();
  dialog.focus({ preventScroll: true });

  // Escape requests a close. Keep the dialog open.
  dialog.addEventListener('cancel', (event) => event.preventDefault());

  // Browsers may still close it (e.g. a repeated Escape). Show it again without the modal
  // scrim so the instructions and Continue stay on the page.
  dialog.addEventListener('close', () => {
    if (!dialog.open) {
      dialog.show();
    }
  });
}

if (process.env.NODE_ENV !== 'test') {
  initialize();
}
