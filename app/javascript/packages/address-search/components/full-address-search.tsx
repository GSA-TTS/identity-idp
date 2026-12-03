import { Alert, PageHeading } from '@18f/identity-components';
import { useRef, useState } from 'react';
import { t } from '@18f/identity-i18n';
import { InPersonLocations, NoInPersonLocationsDisplay } from '@18f/identity-address-search';
import type { LocationQuery, FormattedLocation } from '@18f/identity-address-search/types';
import FullAddressSearchInput from './full-address-search-input';
import SkipUspsFacilitiesApiErrorMessage from './skip-usps-facilities-api-error-message';
import type { FullAddressSearchProps } from '../types';

function FullAddressSearch({
  disabled,
  handleLocationSelect,
  locationsURL,
  noInPersonLocationsDisplay = NoInPersonLocationsDisplay,
  onFoundLocations,
  registerField,
  resultsHeaderComponent,
  usStatesTerritories,
  resultsSectionHeading,
  usesErrorComponent,
  nds = false,
  onBack,
}: FullAddressSearchProps) {
  const [apiError, setApiError] = useState<Error | null>(null);
  const [foundAddress, setFoundAddress] = useState<LocationQuery | null>(null);
  const [locationResults, setLocationResults] = useState<FormattedLocation[] | null | undefined>(
    null,
  );
  const [isLoadingLocations, setLoadingLocations] = useState<boolean>(false);
  // FormSteps focuses the step's first element (the NDS page section) on arrival; the section
  // passes that focus on to the heading, so the step is announced by name.
  const headingRef = useRef<HTMLHeadingElement>(null);

  if (nds) {
    const searchInput = (
      <FullAddressSearchInput
        usStatesTerritories={usStatesTerritories}
        registerField={registerField}
        onContinue={handleLocationSelect}
        onFoundLocations={(
          address: LocationQuery | null,
          locations: FormattedLocation[] | null | undefined,
        ) => {
          setFoundAddress(address);
          setLocationResults(locations);
          onFoundLocations(locations);
          setApiError(null);
        }}
        onLoadingLocations={setLoadingLocations}
        onError={setApiError}
        disabled={disabled}
        locationsURL={locationsURL}
        uspsApiError={apiError}
        usesErrorComponent={usesErrorComponent}
        nds={nds}
        onBack={onBack}
      />
    );
    const showResults = !!(locationResults && foundAddress && !isLoadingLocations);
    const showApiError = !!(usesErrorComponent && apiError);

    return (
      <section
        className="auth auth--form-page"
        onFocus={(event) => event.target === event.currentTarget && headingRef.current?.focus()}
      >
        {!usesErrorComponent && apiError && (
          <Alert type="error">{t('idv.failure.exceptions.post_office_search_error')}</Alert>
        )}
        <div className="auth__header">
          {/* stack--gap-16: Figma's 16px heading-to-lead gap (the DS intro gap is 12), as the
              FormPageComponent intro_gap: 16 option does on server-rendered pages. */}
          <div className="stack stack--align-center stack--gap-16 auth__intro">
            <h1 ref={headingRef} tabIndex={-1} className="form-steps__focus-anchor">
              {t('nds.post_office.search.heading')}
            </h1>
            <div className="auth__intro-description">
              {/* `copy--muted` gives the lead Figma's text-secondary (65%), not the intro's 60%. */}
              <span className="copy--muted">{t('nds.post_office.search.subtitle')}</span>
            </div>
          </div>
        </div>
        {searchInput}
        {(showApiError || showResults) && <hr className="divider" />}
        {showApiError && <SkipUspsFacilitiesApiErrorMessage nds />}
        {showResults && (
          <InPersonLocations
            locations={locationResults}
            onSelect={handleLocationSelect}
            address={foundAddress!.address || ''}
            noInPersonLocationsDisplay={noInPersonLocationsDisplay}
            resultsHeaderComponent={resultsHeaderComponent}
            resultsSectionHeading={resultsSectionHeading}
            nds
          />
        )}
      </section>
    );
  }

  return (
    <>
      {!usesErrorComponent && apiError && (
        <Alert type="error" className="margin-bottom-4">
          {t('idv.failure.exceptions.post_office_search_error')}
        </Alert>
      )}
      {handleLocationSelect ? (
        <>
          <PageHeading>{t('in_person_proofing.headings.po_search.location')}</PageHeading>
          <p>{t('in_person_proofing.body.location.po_search.po_search_about')}</p>
        </>
      ) : (
        <p>{t('in_person_proofing.body.location.po_search.address_search_label')}</p>
      )}
      <FullAddressSearchInput
        usStatesTerritories={usStatesTerritories}
        registerField={registerField}
        onContinue={handleLocationSelect}
        onFoundLocations={(
          address: LocationQuery | null,
          locations: FormattedLocation[] | null | undefined,
        ) => {
          setFoundAddress(address);
          setLocationResults(locations);
          onFoundLocations(locations);
          setApiError(null);
        }}
        onLoadingLocations={setLoadingLocations}
        onError={setApiError}
        disabled={disabled}
        locationsURL={locationsURL}
        uspsApiError={apiError}
        usesErrorComponent={usesErrorComponent}
      />
      {usesErrorComponent && apiError && <SkipUspsFacilitiesApiErrorMessage />}
      {locationResults && foundAddress && !isLoadingLocations && (
        <InPersonLocations
          locations={locationResults}
          onSelect={handleLocationSelect}
          address={foundAddress.address || ''}
          noInPersonLocationsDisplay={noInPersonLocationsDisplay}
          resultsHeaderComponent={resultsHeaderComponent}
          resultsSectionHeading={resultsSectionHeading}
        />
      )}
    </>
  );
}

export default FullAddressSearch;
