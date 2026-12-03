import { forwardRef, useEffect, useRef, useState } from 'react';
import type {
  ForwardedRef,
  MutableRefObject,
  ReactNode,
  RefObject,
  SelectHTMLAttributes,
} from 'react';
import { useInstanceId } from '@18f/identity-react-hooks';
import { t } from '@18f/identity-i18n';

interface NDSSelectInputProps extends SelectHTMLAttributes<HTMLSelectElement> {
  /**
   * Text of the visible label.
   */
  label: string;

  /**
   * Additional ref assigned the select element, alongside the forwarded ref.
   */
  fieldRef?: RefObject<HTMLSelectElement | HTMLInputElement>;

  children: ReactNode;
}

/**
 * NDS select in the design system's documented floating-select markup: a `usa-form-group` with the
 * `usa-label` and a `usa-combo-box[data-select-only]` wrapper around the native select. On its own
 * it renders the native select with its label above. The idp `nds-select` pack (wired from the
 * document capture pack) turns on the DS select-only combo box for it, which floats the label
 * inside a read-only field over the select.
 *
 * Like NDSTextInput, constraint validation errors render inline in the NDS `.usa-input__error`
 * region (instead of ValidatedField's default markup or the browser's bubble), and changing the
 * selection clears the error along with any custom validity set on the field. Once the combo box
 * has taken over, it reports the select's errors itself, so this region stays empty.
 */
function NDSSelectInput(
  { label, fieldRef, id, className, onChange, children, ...selectProps }: NDSSelectInputProps,
  ref: ForwardedRef<HTMLSelectElement>,
) {
  const instanceId = useInstanceId();
  const selectId = id ?? `nds-select-input-${instanceId}`;
  const errorId = `${selectId}-error`;
  const [error, setError] = useState('');
  const selectRef = useRef<HTMLSelectElement | null>(null);
  const { value, disabled } = selectProps;

  // The combo box only syncs its visible field on its own selections, so mirror the controlled
  // value and disabled state onto it.
  useEffect(() => {
    const select = selectRef.current;
    const input = select?.parentElement?.querySelector<HTMLInputElement>('.usa-combo-box__input');
    if (!select || !input) {
      return;
    }
    input.value = select.value ? select.selectedOptions[0]?.text ?? '' : '';
    select.parentElement!.classList.toggle('usa-combo-box--pristine', !!select.value);
    input.disabled = !!disabled;
  }, [value, disabled]);

  function setRefs(element: HTMLSelectElement | null) {
    selectRef.current = element;
    if (typeof ref === 'function') {
      ref(element);
    } else if (ref) {
      ref.current = element;
    }
    if (fieldRef) {
      (fieldRef as MutableRefObject<HTMLSelectElement | null>).current = element;
    }
  }

  const classes = ['usa-select', className].filter(Boolean).join(' ');

  return (
    <div>
      {/* The floating label is positioned against the form group, so the error sits after it. */}
      <div className="usa-form-group margin-0" data-nds-floating-select="">
        <label className="usa-label" htmlFor={selectId}>
          {label}
        </label>
        <div className="usa-combo-box" data-select-only="" data-placeholder=" ">
          <select
            {...selectProps}
            ref={setRefs}
            id={selectId}
            className={classes}
            aria-invalid={!!error}
            aria-describedby={error ? errorId : undefined}
            onInvalid={(event) => {
              event.preventDefault();
              const select = event.currentTarget;
              if (select.classList.contains('usa-combo-box__select')) {
                return;
              }
              setError(
                select.validity.valueMissing
                  ? t('simple_form.required.text')
                  : select.validationMessage,
              );
            }}
            onChange={(event) => {
              // A custom error (such as the search's "required" check) only describes the value it was
              // set for, so a new selection clears it. Without this the field stays invalid and the
              // NDS Search gate never reopens.
              event.currentTarget.setCustomValidity('');
              setError('');
              onChange?.(event);
            }}
          >
            {children}
          </select>
        </div>
      </div>
      <p
        id={errorId}
        className={['usa-input__error', error && 'usa-input__error--visible']
          .filter(Boolean)
          .join(' ')}
        aria-live="polite"
      >
        <span className="usa-input__error-inner">{error}</span>
      </p>
    </div>
  );
}

export default forwardRef(NDSSelectInput);
