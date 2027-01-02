import { createRef } from 'react';
import { render } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import sinon from 'sinon';
import NDSSelectInput from './nds-select-input';

describe('NDSSelectInput', () => {
  function renderSelect(props = {}) {
    return render(
      <NDSSelectInput label="State" required defaultValue="" {...props}>
        <option value="" disabled>
          Select a state
        </option>
        <option value="DE">Delaware</option>
      </NDSSelectInput>,
    );
  }

  it('renders a visible label, the select and a hidden NDS error region', () => {
    const { container, getByLabelText } = renderSelect();

    const select = getByLabelText('State');
    expect(container.querySelector('label.usa-label')!.textContent).to.equal('State');
    expect(select.classList.contains('usa-select')).to.be.true();
    expect(select.getAttribute('aria-invalid')).to.equal('false');
    expect(select.hasAttribute('aria-describedby')).to.be.false();
    const error = container.querySelector('.usa-input__error')!;
    expect(error.classList.contains('usa-input__error--visible')).to.be.false();
  });

  it('renders the DS select markup with the label above the select', () => {
    const { container, getByLabelText } = renderSelect();

    const group = container.querySelector('.usa-form-group')!;
    expect(group.hasAttribute('data-nds-floating-select')).to.be.false();
    expect(group.firstElementChild!.matches('label.usa-label')).to.be.true();
    const combo = group.querySelector(':scope > .usa-combo-box[data-select-only]')!;
    expect(combo.hasAttribute('data-placeholder')).to.be.false();
    expect(combo.querySelector(':scope > select')).to.equal(getByLabelText('State'));
  });

  it('keeps reporting errors in its own region once the combo box has taken over the select', () => {
    const { container, getByLabelText } = renderSelect();
    const select = getByLabelText('State') as HTMLSelectElement;
    select.classList.add('usa-combo-box__select');

    select.reportValidity();

    const error = container.querySelector('[data-nds-error].usa-input__error--visible')!;
    expect(error.textContent).to.equal('simple_form.required.text');
    expect(error.querySelector('.usa-icon')).to.exist();
  });

  it('mirrors the controlled value and disabled state onto the combo box field', () => {
    const select = (props) => (
      <NDSSelectInput label="State" required onChange={() => {}} {...props}>
        <option value="" disabled>
          Select a state
        </option>
        <option value="DE">Delaware</option>
      </NDSSelectInput>
    );
    const { container, rerender } = render(select({ value: '' }));
    const combo = container.querySelector('.usa-combo-box')!;
    const input = document.createElement('input');
    input.className = 'usa-combo-box__input';
    combo.appendChild(input);

    rerender(select({ value: 'DE', disabled: true }));

    expect(input.value).to.equal('Delaware');
    expect(input.disabled).to.be.true();
    expect(combo.classList.contains('usa-combo-box--pristine')).to.be.true();
  });

  it('assigns both the forwarded ref and the field ref', () => {
    const ref = createRef<HTMLSelectElement>();
    const fieldRef = createRef<HTMLSelectElement>();
    const { getByLabelText } = renderSelect({ ref, fieldRef });

    expect(ref.current).to.equal(getByLabelText('State'));
    expect(fieldRef.current).to.equal(getByLabelText('State'));
  });

  it('shows the validity message inline instead of the browser bubble', () => {
    const { container, getByLabelText } = renderSelect();
    const select = getByLabelText('State') as HTMLSelectElement;

    select.reportValidity();

    const error = container.querySelector('.usa-input__error')!;
    expect(error.classList.contains('usa-input__error--visible')).to.be.true();
    expect(error.textContent).to.equal('simple_form.required.text');
    expect(select.getAttribute('aria-invalid')).to.equal('true');
    expect(select.getAttribute('aria-describedby')).to.equal(error.id);
  });

  it('clears the error and any custom validity when the selection changes', async () => {
    const onChange = sinon.stub();
    const { container, getByLabelText } = renderSelect({ onChange });
    const select = getByLabelText('State') as HTMLSelectElement;

    select.setCustomValidity('Required');
    select.reportValidity();
    await userEvent.selectOptions(select, 'DE');

    expect(select.validity.valid).to.be.true();
    expect(container.querySelector('.usa-input__error--visible')).not.to.exist();
    expect(select.getAttribute('aria-invalid')).to.equal('false');
    expect(onChange).to.have.been.calledOnce();
  });
});
