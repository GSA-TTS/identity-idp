/**
 * Separator shown between the month, day and year segments of the single date field.
 */
const SEPARATOR = ' / ';

/**
 * Maximum length of each segment, in month, day, year order.
 */
const SEGMENT_LENGTHS = [2, 2, 4];

/**
 * A complete year-first (ISO 8601) date, such as "1986-04-28". Browsers autofill a `bday` text
 * field in this format.
 */
const YEAR_FIRST_DATE = /^\s*(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})\s*$/;

/**
 * Splits what the user typed into month, day and year segments. Pure digits fill the segments in
 * order (2, 2, then 4 digits). A typed separator (any non-digit) ends the current segment early,
 * so "4/28/1986" reads as month 4, day 28, year 1986. A complete year-first date, as browsers
 * autofill it ("1986-04-28"), reads as month 04, day 28, year 1986.
 */
export function parseDateSegments(value: string): string[] {
  const yearFirst = YEAR_FIRST_DATE.exec(value);
  if (yearFirst) {
    const [, year, month, day] = yearFirst;
    return [month, day, year];
  }

  const segments: string[] = [];
  value.split(/\D+/).forEach((group) => {
    let digits = group;
    while (digits && segments.length < SEGMENT_LENGTHS.length) {
      const length = SEGMENT_LENGTHS[segments.length];
      segments.push(digits.slice(0, length));
      digits = digits.slice(length);
    }
  });

  return segments;
}

/**
 * Formats month, day and year segments for display, e.g. "04 / 28 / 1986".
 */
export function formatDateSegments(segments: string[], { complete = false } = {}): string {
  const [month = '', day = '', year = ''] = segments;
  const pad = (segment: string) => (complete && segment.length === 1 ? `0${segment}` : segment);
  return [pad(month), pad(day), year].filter(Boolean).join(SEPARATOR);
}

/**
 * Whether an input event comes from typing or deleting, rather than autofill or a paste.
 */
function isEditing({ inputType = '' }: InputEvent): boolean {
  return (
    inputType === 'insertText' ||
    inputType === 'insertCompositionText' ||
    inputType.startsWith('delete')
  );
}

/**
 * Progressive enhancement for an NDS memorable date: shows one "MM / DD / YYYY" text
 * field in place of the three month, day and year fields, and keeps those fields (still in the
 * form, so the same params submit) in sync with it. The `<lg-memorable-date>` element keeps
 * validating the three fields; its message moves to the single field, which reports it in its own
 * NDS error region like any other NDS input.
 */
export class SingleFieldDateElement extends HTMLElement {
  get memorableDate(): (HTMLElement & { validate?: () => void }) | null {
    return this.querySelector('lg-memorable-date');
  }

  get singleField(): HTMLElement | null {
    return this.querySelector('[data-nds-date-single]');
  }

  get singleInput(): HTMLInputElement | null {
    return this.singleField?.querySelector('input') ?? null;
  }

  get partInputs(): HTMLInputElement[] {
    return ['month', 'day', 'year']
      .map((part) => this.querySelector<HTMLInputElement>(`.memorable-date__${part}`))
      .filter((input): input is HTMLInputElement => !!input);
  }

  connectedCallback() {
    const { memorableDate, singleField, singleInput, partInputs } = this;
    if (!memorableDate || !singleField || !singleInput || partInputs.length !== 3) {
      return;
    }

    // Show the single field where the three fields were, with the hint between its label and the
    // field, as in the other NDS inputs.
    const groupLabel = this.querySelector(':scope > .usa-label');
    const hint = this.querySelector(':scope > .usa-hint');
    const error = this.querySelector(':scope > .usa-error-message');
    groupLabel?.classList.add('display-none');
    memorableDate.classList.add('display-none');
    singleField.classList.remove('display-none');
    memorableDate.after(singleField);
    const singleLabel = singleField.querySelector(':scope > .usa-input__label');
    if (hint && singleLabel) {
      singleLabel.after(hint);
    } else if (hint) {
      singleField.after(hint);
    }
    // The single field reports errors in its own NDS error region; the three fields' shared
    // message element would only repeat them. The NDS `.usa-error-message` rule displays it as
    // flex over `display-none`, so move it into the hidden three fields (its id still resolves).
    if (error) {
      error.classList.add('display-none');
      memorableDate.append(error);
    }

    // The hidden fields stay in the form (and submit), but read-only fields are barred from
    // constraint validation, so they no longer block submission from out of view.
    partInputs.forEach((input) => {
      input.readOnly = true;
      input.tabIndex = -1;
    });

    singleInput.value = formatDateSegments(
      partInputs.map((input) => input.value),
      { complete: true },
    );
    customElements.whenDefined('lg-memorable-date').then(() => this.updateValidity());

    singleInput.addEventListener('input', (event) => this.handleInput(event as InputEvent));
    singleInput.addEventListener('blur', () => this.handleBlur());
  }

  /**
   * Copies what the user entered to the three fields. While the user types or deletes, the text in
   * the single field is left alone: rewriting it can make a screen reader repeat characters or
   * move the cursor. Text that arrives at once (autofill, paste) is formatted right away.
   */
  handleInput(event: InputEvent) {
    const { singleInput, partInputs } = this;
    if (!singleInput) {
      return;
    }

    const segments = parseDateSegments(singleInput.value);
    partInputs.forEach((input, index) => {
      input.value = segments[index] ?? '';
    });

    if (!isEditing(event)) {
      this.formatSingleInput();
    }
    this.updateValidity();
  }

  /**
   * Formats the date once the user leaves the field, e.g. "04281986" becomes "04 / 28 / 1986".
   */
  handleBlur() {
    this.formatSingleInput();
  }

  formatSingleInput() {
    const { singleInput } = this;
    if (!singleInput) {
      return;
    }

    const formatted = formatDateSegments(parseDateSegments(singleInput.value), { complete: true });
    if (formatted !== singleInput.value) {
      singleInput.value = formatted;
    }
  }

  /**
   * Revalidates the three fields with `<lg-memorable-date>` and gives the single field the first
   * message, so the browser reports it (and blocks submission) on the visible field.
   */
  updateValidity() {
    const { memorableDate, singleInput, partInputs } = this;
    if (!singleInput) {
      return;
    }

    // Read-only fields report no validation message; lift that briefly to read them.
    partInputs.forEach((input) => {
      input.readOnly = false;
    });
    memorableDate?.validate?.();
    // Prefer the date's own messages (custom validity) over the browser's pattern message.
    const custom = partInputs.find((input) => input.validity.customError);
    const message =
      (custom ?? partInputs.find((input) => !input.validity.valid))?.validationMessage ?? '';
    partInputs.forEach((input) => {
      input.readOnly = true;
    });

    singleInput.setCustomValidity(message);
  }
}

declare global {
  interface HTMLElementTagNameMap {
    'lg-nds-date-field': SingleFieldDateElement;
  }
}
