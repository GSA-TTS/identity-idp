import { useState } from 'react';
import type { SinonStub } from 'sinon';
import type { SuspenseResource } from '@18f/identity-document-capture/hooks/use-async';
import sinon from 'sinon';
import useAsync from '@18f/identity-document-capture/hooks/use-async';
import SuspenseErrorBoundary from '@18f/identity-document-capture/components/suspense-error-boundary';
import { render } from '../../../support/document-capture';

describe('document-capture/hooks/use-async', () => {
  function Child({ resource }: { resource: SuspenseResource<unknown> }) {
    resource.read();

    return <>Finished</>;
  }

  function Parent({ createPromise }: { createPromise: SinonStub }) {
    const [error, setError] = useState<Error>();
    const resource = useAsync(createPromise);

    return (
      <SuspenseErrorBoundary fallback="Loading" onError={setError} handledError={error}>
        {error ? 'Error' : <Child resource={resource} />}
      </SuspenseErrorBoundary>
    );
  }

  it('returns suspense resource that renders fallback', async () => {
    const { promise, resolve } = Promise.withResolvers<void>();
    const createPromise = sinon.stub().onCall(0).returns(promise).onCall(1).throws();

    const { container, findByText } = render(<Parent createPromise={createPromise} />);

    expect(container.textContent).to.equal('Loading');

    resolve();

    expect(await findByText('Finished')).to.be.ok();
  });

  it('returns suspense resource that renders error fallback', async () => {
    const { promise, reject } = Promise.withResolvers<void>();
    const createPromise = sinon.stub().onCall(0).returns(promise).onCall(1).throws();

    const { container, findByText } = render(<Parent createPromise={createPromise} />);

    expect(container.textContent).to.equal('Loading');

    reject(new Error());

    expect(await findByText('Error')).to.be.ok();
    expect(console).to.have.loggedError();
  });
});
