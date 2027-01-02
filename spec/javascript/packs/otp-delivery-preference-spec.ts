import { fireEvent, screen } from '@testing-library/dom';

describe('otp-delivery-preference', () => {
  async function initialize({ smsOutage = false } = {}) {
    document.body.innerHTML = `
      <lg-phone-input>
        <select aria-label="Country">
          <option value="US" data-supports-sms="true" data-supports-voice="true" data-country-name="United States">US</option>
          <option value="AA" data-supports-sms="true" data-supports-voice="false" data-country-name="Text only">AA</option>
          <option value="BB" data-supports-sms="false" data-supports-voice="true" data-country-name="Call only">BB</option>
          <option value="CC" data-supports-sms="false" data-supports-voice="false" data-country-name="Neither">CC</option>
        </select>
      </lg-phone-input>
      <div class="js-otp-delivery-preferences">
        <label><input type="radio" name="p" value="sms" class="js-otp-delivery-preference" ${
          smsOutage ? 'disabled' : 'checked'
        }> Text</label>
        <label><input type="radio" name="p" value="voice" class="js-otp-delivery-preference" ${
          smsOutage ? 'checked' : ''
        }> Call</label>
        <p id="otp_delivery_preference_instruction"></p>
      </div>
    `;
    Object.assign(document.querySelector('lg-phone-input')!, {
      textInput: document.createElement('input'),
    });
    const path = '../../../app/javascript/packs/otp-delivery-preference';
    delete require.cache[require.resolve(path)];
    await import(path);
  }

  const select = (value: string) =>
    fireEvent.change(screen.getByLabelText('Country'), { target: { value } });
  const sms = () => screen.getByLabelText<HTMLInputElement>('Text');
  const voice = () => screen.getByLabelText<HTMLInputElement>('Call');

  it('chooses an option again after a country that supports neither', async () => {
    await initialize();

    select('CC');
    expect(sms().checked).to.be.false();
    expect(voice().checked).to.be.false();

    select('US');
    expect(sms().checked).to.be.true();
  });

  it('chooses the other option between countries that support one each', async () => {
    await initialize();

    select('AA');
    expect(sms().checked).to.be.true();

    select('BB');
    expect(sms().disabled).to.be.true();
    expect(voice().checked).to.be.true();
  });

  it('keeps the choice when the country supports it', async () => {
    await initialize();
    fireEvent.click(voice());

    select('BB');
    select('US');
    expect(voice().checked).to.be.true();
  });

  it('leaves an option disabled during an outage', async () => {
    await initialize({ smsOutage: true });

    select('AA');
    select('US');
    expect(sms().disabled).to.be.true();
    expect(voice().checked).to.be.true();
  });
});
