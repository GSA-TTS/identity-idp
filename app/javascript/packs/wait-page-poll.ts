export const WAIT_PAGE_POLL_HEADER = 'X-Wait-Page-Poll';

export type Reload = () => void;

interface WaitPagePollOptions {
  /**
   * How long to wait between checks.
   */
  pollIntervalMs: number;

  /**
   * URL to check. The wait page re-requests itself, as its meta refresh used to.
   */
  url?: string;

  /**
   * Loads the page for real. Injected in tests.
   */
  reload?: Reload;
}

const DEFAULT_RELOAD: Reload = () => window.location.reload();

/**
 * Whether a poll response is the wait page again. The server answers `{ "ready": true }` when the
 * wait is over. Any other page (one without the wait page marker) also means it's time to reload.
 */
export function isStillWaiting(response: Response, body: string): boolean {
  if ((response.headers.get('Content-Type') || '').includes('application/json')) {
    try {
      return !JSON.parse(body).ready;
    } catch {
      return false;
    }
  }

  return body.includes('data-wait-page-poll');
}

/**
 * Checks in the background whether a wait page is done waiting, without reloading it. Reloading
 * every few seconds moved focus and the screen reader back to the top of the page (WCAG 2.2.1,
 * failure technique F41). While the result is pending the server answers with the same wait page
 * and nothing on the page changes. When it is ready the server answers with JSON instead, and the
 * page reloads once so the real request handles the result.
 */
export class WaitPagePoll {
  pollIntervalMs: number;

  url: string;

  reload: Reload;

  timeout?: ReturnType<typeof setTimeout>;

  constructor({
    pollIntervalMs,
    url = window.location.href,
    reload = DEFAULT_RELOAD,
  }: WaitPagePollOptions) {
    this.pollIntervalMs = pollIntervalMs;
    this.url = url;
    this.reload = reload;
  }

  start() {
    this.schedule();
  }

  stop() {
    clearTimeout(this.timeout);
  }

  schedule() {
    this.timeout = setTimeout(() => this.poll(), this.pollIntervalMs);
  }

  async poll() {
    let response: Response;
    try {
      response = await window.fetch(this.url, {
        credentials: 'same-origin',
        // Don't follow a redirect in the background. Reloading lets the browser follow it once, so
        // the destination page isn't requested twice.
        redirect: 'manual',
        headers: { [WAIT_PAGE_POLL_HEADER]: '1' },
      });
    } catch {
      // A dropped connection is retried on the next interval, as the meta refresh would have.
      this.schedule();
      return;
    }

    // The server sent the user somewhere else, such as sign in after the session timed out.
    if (response.type === 'opaqueredirect') {
      this.reload();
      return;
    }

    // On an error, load the page for real so the user sees what the server says.
    if (!response.ok) {
      this.reload();
      return;
    }

    const body = await response.text().catch(() => '');
    if (isStillWaiting(response, body)) {
      this.schedule();
    } else {
      this.reload();
    }
  }
}

export function initialize() {
  const element = document.querySelector<HTMLElement>('[data-wait-page-poll]');
  if (!element) {
    return;
  }

  const pollIntervalMs = Number(element.dataset.pollIntervalMs);
  if (!(pollIntervalMs > 0)) {
    return;
  }

  new WaitPagePoll({ pollIntervalMs }).start();
}

if (process.env.NODE_ENV !== 'test') {
  initialize();
}
