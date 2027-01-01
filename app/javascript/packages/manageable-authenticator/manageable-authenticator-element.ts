import { request } from '@18f/identity-request';
import { t } from '@18f/identity-i18n';
import { forceSubmit } from '@18f/identity-url';
import type { SpinnerButtonElement } from '@18f/identity-spinner-button/spinner-button-element';

interface ErrorResponse {
  error: string;
}

interface Strings {
  renamed: string;

  deleteConfirm: string;

  deleted: string;
}

class ManageableAuthenticatorElement extends HTMLElement {
  #toast?: HTMLElement;

  connectedCallback() {
    this.manageButton.addEventListener('click', () => this.#handleManageClick());
    this.doneButton?.addEventListener('click', () => this.toggleEditing(false));
    this.cancelEditButton?.addEventListener('click', () => this.toggleEditing(false));
    this.renameButton?.addEventListener('click', () => this.toggleRenaming(true));
    this.deleteButton.addEventListener('click', () => this.delete());
    this.cancelRenameButton?.addEventListener('click', () => this.toggleRenaming(false));
    this.renameForm.addEventListener('submit', (event) => this.#handleRenameSubmit(event));
    this.addEventListener('keydown', (event) => this.#handleKeyDown(event));
    this.#enhanceManageControl();

    this.#editIfSelectedFromReauthentication();
  }

  /**
   * Inline rename markup renders a no-JavaScript Manage link and a `hidden` Manage button, since
   * the design system ships no `.js`/`.no-js` display rules. Once the element is connected,
   * swap the link for the button.
   */
  #enhanceManageControl() {
    if (!this.isInlineRename) {
      return;
    }

    this.querySelector('.manageable-authenticator__manage-link')?.remove();
    this.manageButton.hidden = false;
  }

  get strings(): Strings {
    return JSON.parse(this.querySelector('.manageable-authenticator__strings')!.textContent!);
  }

  get manageButton(): HTMLButtonElement {
    return this.querySelector<HTMLButtonElement>('.manageable-authenticator__manage-button')!;
  }

  get doneButton(): HTMLButtonElement | null {
    return this.querySelector<HTMLButtonElement>('.manageable-authenticator__done-button');
  }

  get cancelEditButton(): HTMLButtonElement | null {
    return this.querySelector<HTMLButtonElement>('.manageable-authenticator__cancel-edit-button');
  }

  get editContainer(): HTMLElement {
    return this.querySelector<HTMLElement>('.manageable-authenticator__edit')!;
  }

  get renameButton(): HTMLButtonElement | null {
    return this.querySelector<HTMLButtonElement>('.manageable-authenticator__rename-button');
  }

  get deleteButton(): SpinnerButtonElement {
    return this.querySelector<SpinnerButtonElement>('.manageable-authenticator__delete-button')!;
  }

  get renameInput(): HTMLInputElement {
    return this.querySelector<HTMLInputElement>('.manageable-authenticator__rename-input')!;
  }

  get renameForm(): HTMLFormElement {
    return this.querySelector<HTMLFormElement>('.manageable-authenticator__rename')!;
  }

  get saveRenameButton(): SpinnerButtonElement {
    return this.querySelector<SpinnerButtonElement>(
      '.manageable-authenticator__save-rename-button',
    )!;
  }

  get cancelRenameButton(): HTMLButtonElement | null {
    return this.querySelector<HTMLButtonElement>('.manageable-authenticator__cancel-rename-button');
  }

  get summary(): HTMLElement | null {
    return this.querySelector<HTMLElement>('.manageable-authenticator__summary');
  }

  get alert(): HTMLElement {
    return this.querySelector<HTMLElement>('.manageable-authenticator__alert')!;
  }

  get alertContainer(): HTMLElement {
    return (
      this.querySelector<HTMLElement>('.manageable-authenticator__alert-container') ?? this.alert
    );
  }

  get uniqueId(): string {
    return this.getAttribute('unique-id')!;
  }

  get apiURL(): string {
    return this.getAttribute('api-url')!;
  }

  get reauthenticationURL(): string {
    return this.getAttribute('reauthentication-url')!;
  }

  /**
   * Whether the markup edits the nickname in place of the summary: Manage opens the rename
   * form directly, a saved rename returns to the summary, and the element shows and hides
   * its parts with their `hidden` attributes rather than relying on stylesheet rules.
   */
  get isInlineRename(): boolean {
    return this.hasAttribute('inline-rename');
  }

  get reauthenticateAt(): Date {
    return new Date(this.getAttribute('reauthenticate-at')!);
  }

  get name(): string {
    return this.getAttribute('configuration-name')!;
  }

  set name(name: string) {
    this.setAttribute('configuration-name', name);

    this.querySelectorAll('.manageable-authenticator__name').forEach((nameElement) => {
      nameElement.textContent = name;
    });
  }

  toggleEditing(isEditing: boolean) {
    this.toggleRenaming(false);

    this.classList.toggle('manageable-authenticator--editing', isEditing);
    this.#syncHiddenParts();

    const focusTarget = isEditing ? this.editContainer : this.manageButton;
    focusTarget.focus();

    this.#setAlertMessage(null);

    if (isEditing && this.isInlineRename) {
      this.toggleRenaming(true);
    }
  }

  toggleRenaming(isRenaming: boolean) {
    this.classList.toggle('manageable-authenticator--renaming', isRenaming);

    this.renameInput.value = this.name;

    const focusTarget = isRenaming ? this.renameInput : this.editContainer;
    focusTarget.focus();

    if (isRenaming) {
      this.renameInput.setSelectionRange(
        this.renameInput.value.length,
        this.renameInput.value.length,
      );
    }

    this.#setAlertMessage(null);
  }

  async delete() {
    // Disable reason: This is an intentional user-facing confirmation prompt.
    /* eslint-disable-next-line no-alert */
    if (!window.confirm(this.strings.deleteConfirm)) {
      this.deleteButton.toggleSpinner(false);
      return;
    }

    // The inline rename form's Delete button doesn't spin on click, so it spins here.
    if (this.isInlineRename) {
      this.deleteButton.toggleSpinner(true);
    }
    await this.#checkForReauthentication();

    let response: Response;
    try {
      response = await request(this.apiURL, { method: 'DELETE', read: false });
    } catch {
      this.deleteButton.toggleSpinner(false);
      this.#setAlertMessage(t('errors.general'), { type: 'error' });
      return;
    }
    if (this.#reauthenticateIfUnauthorized(response)) {
      return;
    }

    if (response.ok) {
      if (this.#showToast('deleted')) {
        this.#removeDeletedRow();
        return;
      }

      this.classList.add('manageable-authenticator--deleted');
      this.#setAlertMessage(this.strings.deleted, { type: 'success' });
      this.alert.focus();
    } else {
      const error = await this.#getResponseError(response);
      this.deleteButton.toggleSpinner(false);
      this.#setAlertMessage(error, { type: 'error' });
    }
  }

  #isReauthenticationRequired() {
    return this.reauthenticateAt < new Date();
  }

  #editIfSelectedFromReauthentication() {
    const url = new URL(window.location.href);
    const selectedAuthenticator = url.searchParams.get('manage_authenticator');

    if (selectedAuthenticator === this.uniqueId) {
      this.toggleEditing(true);
      url.searchParams.delete('manage_authenticator');
      window.history.replaceState(null, '', url.toString());
      this.editContainer.scrollIntoView({ block: 'start', inline: 'nearest', behavior: 'smooth' });
    }
  }

