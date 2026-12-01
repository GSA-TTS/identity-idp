import { forwardRef, useState } from 'react';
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
 * NDS select with a visible label. Like NDSTextInput, constraint validation errors render inline in
 * the NDS `.usa-input__error` region (instead of ValidatedField's default markup or the browser's
 * bubble), and changing the selection clears the error along with any custom validity set on the
 * field.
 */
function NDSSelectInput(
  { label, fieldRef, id, className, onChange, children, ...selectProps }: NDSSelectInputProps,
  ref: ForwardedRef<HTMLSelectElement>,
) {
  const instanceId = useInstanceId();
  const selectId = id ?? `nds-select-input-${instanceId}`;
  const errorId = `${selectId}-error`;
  const [error, setError] = useState('');

  function setRefs(element: HTMLSelectElement | null) {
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
      <label className="usa-label" htmlFor={selectId}>
        {label}
      </label>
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
