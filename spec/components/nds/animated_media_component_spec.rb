require 'rails_helper'

RSpec.describe NDS::AnimatedMediaComponent, type: :component do
  let(:options) do
    { src: 'mfa-options/security_key_animation.mp4',
      poster: 'mfa-options/security_key_poster.webp' }
  end

  it 'renders a muted looping video, without autoplay, and a pause toggle' do
    rendered = render_inline(described_class.new(**options, label: 'A security key'))

    expect(rendered).to have_css(
      '.animated-media[data-playing="true"] > ' \
      'video.animated-media__frame[loop][muted][playsinline][poster][aria-label="A security key"]',
    )
    expect(rendered).not_to have_css('video[autoplay]')
    expect(rendered).to have_css(
      "button.animated-media__toggle[type='button']" \
      "[aria-label='#{t('nds.animated_media.pause')}']" \
      "[data-label-play='#{t('nds.animated_media.play')}']",
    )
    expect(rendered).to have_css('.animated-media__icon--play[hidden]', visible: :all)
    expect(rendered).to have_css('.animated-media__icon--pause:not([hidden])')
  end

  it 'hides an unlabeled video from assistive technology' do
    rendered = render_inline(described_class.new(**options))

    expect(rendered).to have_css('video[aria-hidden="true"]:not([aria-label])')
  end
end