  /**
   * Shows the toast from the element's matching `template.manageable-authenticator__toast-template`,
   * replacing one that is still showing. Returns false when the markup has no such toast.
   */
  #showToast(toastType: 'updated' | 'deleted'): boolean {
    const template = this.querySelector<HTMLTemplateElement>(
      `template.manageable-authenticator__toast-template[data-toast="${toastType}"]`,
    );
    const toast = template?.content.firstElementChild?.cloneNode(true);
    if (!(toast instanceof HTMLElement)) {
      return false;
    }

    this.#toast?.remove();
    this.#toast = toast;
    document.body.append(toast);
    return true;
  }

  /**
   * Removes a deleted row, and its list once empty, then moves focus to the neighboring row's
   * Manage button, else the section's remaining control, else the section heading.
   */
  #removeDeletedRow() {
    const neighbor = [this.nextElementSibling, this.previousElementSibling].find(
      (sibling): sibling is ManageableAuthenticatorElement =>
        sibling instanceof ManageableAuthenticatorElement,
    );
    const list = this.parentElement;
    const section = this.closest('section');

    this.remove();
    if (list && !list.children.length) {
      list.remove();
    }

    const heading = section?.querySelector<HTMLElement>('h2, h3');
    heading?.setAttribute('tabindex', '-1');
    const focusTarget =
      neighbor?.manageButton ?? section?.querySelector<HTMLElement>('a, button') ?? heading;
    focusTarget?.focus();
  }

  #setAlertMessage(message: string | null, { type }: { type?: 'error' | 'success' } = {}) {
    this.classList.toggle('manageable-authenticator--alert-visible', !!message);
    if (message) {
      this.alert.classList.toggle('usa-alert--error', type === 'error');
      this.alert.classList.toggle('usa-alert--success', type === 'success');
      this.alert.querySelector('.usa-alert__text')!.textContent = message;
    }
    this.#syncHiddenParts();
  }

  /**
   * For inline rename markup, mirrors the state classes onto the parts' `hidden` attributes.
   * The summary, edit and alert containers are plain wrappers, so that `hidden` applies over
   * the display rules of the styled elements inside them.
   */
  #syncHiddenParts() {
    if (!this.isInlineRename) {
      return;
    }

    const isEditing = this.classList.contains('manageable-authenticator--editing');
    const isDeleted = this.classList.contains('manageable-authenticator--deleted');
    if (this.summary) {
      this.summary.hidden = isEditing || isDeleted;
    }
    this.editContainer.hidden = !isEditing || isDeleted;
    this.alertContainer.hidden = !this.classList.contains(
      'manageable-authenticator--alert-visible',
    );
  }

  #handleKeyDown(event: KeyboardEvent) {
    switch (event.key) {
      case 'Escape':
        event.preventDefault();
        this.toggleEditing(false);
        break;

      default:
    }
  }

  async #handleManageClick() {
    await this.#checkForReauthentication();
    this.toggleEditing(true);
  }

  async #handleRenameSubmit(event: SubmitEvent) {
    event.preventDefault();
    await this.#checkForReauthentication();
    const name = this.renameInput.value;
    let response: Response;
    try {
      response = await request(this.apiURL, {
        method: 'PUT',
        json: { name },
        read: false,
      });
    } catch {
      this.saveRenameButton.toggleSpinner(false);
      this.#setAlertMessage(t('errors.general'), { type: 'error' });
      return;
    }
    if (this.#reauthenticateIfUnauthorized(response)) {
      return;
    }

    this.saveRenameButton.toggleSpinner(false);

    if (response.ok) {
      this.name = name;
      if (this.isInlineRename) {
        this.toggleEditing(false);
      } else {
        this.toggleRenaming(false);
        this.editContainer.focus();
      }
      if (!this.#showToast('updated')) {
        this.#setAlertMessage(this.strings.renamed, { type: 'success' });
      }
    } else {
      this.#setAlertMessage(await this.#getResponseError(response), { type: 'error' });
    }
  }

  /**
   * Returns the error message from a failed response, or a generic one when the response has none
   * (for example, an HTML error page from a proxy).
   */
  async #getResponseError(response: Response): Promise<string> {
    try {
      const { error } = (await response.json()) as ErrorResponse;
      if (error) {
        return error;
      }
    } catch {}

    return t('errors.general');
  }

  /**
   * The server answers 401 once its reauthentication window has passed, which the check against
   * `reauthenticate-at` can miss (for example, when the device clock is behind). Sends the user to
   * reauthenticate, as that check would, and returns whether it did.
   */
  #reauthenticateIfUnauthorized(response: Response): boolean {
    if (response.status !== 401) {
      return false;
    }

    forceSubmit(this.reauthenticationURL);
    return true;
  }

  #checkForReauthentication(): Promise<void> {
    return new Promise((resolve) => {
      if (this.#isReauthenticationRequired()) {
        forceSubmit(this.reauthenticationURL);
      } else {
        resolve();
      }
    });
  }
}

declare global {
  interface HTMLElementTagNameMap {
    'lg-manageable-authenticator': ManageableAuthenticatorElement;
  }
}

if (!customElements.get('lg-manageable-authenticator')) {
  customElements.define('lg-manageable-authenticator', ManageableAuthenticatorElement);
}

export default ManageableAuthenticatorElement;
