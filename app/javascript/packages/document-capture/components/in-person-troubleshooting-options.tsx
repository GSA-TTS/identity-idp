import { useContext } from 'react';
import { TroubleshootingOptions } from '@18f/identity-components';
import { useI18n } from '@18f/identity-react-i18n';
import type { TroubleshootingOption } from '@18f/identity-components/troubleshooting-options';
import MarketingSiteContext from '../context/marketing-site';

interface InPersonTroubleshootingOptionsProps {
  /**
   * Custom heading to show in place of default.
   */
  heading?: string;

  /**
   * Location parameter to append to links.
   */
  location?: string;

  /**
   * Render the NDS (UI refresh) markup instead of the default markup: the server-rendered
   * `NDS::TroubleshootingOptionsComponent` contract: the design system's `.troubleshooting-options`
   * heading over a list of tertiary buttons.
   */
  nds?: boolean;
}

function InPersonTroubleshootingOptions({
  heading,
  location = 'in_person_troubleshooting_options',
  nds = false,
}: InPersonTroubleshootingOptionsProps) {
  const { t } = useI18n();
  const { getHelpCenterURL } = useContext(MarketingSiteContext);

  const options = [
    {
      url: getHelpCenterURL({
        category: 'verify-your-identity',
        article: 'verify-your-identity-in-person',
        location,
      }),
      text: t('idv.troubleshooting.options.learn_more_verify_in_person'),
      isExternal: true,
    },
    {
      url: getHelpCenterURL({
        category: 'verify-your-identity',
        article: 'phone-number',
        location,
      }),
      text: t('idv.troubleshooting.options.learn_more_verify_by_phone_in_person'),
      isExternal: true,
    },
  ].filter(Boolean) as TroubleshootingOption[];

  if (nds) {
    return (
      <div className="troubleshooting-options margin-top-4">
        <h2 className="troubleshooting-options__heading">
          {heading ?? t('components.troubleshooting_options.default_heading')}
        </h2>
        <ul className="troubleshooting-options__options usa-list usa-list--unstyled">
          {options.map(({ url, text }) => (
            <li key={url}>
              <a
                href={url}
                target="_blank"
                rel="noopener noreferrer"
                className="usa-button usa-button--tertiary usa-button--lg"
              >
                {text}
                <span className="usa-sr-only">{t('links.new_tab')}</span>
              </a>
            </li>
          ))}
        </ul>
      </div>
    );
  }

  return <TroubleshootingOptions heading={heading} options={options} />;
}

export default InPersonTroubleshootingOptions;
