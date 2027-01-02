import userEvent from '@testing-library/user-event';
import '@18f/identity-validated-field/validated-field-element';
import '.';
import { formatDateSegments, parseDateSegments } from './single-field-element';

const ERROR_STRINGS = {
  error_messages: {
    missing_month_day_year: 'Enter a date of birth',
    missing_day_year: 'Enter a day and year',
    missing_year: 'Enter a year',
    invalid_month: 'Enter a month between 1 and 12',
    invalid_year: 'Enter a year with 4 numbers',
    invalid_date: 'The entry is not a valid date',
  },
  range_errors: [],
};

describe('parseDateSegments', () => {
  it('fills month, day and year from digits', () => {
    expect(parseDateSegments('04281986')).to.deep.equal(['04', '28', '1986']);
    expect(parseDateSegments('042')).to.deep.equal(['04', '2']);
    expect(parseDateSegments('')).to.deep.equal([]);
  });

  it('ends a segment early at a typed separator', () => {
    expect(parseDateSegments('4/28/1986')).to.deep.equal(['4', '28', '1986']);
    expect(parseDateSegments('04 / 28 / 19')).to.deep.equal(['04', '28', '19']);
  });

  it('reads a year-first date, as browsers autofill a date of birth', () => {
    expect(parseDateSegments('1986-04-28')).to.deep.equal(['04', '28', '1986']);
    expect(parseDateSegments('1986-4-8')).to.deep.equal(['4', '8', '1986']);
    expect(parseDateSegments('1986/04/28')).to.deep.equal(['04', '28', '1986']);
  });

  it('does not read a partial year-first date as one', () => {
    expect(parseDateSegments('1986-04')).to.deep.equal(['19', '86', '04']);
  });

  it('ignores digits past the year', () => {
    expect(parseDateSegments('0428198612')).to.deep.equal(['04', '28', '1986']);
  });
});

describe('formatDateSegments', () => {
  it('joins segments with the separator', () => {
    expect(formatDateSegments(['04', '28', '1986'])).to.equal('04 / 28 / 1986');
    expect(formatDateSegments(['04'])).to.equal('04');
  });

  it('pads one-digit month and day for a complete value', () => {
    expect(formatDateSegments(['4', '6', '1938'], { complete: true })).to.equal('04 / 06 / 1938');
    expect(formatDateSegments(['', '', ''], { complete: true })).to.equal('');
  });
});

