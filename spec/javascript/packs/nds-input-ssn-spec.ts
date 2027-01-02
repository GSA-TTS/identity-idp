import { inputSsn } from '@18f/identity-design-system';
import { useSandbox } from '@18f/identity-test-helpers';

describe('nds-input-ssn', () => {
  const sandbox = useSandbox();

  it('turns on the design system input ssn behavior for the page', async () => {
    const on = sandbox.stub(inputSsn, 'on');

    await import('../../../app/javascript/packs/nds-input-ssn');

    expect(on).to.have.been.calledOnceWithExactly(document.body);
  });
});
