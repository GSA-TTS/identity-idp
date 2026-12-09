# frozen_string_literal: true

module NDS
  # Renders the design system's NIST badge (`.nist-badge`): the 72px seal with
  # "Encrypted. Protected. Proven." and the institute name as visible copy, shown below the
  # main card on confirmation screens. The seal is decorative (`alt=""`).
  class NistBadgeComponent < BaseComponent
    def call
      tag.div(class: 'nist-badge') do
        safe_join(
          [
            image_tag(
              'nist-badge/nist-seal.svg',
              class: 'nist-badge__seal',
              width: 72,
              height: 72,
              alt: '',
            ),
            tag.div(class: 'nist-badge__copy') do
              safe_join(
                [
                  tag.p(t('nds.nist_badge.title'), class: 'nist-badge__title'),
                  tag.p(t('nds.nist_badge.subtitle'), class: 'nist-badge__subtitle'),
                ],
              )
            end,
          ],
        )
      end
    end
  end
end
