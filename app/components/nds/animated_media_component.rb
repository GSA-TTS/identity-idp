# frozen_string_literal: true

module NDS
  # The design system's Animated media: a looping, muted video with a play/pause
  # toggle. The design system's animatedMedia script starts playback unless the
  # user prefers reduced motion; the poster shows until then and while paused.
  # Without a label, the video is decorative and hidden from assistive technology.
  class AnimatedMediaComponent < BaseComponent
    attr_reader :src, :poster, :label, :width, :height, :tag_options

    def initialize(src:, poster:, label: nil, width: nil, height: nil, **tag_options)
      @src = src
      @poster = poster
      @label = label
      @width = width
      @height = height
      @tag_options = tag_options
    end

    def call
      content_tag(
        :div,
        **tag_options.except(:class),
        class: ['animated-media', *tag_options[:class]],
        data: { playing: true },
      ) do
        safe_join([video, toggle])
      end
    end

    private

    def video
      video_tag(
        src,
        poster: image_path(poster),
        loop: true,
        muted: true,
        playsinline: true,
        preload: 'auto',
        width:,
        height:,
        class: 'animated-media__frame',
        aria: label.present? ? { label: } : { hidden: true },
      )
    end

    def toggle
      content_tag(
        :button,
        type: :button,
        class: 'animated-media__toggle usa-button usa-button--secondary usa-button--sm ' \
               'usa-button--icon-only',
        data: { label_play: t('nds.animated_media.play'),
                label_pause: t('nds.animated_media.pause') },
        aria: { label: t('nds.animated_media.pause') },
      ) do
        safe_join(
          [
            tag.span(
              render(NDS::IconComponent.new(icon: :play_icon, size: 20)),
              class: 'animated-media__icon animated-media__icon--play',
              hidden: true,
            ),
            tag.span(
              render(NDS::IconComponent.new(icon: :pause, size: 20)),
              class: 'animated-media__icon animated-media__icon--pause',
            ),
          ],
        )
      end
    end
  end
end
