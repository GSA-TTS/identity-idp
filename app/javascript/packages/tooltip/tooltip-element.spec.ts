import { screen, getByText, waitFor } from '@testing-library/dom';
import userEvent from '@testing-library/user-event';
import { computeAccessibleDescription } from 'dom-accessibility-api';
import { useSandbox, useDefineProperty } from '@18f/identity-test-helpers';
import './tooltip-element';

describe('TooltipElement', () => {
  const sandbox = useSandbox();
  const defineProperty = useDefineProperty();

  beforeEach(() => {
    // The design system passes an abort signal to its event listeners. JSDOM only accepts a signal
    // created by its own AbortController, not the Node.js global.
    sandbox.stub(global, 'AbortController').value(window.AbortController);

    // The design system shows a tooltip only while its trigger is within the viewport. JSDOM does
    // no layout, so give the viewport and the trigger a size.
    defineProperty(document.documentElement, 'clientWidth', { value: 1024, configurable: true });
    defineProperty(document.documentElement, 'clientHeight', { value: 768, configurable: true });
    sandbox
      .stub(window.HTMLElement.prototype, 'getBoundingClientRect')
      .returns(new window.DOMRect(100, 100, 80, 20));
  });

  function createAndConnectElement({ tooltipText = '', innerHTML = '<span>Verified</span>' } = {}) {
    const element = document.createElement('lg-tooltip');
    element.setAttribute('tooltip-text', tooltipText);
    element.innerHTML = innerHTML;
    document.body.appendChild(element);
    return element;
  }

  it('initializes tooltip element', async () => {
    const tooltipText = 'Your identity has been verified';
    const element = createAndConnectElement({ tooltipText });

    const content = getByText(element, 'Verified');

    await userEvent.hover(content);
    expect(computeAccessibleDescription(content)).to.be.equal(tooltipText);
    await waitFor(() => {
      expect(screen.getByText(tooltipText).classList.contains('is-visible')).to.be.true();
    });

    // Moving the pointer away hides the tooltip, and ends the design system's repositioning loop
    // so that it does not outlive the test.
    await userEvent.unhover(content);
    expect(screen.getByText(tooltipText).classList.contains('is-visible')).to.be.false();
  });
});
