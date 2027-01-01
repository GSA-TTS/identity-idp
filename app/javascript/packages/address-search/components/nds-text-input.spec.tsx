import { createRef } from 'react';
import { render } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import NDSTextInput from './nds-text-input';

describe('NDSTextInput', () => {
  it('renders the NDS::InputComponent markup with a visible label above the field', () => {
    const { container, getByLabelText } = render(<NDSTextInput label="City" />);

    const input = getByLabelText('City') as HTMLInputElement;
    const wrapper = container.firstElementChild!;
    expect(wrapper.classList.contains('usa-input')).to.be.true();
    expect(input.classList.contains('usa-input__control')).to.be.true();
    expect(input.classList.contains('usa-input__control--floating')).to.be.false();
    expect(input.placeholder).to.equal('');
    expect(input.closest('.usa-input__shell')).to.exist();
    expect(container.querySelector('.usa-input__floating-label')).not.to.exist();

    const label = wrapper.firstElementChild!;
    expect(label.tagName).to.equal('LABEL');
    expect(label.classList.contains('usa-input__label--visible')).to.be.true();
    expect(label.textContent).to.equal('City');
    expect(label.nextElementSibling!.classList.contains('usa-input__shell')).to.be.true();

    const error = container.querySelector('.usa-input__error')!;
    expect(error.classList.contains('usa-input__error--visible')).to.be.false();
    expect(input.getAttribute('aria-invalid')).to.equal('false');
  });

  it('adds wrapper classes to the usa-input wrapper only', () => {
    const { container, getByLabelText } = render(
      <NDSTextInput label="City" wrapperClassName="margin-top-0" />,
    );

    expect(container.firstElementChild!.className).to.equal('usa-input margin-top-0');
    expect(getByLabelText('City').classList.contains('margin-top-0')).to.be.false();
  });

  it('assigns both the forwarded ref and the field ref', () => {
    const ref = createRef<HTMLInputElement>();
    const fieldRef = createRef<HTMLInputElement>();
    const { getByLabelText } = render(<NDSTextInput label="City" ref={ref} fieldRef={fieldRef} />);

    expect(ref.current).to.equal(getByLabelText('City'));
    expect(fieldRef.current).to.equal(getByLabelText('City'));
  });

  it('shows the validity message inline instead of the browser bubble', () => {
    const { container, getByLabelText } = render(<NDSTextInput label="City" required />);
    const input = getByLabelText('City') as HTMLInputElement;

    input.reportValidity();

    const error = container.querySelector('.usa-input__error')!;
    expect(error.classList.contains('usa-input__error--visible')).to.be.true();
    expect(error.textContent).to.equal('simple_form.required.text');
    expect(input.getAttribute('aria-invalid')).to.equal('true');
    expect(input.getAttribute('aria-describedby')).to.equal(error.id);
  });

  it('uses the given message for a validity state', async () => {
    const { container, getByLabelText } = render(
      <NDSTextInput label="Zip" pattern="\d{5}" messages={{ patternMismatch: 'Enter 5 digits' }} />,
    );
    const input = getByLabelText('Zip');

    await userEvent.type(input, '12');
    await userEvent.tab();

    expect(container.querySelector('.usa-input__error')!.textContent).to.equal('Enter 5 digits');
  });

  it('does not validate an empty field on blur', async () => {
    const { container, getByLabelText } = render(<NDSTextInput label="City" required />);

    await userEvent.click(getByLabelText('City'));
    await userEvent.tab();

    expect(container.querySelector('.usa-input__error--visible')).not.to.exist();
  });

  it('clears the error when the user types', async () => {
    const { container, getByLabelText } = render(<NDSTextInput label="City" required />);
    const input = getByLabelText('City') as HTMLInputElement;

    input.reportValidity();
    await userEvent.type(input, 'P');

    expect(container.querySelector('.usa-input__error--visible')).not.to.exist();
    expect(input.getAttribute('aria-invalid')).to.equal('false');
    expect(input.hasAttribute('aria-describedby')).to.be.false();
  });
});
