import { createElement } from 'react';
import type { ReactNode } from 'react';
import { renderHook } from '@testing-library/react-hooks';
import { SWRConfig } from 'swr';
import sinon from 'sinon';
import { http, HttpResponse } from 'msw';
import { setupServer } from 'msw/node';
import type { SetupServer } from 'msw/node';
import useValidatedUspsLocations from './use-validated-usps-locations';

const USPS_RESPONSE = [
  {
    address: '100 Main St E, Bronwood, Georgia, 39826',
    location: {
      latitude: 31.831686000000005,
      longitude: -84.363768,
    },
    street_address: '100 Main St E',
    city: 'Bronwood',
    state: 'GA',
    zip_code: '39826',
  },
  {
    address: '200 Main St E, Bronwood, Georgia, 39826',
    location: {
      latitude: 32.831686000000005,
      longitude: -83.363768,
    },
    street_address: '200 Main St E',
    city: 'Bronwood',
    state: 'GA',
    zip_code: '39826',
  },
];

describe('useValidatedUspsLocations', () => {
  const locationsURL = 'https://localhost:3000/locations/endpoint';
  let server: SetupServer;

  before(() => {
    server = setupServer();
    server.listen();
  });

  after(() => {
    server.close();
  });

  beforeEach(() => {
    server.resetHandlers();
    server.use(http.post(locationsURL, () => HttpResponse.json(USPS_RESPONSE)));
  });

  it('returns location results', async () => {
    const { result, waitForNextUpdate } = renderHook(() => useValidatedUspsLocations(locationsURL));

    const { handleLocationSearch } = result.current;
    handleLocationSearch(new Event('submit'), '200 main', 'Endeavor', 'DE', '12345');

    await waitForNextUpdate();

    expect(result.current.locationResults?.length).to.equal(USPS_RESPONSE.length);
  });

  context('repeating a search with an unchanged query', () => {
    let searchRequest: sinon.SinonStub;

    beforeEach(() => {
      searchRequest = sinon.stub();
      server.use(
        http.post(locationsURL, () => {
          searchRequest();
          return HttpResponse.json(USPS_RESPONSE);
        }),
      );
    });

    // A fresh SWR cache per test, so a cached response from another test can't satisfy a search.
    const wrapper = ({ children }: { children?: ReactNode }) =>
      createElement(SWRConfig, { value: { provider: () => new Map() } }, children);

    function search(handleLocationSearch) {
      handleLocationSearch(new Event('submit'), '200 main', 'Endeavor', 'DE', '12345');
    }

    it('reuses the cached response by default (the legacy behavior)', async () => {
      const { result, waitForNextUpdate } = renderHook(
        () => useValidatedUspsLocations(locationsURL),
        { wrapper },
      );

      search(result.current.handleLocationSearch);
      await waitForNextUpdate();
      expect(searchRequest).to.have.been.calledOnce();

      search(result.current.handleLocationSearch);
      await new Promise((resolve) => setTimeout(resolve, 50));

      expect(searchRequest).to.have.been.calledOnce();
      expect(result.current.locationResults?.length).to.equal(USPS_RESPONSE.length);
    });

    it('sends a new request by default if the last one failed', async () => {
      server.use(
        http.post(
          locationsURL,
          () => {
            searchRequest();
            return HttpResponse.error();
          },
          { once: true },
        ),
      );
      const { result, waitFor } = renderHook(() => useValidatedUspsLocations(locationsURL), {
        wrapper,
      });

      search(result.current.handleLocationSearch);
      await waitFor(() => !!result.current.uspsError);

      search(result.current.handleLocationSearch);
      await waitFor(() => !!result.current.locationResults);

      expect(searchRequest).to.have.been.calledTwice();
      expect(result.current.uspsError).to.be.undefined();
    });

    it('reuses the cached response when alwaysRequest is false', async () => {
      const { result, waitForNextUpdate } = renderHook(
        () => useValidatedUspsLocations(locationsURL, { alwaysRequest: false }),
        { wrapper },
      );

      search(result.current.handleLocationSearch);
      await waitForNextUpdate();
      search(result.current.handleLocationSearch);
      await new Promise((resolve) => setTimeout(resolve, 50));

      expect(searchRequest).to.have.been.calledOnce();
    });

    it('sends a new request when alwaysRequest is true', async () => {
      const { result, waitForNextUpdate } = renderHook(
        () => useValidatedUspsLocations(locationsURL, { alwaysRequest: true }),
        { wrapper },
      );

      search(result.current.handleLocationSearch);
      await waitForNextUpdate();
      const firstSearchRequests = searchRequest.callCount;

      search(result.current.handleLocationSearch);
      await waitForNextUpdate();

      expect(searchRequest.callCount).to.be.greaterThan(firstSearchRequests);
    });

    it('keeps handleLocationSearch stable across renders by default', async () => {
      const { result, waitForNextUpdate } = renderHook(
        () => useValidatedUspsLocations(locationsURL),
        { wrapper },
      );
      const { handleLocationSearch } = result.current;

      search(handleLocationSearch);
      await waitForNextUpdate();

      expect(result.current.handleLocationSearch).to.equal(handleLocationSearch);
    });
  });
});
