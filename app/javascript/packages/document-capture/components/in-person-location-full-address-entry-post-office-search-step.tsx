import { useState, useEffect, useCallback, useRef, useContext } from 'react';
import { Alert } from '@18f/identity-components';
import { t } from '@18f/identity-i18n';
import { request } from '@18f/identity-request';
import { forceRedirect } from '@18f/identity-url';
import { FullAddressSearch, transformKeys, snakeCase } from '@18f/identity-address-search';
import type { FormattedLocation } from '@18f/identity-address-search/types';
import BackButton from './back-button';
import AnalyticsContext from '../context/analytics';
import { InPersonContext } from '../context';
import InPersonOutageAlert from './in-person-outage-alert';
import UploadContext from '../context/upload';
import useInPersonGoBack from '../hooks/use-in-person-go-back';

function InPersonLocationFullAddressEntryPostOfficeSearchStep({
  onChange,
  toPreviousStep,
  registerField,
}) {
  const {
    inPersonURL,
    locationsURL,
    usStatesTerritories,
    ndsLayout,
    inPersonOutageMessageEnabled,
    inPersonOutageExpectedUpdateDate,
  } = useContext(InPersonContext);
  const [inProgress, setInProgress] = useState<boolean>(false);
  const [hasSaveError, setHasSaveError] = useState<boolean>(false);
  const { trackEvent, setSubmitEventMetadata } = useContext(AnalyticsContext);
  const [locationResults, setLocationResults] = useState<FormattedLocation[] | null | undefined>(
    null,
  );
  const { flowPath } = useContext(UploadContext);
  const goBack = useInPersonGoBack(toPreviousStep);

  // ref allows us to avoid a memory leak
  const mountedRef = useRef(false);
  const saveErrorRef = useRef<HTMLElement>(null);

  useEffect(() => {
    mountedRef.current = true;
    return () => {
      mountedRef.current = false;
    };
  }, []);

  // The Select button can be far down the page, so bring the error into view.
  useEffect(() => {
    if (hasSaveError) {
      saveErrorRef.current?.focus();
    }
  }, [hasSaveError]);

  // useCallBack here prevents unnecessary rerenders due to changing function identity
  const handleLocationSelect = useCallback(
    async (e: any, id: number | null) => {
      // Wait to leave the step until the location is saved.
      e.preventDefault();

      if (inProgress) {
        return;
      }

      const { form } = e.currentTarget as HTMLButtonElement;
      const isNullLocation = id === null;
      const selectedLocation = isNullLocation ? null : locationResults![id];

      const selectedLocationAddress = isNullLocation
        ? 'Location Selection Skipped'
        : `${selectedLocation?.streetAddress}, ${selectedLocation?.formattedCityStateZip}`;

      if (flowPath === 'hybrid') {
        setSubmitEventMetadata({ selected_location: selectedLocationAddress });
      }

      onChange({ selectedLocationAddress });

      const selectedLocationDto = {
        selected_location: isNullLocation ? null : transformKeys(selectedLocation!, snakeCase),
      };

      setHasSaveError(false);
      setInProgress(true);

      try {
        await request(locationsURL, {
          json: selectedLocationDto,
          method: 'PUT',
        });

        if (mountedRef.current) {
          if (flowPath === 'hybrid') {
            // Submitting the step logs its own event.
            form?.requestSubmit();
          } else {
            trackEvent('IdV: location submitted', {
              selected_location: selectedLocationAddress,
            });
            forceRedirect(inPersonURL!);
          }
        }
      } catch {
        if (mountedRef.current) {
          setHasSaveError(true);
        }
      } finally {
        if (mountedRef.current) {
          setInProgress(false);
        }
      }
    },
    [locationResults, inProgress],
  );

  const saveError = hasSaveError && (
    <Alert ref={saveErrorRef} type="error" className="margin-bottom-4" isFocusable>
      {t('idv.failure.exceptions.internal_error')}
    </Alert>
  );

  if (ndsLayout) {
    // The refreshed flow has no prepare step, so its outage alert and Back (to where the user
    // chose in person) move here.
    return (
      <>
        {inPersonOutageMessageEnabled && inPersonOutageExpectedUpdateDate && (
          <InPersonOutageAlert />
        )}
        {saveError}
        <FullAddressSearch
          registerField={registerField}
          onFoundLocations={setLocationResults}
          locationsURL={locationsURL}
          handleLocationSelect={handleLocationSelect}
          usStatesTerritories={usStatesTerritories}
          usesErrorComponent
          nds
          onBack={goBack}
        />
      </>
    );
  }

  return (
    <>
      {saveError}
      <FullAddressSearch
        registerField={registerField}
        onFoundLocations={setLocationResults}
        locationsURL={locationsURL}
        handleLocationSelect={handleLocationSelect}
        usStatesTerritories={usStatesTerritories}
        usesErrorComponent
      />
      <BackButton role="link" includeBorder onClick={toPreviousStep} />
    </>
  );
}

export default InPersonLocationFullAddressEntryPostOfficeSearchStep;