describe('SingleFieldDateElement', () => {
  const render = ({ month = '', day = '', year = '' } = {}) => {
    document.body.innerHTML = `
      <form>
        <lg-nds-date-field>
          <label class="usa-label" id="label">Date of birth</label>
          <div id="hint" class="usa-hint">Example: 4 28 1986</div>
          <lg-memorable-date>
            <div class="date-fields">
              <script type="application/json" class="memorable-date__error-strings">${JSON.stringify(
                ERROR_STRINGS,
              )}</script>
              <lg-validated-field error-id="error">
                <input name="dob[month]" class="validated-field__input memorable-date__month" required pattern="(1[0-2])|(0?[1-9])" value="${month}">
              </lg-validated-field>
              <lg-validated-field error-id="error">
                <input name="dob[day]" class="validated-field__input memorable-date__day" required pattern="(3[01])|([12][0-9])|(0?[1-9])" value="${day}">
              </lg-validated-field>
              <lg-validated-field error-id="error">
                <input name="dob[year]" class="validated-field__input memorable-date__year" required pattern="\\d{4}" value="${year}">
              </lg-validated-field>
            </div>
          </lg-memorable-date>
          <div id="error" class="usa-error-message display-none"></div>
          <div class="usa-input display-none" data-nds-date-single>
            <label class="usa-input__label usa-input__label--visible" for="single">Date of birth</label>
            <div class="usa-input__shell">
              <input id="single" class="usa-input__control" aria-describedby="hint">
            </div>
          </div>
        </lg-nds-date-field>
      </form>
    `;
    const field = document.querySelector('lg-nds-date-field')!;
    const part = (name: string) =>
      document.querySelector<HTMLInputElement>(`.memorable-date__${name}`)!;
    return {
      field,
      single: document.getElementById('single') as HTMLInputElement,
      month: part('month'),
      day: part('day'),
      year: part('year'),
      form: document.querySelector('form')!,
    };
  };

  afterEach(() => {
    document.body.innerHTML = '';
  });

  it('shows the single field in place of the three fields, with the hint under its label', () => {
    const { field, single } = render();

    expect(
      field.querySelector('lg-memorable-date')!.classList.contains('display-none'),
    ).to.be.true();
    expect(
      field.querySelector(':scope > .usa-label')!.classList.contains('display-none'),
    ).to.be.true();
    expect(field.querySelector('#error')!.classList.contains('display-none')).to.be.true();
    expect(field.querySelector('#error')!.closest('lg-memorable-date')).to.exist();
    const singleField = single.closest('[data-nds-date-single]')!;
    expect(singleField.classList.contains('display-none')).to.be.false();
    const label = singleField.querySelector(':scope > .usa-input__label')!;
    expect(label.nextElementSibling!.id).to.equal('hint');
    expect(label.nextElementSibling!.nextElementSibling!.contains(single)).to.be.true();
  });

  it('keeps the three fields in the form but out of constraint validation and tab order', () => {
    const { month, day, year } = render();

    [month, day, year].forEach((input) => {
      expect(input.name).to.match(/^dob\[/);
      expect(input.readOnly).to.be.true();
      expect(input.tabIndex).to.equal(-1);
      expect(input.willValidate).to.be.false();
    });
  });

  it('shows saved values in the single field', () => {
    const { single } = render({ month: '4', day: '6', year: '1938' });

    expect(single.value).to.equal('04 / 06 / 1938');
  });

  it('copies typing to the three fields without changing the typed text', async () => {
    const { single, month, day, year } = render();
    const values: string[] = [];
    single.addEventListener('input', () => values.push(single.value));

    await userEvent.type(single, '04281986');

    expect(values).to.deep.equal([
      '0',
      '04',
      '042',
      '0428',
      '04281',
      '042819',
      '0428198',
      '04281986',
    ]);
    expect([month.value, day.value, year.value]).to.deep.equal(['04', '28', '1986']);
    expect(single.validity.valid).to.be.true();
  });

  it('formats typing when the user leaves the field', async () => {
    const { single } = render();

    await userEvent.type(single, '4/6/1938');
    expect(single.value).to.equal('4/6/1938');

    await userEvent.tab();

    expect(single.value).to.equal('04 / 06 / 1938');
    expect(single.validity.valid).to.be.true();
  });

  it('leaves the text alone while the user corrects it', async () => {
    const { single, year } = render({ month: '4', day: '6', year: '1938' });

    await userEvent.type(single, '{Backspace}');
    expect(single.value).to.equal('04 / 06 / 193');
    expect(year.value).to.equal('193');

    await userEvent.type(single, '9');
    expect(single.value).to.equal('04 / 06 / 1939');
    expect(year.value).to.equal('1939');
  });

  it('formats a pasted date', async () => {
    const { single } = render();

    await userEvent.click(single);
    await userEvent.paste('04281986');

    expect(single.value).to.equal('04 / 28 / 1986');
  });

  it('formats an autofilled year-first date of birth', () => {
    const { single, month, day, year } = render();

    single.value = '1986-04-28';
    single.dispatchEvent(
      new InputEvent('input', { bubbles: true, inputType: 'insertReplacementText' }),
    );

    expect(single.value).to.equal('04 / 28 / 1986');
    expect([month.value, day.value, year.value]).to.deep.equal(['04', '28', '1986']);
    expect(single.validity.valid).to.be.true();
  });

  it('formats an autofilled month-first date of birth', () => {
    const { single, month, day, year } = render();

    single.value = '4/28/1986';
    single.dispatchEvent(
      new InputEvent('input', { bubbles: true, inputType: 'insertReplacementText' }),
    );

    expect(single.value).to.equal('04 / 28 / 1986');
    expect([month.value, day.value, year.value]).to.deep.equal(['4', '28', '1986']);
  });

  it('submits the corrected month or day of a finished date', async () => {
    const { single, month, day, year } = render();
    await userEvent.type(single, '04281986');
    await userEvent.tab();

    await userEvent.type(single, '12', { initialSelectionStart: 0, initialSelectionEnd: 2 });
    expect(single.value).to.equal('12 / 28 / 1986');
    expect([month.value, day.value, year.value]).to.deep.equal(['12', '28', '1986']);

    await userEvent.type(single, '15', { initialSelectionStart: 5, initialSelectionEnd: 7 });
    expect(single.value).to.equal('12 / 15 / 1986');
    expect([month.value, day.value, year.value]).to.deep.equal(['12', '15', '1986']);
  });

  it('gives the single field the date validation message', async () => {
    const { single, form } = render();

    await Promise.resolve();
    expect(form.checkValidity()).to.be.false();
    expect(single.validationMessage).to.equal('Enter a date of birth');

    await userEvent.type(single, '13451999');
    expect(single.validationMessage).to.equal('Enter a month between 1 and 12');

    await userEvent.clear(single);
    await userEvent.type(single, '0428');
    expect(single.validationMessage).to.equal('Enter a year');
  });
});
