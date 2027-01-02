import type { ReactNode } from 'react';
import { BlockLink } from '@18f/identity-components';
import { useI18n } from '@18f/identity-react-i18n';
import { BlockLinkProps } from './block-link';

export type TroubleshootingOption = Omit<BlockLinkProps, 'href'> & {
  url: string;

  text: ReactNode;

  isExternal?: boolean;
};

interface TroubleshootingOptionsProps {
  headingTag?: 'h1' | 'h2' | 'h3' | 'h4' | 'h5' | 'h6';

  heading?: ReactNode;

  options: TroubleshootingOption[];

  /**
   * Render the NDS variant: a list of full-width tertiary buttons with no heading, matching
   * NDS::TroubleshootingOptionsComponent.
   */
  isNDS?: boolean;
}

function TroubleshootingOptions({
  headingTag = 'h2',
  heading,
  options,
  isNDS = false,
}: TroubleshootingOptionsProps) {
  const { t } = useI18n();

  if (!options.length) {
    return null;
  }

  if (isNDS) {
    return (
      <div className="troubleshooting-options">
        <ul className="troubleshooting-options__options usa-list usa-list--unstyled">
          {options.map(({ url, text, isExternal, onClick }, index) => (
            <li key={`tso-${index}`}>
              <a
                href={url}
                onClick={onClick}
                className="usa-button usa-button--tertiary usa-button--lg usa-button--full-width"
                {...(isExternal ? { target: '_blank', rel: 'noopener' } : {})}
              >
                {text}
                {isExternal && <span className="usa-sr-only"> {t('links.new_tab')}</span>}
              </a>
            </li>
          ))}
        </ul>
      </div>
    );
  }

  const HeadingTag = headingTag;

  return (
    <section className="troubleshooting-options">
      <HeadingTag className="troubleshooting-options__heading">
        {heading ?? t('components.troubleshooting_options.default_heading')}
      </HeadingTag>
      <ul className="troubleshooting-options__options">
        {options.map(({ url, text, ...extraProps }, index) => (
          <li key={`tso-${index}`}>
            <BlockLink {...extraProps} href={url}>
              {text}
            </BlockLink>
          </li>
        ))}
      </ul>
    </section>
  );
}

export default TroubleshootingOptions;
