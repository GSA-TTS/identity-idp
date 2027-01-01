import { request } from '@18f/identity-request';

export const POLL_INTERVAL = 5000;

/**
 * Asks the server whether the phone has answered, and submits the form once it has. The server then
 * signs the person in or says why it can't.
 */
export function waitForApproval(form: HTMLFormElement) {
  async function poll() {
    let isAnswered = false;
    try {
      const response = await request(form.dataset.signInApprovalStatusUrl!, { read: false });
      isAnswered = response.ok && response.status !== 202;
    } catch {
      // The request failed. Try again at the next interval.
    }

    if (isAnswered) {
      form.submit();
    } else {
      setTimeout(poll, POLL_INTERVAL);
    }
  }

  setTimeout(poll, POLL_INTERVAL);
}

const form = document.querySelector<HTMLFormElement>('[data-sign-in-approval-status-url]');
if (form) {
  waitForApproval(form);
}
