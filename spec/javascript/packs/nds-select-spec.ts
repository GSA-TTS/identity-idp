import { enhanceNDSSelects, removeNDSSelects } from '../../../app/javascript/packs/nds-select';

describe('nds-select', () => {
  // The select-only behavior registers listeners with an AbortSignal, which jsdom only accepts
  // from its own window's AbortController (not Node's global one).
  const { AbortController: NodeAbortController } = globalThis;
  before(() => {
    globalThis.AbortController = window.AbortController;
  });

  after(() => {
    globalThis.AbortController = NodeAbortController;
  });

  afterEach(() => {
    removeNDSSelects(document.body);
    document.body.innerHTML = '';
  });

  const render = ({ invalid = false } = {}) => {
    document.body.innerHTML = `
      <form>
        <div class="usa-form-group">
          <label class="usa-label" for="state">State</label>
          <div class="usa-combo-box" data-select-only>
            <select
              id="state"
              name="state"
              class="usa-select"
              required
              aria-describedby="state_hint${invalid ? ' state_error' : ''}"
              ${invalid ? 'aria-invalid="true"' : ''}
            >
              <option value="">- Select -</option>
              <option value="VA" selected>Virginia</option>
              <option value="MD">Maryland</option>
            </select>
          </div>
        </div>
        <p class="usa-hint" id="state_hint">Hint</p>
        ${invalid ? '<p class="usa-error-message" id="state_error">Error</p>' : ''}
      </form>
    `;
    return document.querySelector('select')!;
  };

  it('enhances the select into a read-only field that keeps the submitted value', () => {
    const select = render();

    enhanceNDSSelects(document.body);

    const input = document.querySelector<HTMLInputElement>('.usa-combo-box__input')!;
    const group = document.querySelector('.usa-form-group')!;
    // The label stays above the field rather than floating inside it.
    expect(group.classList.contains('usa-input-group--floating')).to.be.false();
    expect(group.firstElementChild!.matches('label.usa-label')).to.be.true();
    expect(input.id).to.equal('state');
    expect(input.readOnly).to.be.true();
    expect(input.value).to.equal('Virginia');
    expect(select.name).to.equal('state');
    expect(select.value).to.equal('VA');
    expect(select.required).to.be.true();
  });

  it('drops the clear control from a required select', () => {
    render();

    enhanceNDSSelects(document.body);

    const clear = document.querySelector('.usa-combo-box__clear-input')!;
    expect(clear.classList.contains('display-none')).to.be.true();
  });

  it('carries the hint association to the visible field', () => {
    render();

    enhanceNDSSelects(document.body);

    const input = document.querySelector('.usa-combo-box__input')!;
    expect(input.getAttribute('aria-describedby')).to.include('state_hint');
    expect(input.hasAttribute('aria-invalid')).to.be.false();
  });

  it('carries a server-rendered error association and invalid state to the visible field', () => {
    render({ invalid: true });

    enhanceNDSSelects(document.body);

    const input = document.querySelector('.usa-combo-box__input')!;
    expect(input.getAttribute('aria-describedby')!.split(' ')).to.include.members([
      'state_hint',
      'state_error',
    ]);
    expect(input.getAttribute('aria-invalid')).to.equal('true');
  });
});
