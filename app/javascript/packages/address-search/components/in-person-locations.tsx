import { useEffect, useRef } from 'react';
import { t } from '@18f/identity-i18n';
import LocationCollection from './location-collection';
import LocationCollectionItem from './location-collection-item';
import type { InPersonLocationsProps } from '../types';

export interface FormattedLocation {
  formattedCityStateZip: string;
  distance: string;
  id: number;
  name: string;
  saturdayHours: string;
  streetAddress: string;
  sundayHours: string;
  weekdayHours: string;
}

function InPersonLocations({
  locations,
  onSelect,
  address,
  noInPersonLocationsDisplay: NoInPersonLocationsDisplay,
  resultsHeaderComponent: HeaderComponent,
  resultsSectionHeading: ResultsSectionHeading,
  nds = false,
}: InPersonLocationsProps) {
  const ndsHeadingRef = useRef<HTMLHeadingElement>(null);

  useEffect(() => {
    // The results render below the search form, often below the fold: bring the heading into
    // view (centered, so the sticky header can't cover it) and move focus to it so the result is
    // visible and announced where the user is.
    const heading = ndsHeadingRef.current;
    if (heading) {
      heading.scrollIntoView?.({ block: 'center' });
      heading.focus({ preventScroll: true });
    }
  }, []);

  if (nds) {
    if (locations?.length === 0) {
      return <NoInPersonLocationsDisplay address={address} nds />;
    }

    return (
      <>
        {ResultsSectionHeading && <ResultsSectionHeading />}
        {/* A generic visible heading, with the count and searched address still announced (in
            the status region, so role="status" doesn't replace the heading's role). */}
        <div role="status">
          <h2
            ref={ndsHeadingRef}
            tabIndex={-1}
            className="location-collection__results-heading form-steps__focus-anchor"
          >
            {t('nds.post_office.search.results_heading')}
          </h2>
          <p className="usa-sr-only">
            {t('in_person_proofing.body.location.po_search.results_description', {
              address,
              count: locations?.length,
            })}
          </p>
        </div>
        {HeaderComponent && <HeaderComponent />}
        {/* The DS location collection is the elevated list surface itself (Figma "location
            results"): each item insets 24px, with no card padding around the list. */}
        <ul className="location-collection">
          {(locations || []).map((item, index) => (
            <LocationCollectionItem
              key={`${index}-${item.name}`}
              handleSelect={onSelect}
              distance={item.distance}
              streetAddress={item.streetAddress}
              selectId={item.id}
              formattedCityStateZip={item.formattedCityStateZip}
              weekdayHours={item.weekdayHours}
              saturdayHours={item.saturdayHours}
              sundayHours={item.sundayHours}
              nds
            />
          ))}
        </ul>
      </>
    );
  }

  if (locations?.length === 0) {
    return <NoInPersonLocationsDisplay address={address} />;
  }

  return (
    <>
      {ResultsSectionHeading && <ResultsSectionHeading />}
      <h3 role="status">
        {t('in_person_proofing.body.location.po_search.results_description', {
          address,
          count: locations?.length,
        })}
      </h3>
      {HeaderComponent && <HeaderComponent />}
      {onSelect && <p>{t('in_person_proofing.body.location.po_search.results_instructions')}</p>}
      <LocationCollection>
        {(locations || []).map((item, index) => (
          <LocationCollectionItem
            key={`${index}-${item.name}`}
            handleSelect={onSelect}
            distance={item.distance}
            streetAddress={item.streetAddress}
            selectId={item.id}
            formattedCityStateZip={item.formattedCityStateZip}
            weekdayHours={item.weekdayHours}
            saturdayHours={item.saturdayHours}
            sundayHours={item.sundayHours}
          />
        ))}
      </LocationCollection>
    </>
  );
}

export default InPersonLocations;
