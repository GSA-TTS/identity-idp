import { Button } from '@18f/identity-components';
import { SpinnerButton } from '@18f/identity-spinner-button';
import { t } from '@18f/identity-i18n';

interface LocationCollectionItemProps {
  distance?: string;
  formattedCityStateZip: string;
  handleSelect?: (event: React.MouseEvent, selection: number) => void;
  name?: string;
  saturdayHours: string;
  selectId: number;
  streetAddress: string;
  sundayHours: string;
  weekdayHours: string;
  nds?: boolean;
}

function LocationCollectionItem({
  distance,
  formattedCityStateZip,
  handleSelect,
  name,
  saturdayHours,
  selectId,
  streetAddress,
  sundayHours,
  weekdayHours,
  nds = false,
}: LocationCollectionItemProps) {
  const numericDistance = distance?.split(' ')[0];

  if (nds) {
    // The DS location collection item: details, hours, then Select as a direct child. The DS grid
    // puts Select beside the details on wide results and full width below the hours on narrow
    // ones, with Figma's 20px inset there. A wrapping spinner element would hide Select from
    // that `> .usa-button` layout, so it's a plain DS button.
    return (
      <li className="location-collection__item">
        <div className="location-collection__details">
          <h3 className="location-collection__distance">
            {numericDistance
              ? t('in_person_proofing.body.location.distance', {
                  count: parseFloat(numericDistance),
                })
              : name}
          </h3>
          <p className="location-collection__address">
            {streetAddress}
            <br />
            {formattedCityStateZip}
          </p>
        </div>
        {(weekdayHours || saturdayHours || sundayHours) && (
          <div className="location-collection__hours">
            <strong>{t('nds.post_office.search.hours')}</strong>
            {weekdayHours && (
              <div>{t('nds.post_office.search.hours_weekday', { hours: weekdayHours })}</div>
            )}
            {saturdayHours && (
              <div>{t('nds.post_office.search.hours_saturday', { hours: saturdayHours })}</div>
            )}
            {sundayHours && (
              <div>{t('nds.post_office.search.hours_sunday', { hours: sundayHours })}</div>
            )}
          </div>
        )}
        {handleSelect && (
          <Button
            className="usa-button--md"
            onClick={(event) => handleSelect(event, selectId)}
            type="submit"
          >
            {t('in_person_proofing.body.location.location_button')}
          </Button>
        )}
      </li>
    );
  }

  return (
    <li className="location-collection-item">
      <div className="usa-collection__body">
        <div className="grid-row">
          <div className="grid-col-fill">
            {numericDistance && (
              <h3 className="usa-collection__heading margin-bottom-1">
                {t('in_person_proofing.body.location.distance', {
                  count: parseFloat(numericDistance),
                })}
              </h3>
            )}
            {!distance && <h3 className="usa-collection__heading margin-bottom-1">{name}</h3>}
            <div>{streetAddress}</div>
            <div>{formattedCityStateZip}</div>
            {(weekdayHours || saturdayHours || sundayHours) && (
              <h4>{t('in_person_proofing.body.location.retail_hours_heading')}</h4>
            )}
            {weekdayHours && (
              <div>
                {`${t('in_person_proofing.body.location.retail_hours_weekday')} ${weekdayHours}`}
              </div>
            )}
            {saturdayHours && (
              <div>
                {`${t('in_person_proofing.body.location.retail_hours_sat')} ${saturdayHours}`}
              </div>
            )}
            {sundayHours && (
              <div>
                {`${t('in_person_proofing.body.location.retail_hours_sun')} ${sundayHours}`}
              </div>
            )}
            {handleSelect && (
              <SpinnerButton
                className="tablet:display-none margin-top-2 width-full"
                onClick={(event) => handleSelect(event, selectId)}
                type="submit"
              >
                {t('in_person_proofing.body.location.location_button')}
              </SpinnerButton>
            )}
          </div>
          <div className="grid-col-auto">
            {handleSelect && (
              <SpinnerButton
                className="display-none tablet:display-inline-block"
                onClick={(event) => {
                  handleSelect(event, selectId);
                }}
                type="submit"
              >
                {t('in_person_proofing.body.location.location_button')}
              </SpinnerButton>
            )}
          </div>
        </div>
      </div>
    </li>
  );
}

export default LocationCollectionItem;
