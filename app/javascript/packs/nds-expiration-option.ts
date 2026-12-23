/**
 * The refreshed in-person state ID form asks for an expiration date unless the user checks that
 * their ID has none, which swaps the date for a reason select. Each side sits in a fieldset that
 * is disabled while hidden, so only the visible one is validated and submitted.
 */
function sync(root: HTMLElement) {
  const toggle = root.querySelector<HTMLInputElement>('[data-nds-expiration-toggle]');
  const date = root.querySelector<HTMLFieldSetElement>('[data-nds-expiration-date]');
  const reason = root.querySelector<HTMLFieldSetElement>('[data-nds-expiration-reason]');
  if (!toggle || !date || !reason) {
    return;
  }

  const noDate = toggle.checked;
  date.hidden = noDate;
  date.disabled = noDate;
  reason.hidden = !noDate;
  reason.disabled = !noDate;
}

document.querySelectorAll<HTMLElement>('[data-nds-expiration]').forEach((root) => {
  root.querySelector('[data-nds-expiration-toggle]')?.addEventListener('change', () => sync(root));
});
