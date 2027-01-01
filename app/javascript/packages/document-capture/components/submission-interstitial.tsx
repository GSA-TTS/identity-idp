import { useRef, useEffect } from 'react';
import { useI18n } from '@18f/identity-react-i18n';
import { PageHeading } from '@18f/identity-components';
import { getAssetPath } from '@18f/identity-assets';

interface SubmissionInterstitialProps {
  /**
   * Whether to focus heading immediately on mount.
   */
  autoFocus?: boolean;
}

function SubmissionInterstitial({ autoFocus = false }: SubmissionInterstitialProps) {
  const { t } = useI18n();
  const headingRef = useRef<HTMLHeadingElement | null>(null);
  useEffect(() => {
    if (autoFocus) {
      headingRef.current?.focus();
    }
  }, []);

  return (
    <div>
      <img
        src={getAssetPath('id-card.svg')}
        alt=""
        width="216"
        height="116"
        className="margin-bottom-4"
      />
      <PageHeading ref={headingRef} tabIndex={-1}>
        {t('doc_auth.headings.interstitial')}
      </PageHeading>
      <p className="margin-top-4">{t('doc_auth.info.interstitial_eta')}</p>
      <p>{t('doc_auth.info.interstitial_thanks')}</p>
    </div>
  );
}

export default SubmissionInterstitial;
