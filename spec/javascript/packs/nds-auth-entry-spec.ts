import { authEntry } from '@18f/identity-design-system';
import { useSandbox } from '@18f/identity-test-helpers';

describe('nds-auth-entry', () => {
  const sandbox = useSandbox();

  it('turns on the design system auth entry behavior for the page', async () => {
    const on = sandbox.stub(authEntry, 'on');

    await import('../../../app/javascript/packs/nds-auth-entry');

    expect(on).to.have.been.calledOnceWithExactly(document.body);
  });
});
