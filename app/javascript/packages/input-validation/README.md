# `@18f/identity-input-validation`

Custom element and helpers for enhanced form input behavior: phone number
formatting, password visibility toggling, and constraint-based validation.

## Usage

Importing the package registers an `input-element` custom element and its
supporting behavior as a side effect:

```ts
import '@18f/identity-input-validation/input-element';
```

The element enhances markup emitted by `NDS::InputComponent`. It looks for
inputs and controls by data attribute hooks:

```html
<div class="usa-input" data-nds-validation-messages="{…}">
  <label class="usa-input__label usa-input__label--visible" for="user_phone">Phone number</label>
  <div class="usa-input__phone-shell">
    <select data-nds-phone-country>…</select>
    <input type="tel" data-nds-phone-input id="user_phone" />
  </div>
  <p class="usa-input__error" data-nds-error aria-live="polite">
    <span class="usa-input__error-inner"></span>
  </p>
</div>
```

A required checkbox can use the same inline error. Wrap the checkbox and its error
region in an element with `data-nds-checkbox-field`:

```html
<div data-nds-checkbox-field data-nds-validation-messages="{…}">
  <div class="usa-checkbox">…</div>
  <p class="usa-input__error" data-nds-error aria-live="polite">
    <span class="usa-input__error-inner"></span>
  </p>
</div>
```

## Behavior

- **Phone formatting:** inputs marked `data-nds-phone-input` are formatted with
  `libphonenumber-js` `AsYouType` as the user types, keyed to the country chosen
  in the associated `data-nds-phone-country` select.
- **Password toggle:** a `data-nds-password-toggle` button shows and hides the
  password, keeping the `data-nds-password-icon-show` / `data-nds-password-icon-hide`
  icons and its accessible label in sync. Related toggles in the same form
  (password and confirmation) stay in sync.
- **Validation:** on blur and on form submit, controls are validated against
  their constraints and the messages in `data-nds-validation-messages`, rendering
  errors into the `data-nds-error` region without the native validation bubble.
  An empty required control isn't flagged on blur until the user has edited it,
  or when the blur comes from pressing a submit button.
- **Submit buttons stay enabled:** the form keeps native constraint validation,
  so pressing submit (or Enter in a field) with an invalid field fires `invalid`
  on every invalid control and blocks the submission. Each control shows its
  message, and focus moves to the first invalid field. Submit buttons are never
  disabled.
- **Overflow fade:** long input values fade at the scrollable edges.
