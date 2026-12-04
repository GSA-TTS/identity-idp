import {
  getGreetingPeriod,
  initialize,
} from '../../../app/javascript/packs/nds-dashboard-greeting';

describe('nds-dashboard-greeting', () => {
  afterEach(() => {
    document.body.innerHTML = '';
  });

  const buildPage = () => {
    document.body.innerHTML = `
      <h1
        class="dashboard-home__greeting"
        data-greeting
        data-greeting-morning="Good morning"
        data-greeting-afternoon="Good afternoon"
        data-greeting-evening="Good evening"
      >Hello</h1>
    `;
    return document.querySelector<HTMLElement>('h1')!;
  };

  const at = (hour: number) => new Date(2026, 11, 3, hour, 30);

  describe('getGreetingPeriod', () => {
    it('is morning from 5 AM until noon', () => {
      expect(getGreetingPeriod(5)).to.equal('morning');
      expect(getGreetingPeriod(11)).to.equal('morning');
    });

    it('is afternoon from noon until 6 PM', () => {
      expect(getGreetingPeriod(12)).to.equal('afternoon');
      expect(getGreetingPeriod(17)).to.equal('afternoon');
    });

    it('is evening from 6 PM until 5 AM', () => {
      expect(getGreetingPeriod(18)).to.equal('evening');
      expect(getGreetingPeriod(23)).to.equal('evening');
      expect(getGreetingPeriod(0)).to.equal('evening');
      expect(getGreetingPeriod(4)).to.equal('evening');
    });
  });

  it('shows the greeting for the local hour and marks it resolved', () => {
    const heading = buildPage();

    initialize(document, at(9));

    expect(heading.textContent).to.equal('Good morning');
    expect(heading.classList.contains('is-resolved')).to.be.true();
  });

  it('uses the afternoon and evening variants', () => {
    const heading = buildPage();
    initialize(document, at(14));
    expect(heading.textContent).to.equal('Good afternoon');

    initialize(document, at(21));
    expect(heading.textContent).to.equal('Good evening');
  });

  it('keeps the server greeting when a variant is missing, and still reveals it', () => {
    const heading = buildPage();
    delete heading.dataset.greetingMorning;

    initialize(document, at(9));

    expect(heading.textContent).to.equal('Hello');
    expect(heading.classList.contains('is-resolved')).to.be.true();
  });
});
