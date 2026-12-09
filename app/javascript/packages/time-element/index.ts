import { replaceVariables } from '@18f/identity-i18n';

const snakeCase = (string: string): string =>
  string.replace(/[a-z][A-Z]/g, (match) => `${match[0]}_${match[1].toLowerCase()}`);

const mapKeys = (object: object, predicate: (key: string) => string) =>
  Object.fromEntries(Object.entries(object).map(([key, value]) => [predicate(key), value]));

export class TimeElement extends HTMLElement {
  #format: string;

  #timestamp: string;

  connectedCallback() {
    this.#format = this.dataset.format as string;
    this.#timestamp = this.dataset.timestamp as string;

    this.setTime();
  }

  get date() {
    return new Date(this.#timestamp);
  }

  get locale() {
    return this.ownerDocument.documentElement.lang || undefined;
  }

  get formatter() {
    const is12Hour = this.#format.includes('%{day_period}');

    return new Intl.DateTimeFormat(this.locale, {
      month: 'long',
      day: 'numeric',
      year: 'numeric',
      hour: 'numeric',
      minute: 'numeric',
      hour12: is12Hour,
    });
  }

  // Keeps the time (e.g. "2:54 PM", "14 h 54") from wrapping across lines.
  get format() {
    const start = this.#format.indexOf('%{hour}');
    const end = Math.max(
      ...['%{minute}', '%{day_period}'].map((token) => {
        const index = this.#format.indexOf(token);
        return index === -1 ? -1 : index + token.length;
      }),
    );
    if (start === -1 || end <= start) {
      return this.#format;
    }

    const time = this.#format.slice(start, end).replace(/ /g, '\u00A0');
    return this.#format.slice(0, start) + time + this.#format.slice(end);
  }

  setTime() {
    const { formatter } = this;
    const parts = Object.fromEntries(
      formatter.formatToParts(this.date).map((part) => [part.type, part.value]),
    ) as Partial<Record<Intl.DateTimeFormatPartTypes, string>>;

    this.textContent = replaceVariables(
      this.format,
      mapKeys({ dayPeriod: '', ...parts }, snakeCase),
    );
  }
}

declare global {
  interface HTMLElementTagNameMap {
    'lg-time': TimeElement;
  }
}
